/// IO LULC 10 м: альтернативный растровый источник покрытия.
///
/// Impact Observatory / Esri, 9 классов, CC BY 4.0. Данные лежат прямым
/// COG на публичном S3, без токена. Тайлы нарезаны по UTM-зоне и широтному
/// поясу MGRS (`37V_2021.tif`), поэтому координаты точки пересчитываются
/// из WGS84 в UTM в [CogTileReader].
library;

import 'dart:async';

import 'environment_data.dart';
import 'environment_sampling.dart';
import 'io_lulc_tile.dart';
import 'raster_coverage.dart';
import 'raster_sources.dart';
import 'cog_tile_reader.dart';

/// Вес IO LULC: как у WorldCover, чтобы сравнение было честным.
const double ioLulcWeight = 0.40;

/// Уверенность болотного признака для затопленной растительности.
const double ioLulcBogConfidence = 0.5;

/// Классы IO LULC 9-class V2.
enum IoLulcClass {
  water(1, null),
  trees(2, SurfaceType.ground),
  floodedVegetation(4, SurfaceType.grass, 'ioLulcFlooded'),
  crops(5, SurfaceType.dirt),
  built(7, SurfaceType.pavingStones),
  bare(8, SurfaceType.ground),
  snowIce(9, SurfaceType.ground),
  clouds(10, null),
  rangeland(11, SurfaceType.grass);

  const IoLulcClass(this.code, this.surface, [this.bogKind]);

  final int code;

  /// `null` — вода или облака: растр не назначает покрытие.
  final SurfaceType? surface;
  final String? bogKind;

  static IoLulcClass? fromCode(int? code) {
    if (code == null) return null;
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }

  RasterCandidate? toCandidate() {
    final surface = this.surface;
    if (surface == null) {
      if (this == IoLulcClass.water) {
        return RasterCandidate(
          type: SurfaceType.unknown,
          weight: ioLulcWeight,
          source: SurfaceRasterSource.ioLulc2021.id,
          isWater: true,
        );
      }
      return null;
    }
    return RasterCandidate(
      type: surface,
      weight: ioLulcWeight,
      source: SurfaceRasterSource.ioLulc2021.id,
      bogKind: bogKind,
      bogConfidence: bogKind == null ? 0 : ioLulcBogConfidence,
    );
  }
}

/// Читает коды IO LULC для точек одного тайла.
abstract class IoLulcTileReader {
  Future<List<int?>> readTile({
    required String tile,
    required List<TrackSamplePoint> points,
  });
}

/// Провайдер IO LULC с кэшем точек: итерации погоды не перечитывают растр.
class IoLulcProvider implements RasterCoverageProvider {
  IoLulcProvider({
    IoLulcTileReader? reader,
    this.totalBudget = const Duration(seconds: 20),
  }) : _reader = reader ?? CogIoLulcTileReader();

  final IoLulcTileReader _reader;
  final Duration totalBudget;

  final Map<String, RasterCandidate?> _cache = {};
  final Map<String, int?> _codeCache = {};

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    if (points.isEmpty) {
      return const RasterCoverageResult(candidates: []);
    }

    final candidates = List<RasterCandidate?>.filled(points.length, null);
    final rawCodes = List<int?>.filled(points.length, null);
    final pending = <String, List<int>>{};
    for (var i = 0; i < points.length; i++) {
      final key = _pointKey(points[i]);
      if (_cache.containsKey(key)) {
        candidates[i] = _cache[key];
        rawCodes[i] = _codeCache[key];
        continue;
      }
      final tile = ioLulcTileName(points[i].lat, points[i].lon);
      if (tile == null) continue;
      pending.putIfAbsent(tile, () => []).add(i);
    }

    String? warning;
    final deadline = DateTime.now().add(totalBudget);
    for (final entry in pending.entries) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        warning ??= 'IO LULC: лимит времени, часть точек без растра';
        break;
      }
      final indices = entry.value;
      try {
        final tileCodes = await _reader
            .readTile(
              tile: entry.key,
              points: [for (final i in indices) points[i]],
            )
            .timeout(remaining);
        for (var j = 0; j < indices.length; j++) {
          final code = j < tileCodes.length ? tileCodes[j] : null;
          final candidate = IoLulcClass.fromCode(code)?.toCandidate();
          candidates[indices[j]] = candidate;
          rawCodes[indices[j]] = code;
          _cache[_pointKey(points[indices[j]])] = candidate;
          _codeCache[_pointKey(points[indices[j]])] = code;
        }
      } on RasterTileMissingException {
        // Океан или полярная область: данных нет, это не ошибка.
      } on TimeoutException {
        warning ??= 'IO LULC: лимит времени, часть точек без растра';
      } catch (error) {
        warning ??= 'IO LULC недоступен: покрытие уточнено только по OSM';
      }
    }

    return RasterCoverageResult(
      candidates: candidates,
      codes: rawCodes,
      warning: warning,
    );
  }

  static String _pointKey(TrackSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},${point.lon.toStringAsFixed(4)}';
}

/// Читает IO LULC из COG на публичном S3 через HTTP Range.
class CogIoLulcTileReader implements IoLulcTileReader {
  CogIoLulcTileReader({
    CogTileReader? reader,
    this.baseUrl = defaultIoLulcBaseUrl,
  }) : _reader = reader ?? CogTileReader();

  static const String defaultIoLulcBaseUrl =
      'https://io-10m-annual-lulc.s3.us-west-2.amazonaws.com/';

  final CogTileReader _reader;
  final String baseUrl;

  @override
  Future<List<int?>> readTile({
    required String tile,
    required List<TrackSamplePoint> points,
  }) {
    return _reader.readTile(
      spec: CogTileSpec(
        uriForTile: (name) => Uri.parse('$baseUrl$name'),
        targetGroundM: 80,
      ),
      tile: tile,
      points: points,
    );
  }
}
