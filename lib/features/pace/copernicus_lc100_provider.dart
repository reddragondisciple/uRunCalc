/// Copernicus Global Land Service LC100 100 м: третий растровый источник.
///
/// Включается только по явному выбору в настройках дистанции. Данные 2019
/// года лежат одним BigTIFF на Zenodo (~1,71 ГБ), но читаются точечно через
/// HTTP Range: на трек приходится всего несколько COG-тайлов.
///
/// Коды 23 классов LCCS переводятся в те же типы покрытия, что и у
/// WorldCover/IO LULC. Вода не назначает покрытие и не даёт брод.
library;

import 'dart:async';

import 'cog_tile_reader.dart';
import 'environment_data.dart';
import 'environment_sampling.dart';
import 'raster_coverage.dart';
import 'raster_sources.dart';

/// Вес из §6.6: 100 м грубее 10-метровых источников.
const double copernicusLc100Weight = 0.30;

/// Уверенность водно-болотных трав.
const double copernicusWetlandConfidence = 0.5;

/// Прямая раздача Zenodo, токен и авторизация не нужны.
const String defaultCopernicusLc100Url =
    'https://zenodo.org/api/records/3939050/files/'
    'PROBAV_LC100_global_v3.0.1_2019-nrt_'
    'Discrete-Classification-map_EPSG-4326.tif/content';

/// У файла один глобальный образ: имя тайла в запросе не используется.
const String copernicusGlobalTile = 'global';

/// Перевод кода LC100 в кандидата покрытия.
RasterCandidate? copernicusLc100Candidate(int? code) {
  if (code == null) return null;
  final SurfaceType? surface = switch (code) {
    111 ||
    112 ||
    113 ||
    114 ||
    115 ||
    116 ||
    121 ||
    122 ||
    123 ||
    124 ||
    125 ||
    126 ||
    20 ||
    60 ||
    70 ||
    100 => SurfaceType.ground,
    30 => SurfaceType.grass,
    40 => SurfaceType.dirt,
    50 => SurfaceType.pavingStones,
    90 => SurfaceType.grass,
    80 || 200 || 0 || 255 => null,
    _ => null,
  };
  if (code == 80 || code == 200) {
    return RasterCandidate(
      type: SurfaceType.unknown,
      weight: copernicusLc100Weight,
      source: SurfaceRasterSource.copernicusLc1002019.id,
      isWater: true,
    );
  }
  if (surface == null) return null;
  return RasterCandidate(
    type: surface,
    weight: copernicusLc100Weight,
    source: SurfaceRasterSource.copernicusLc1002019.id,
    bogKind: code == 90 ? 'copernicusWetland' : null,
    bogConfidence: code == 90 ? copernicusWetlandConfidence : 0,
  );
}

/// Читает коды LC100 для точек одного (глобального) образа.
abstract class CopernicusLc100TileReader {
  Future<List<int?>> readTile({required List<TrackSamplePoint> points});
}

/// Провайдер LC100 с кэшем точек: повторные расчёты не ходят в сеть.
class CopernicusLc100Provider implements RasterCoverageProvider {
  CopernicusLc100Provider({
    CopernicusLc100TileReader? reader,
    this.totalBudget = const Duration(seconds: 30),
  }) : _reader = reader ?? CogCopernicusLc100TileReader();

  final CopernicusLc100TileReader _reader;
  final Duration totalBudget;

  final Map<String, RasterCandidate?> _cache = {};
  final Map<String, int?> _codeCache = {};

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    if (points.isEmpty) return const RasterCoverageResult(candidates: []);

    final candidates = List<RasterCandidate?>.filled(points.length, null);
    final codes = List<int?>.filled(points.length, null);
    final pending = <int>[];
    for (var i = 0; i < points.length; i++) {
      final key = _pointKey(points[i]);
      if (_cache.containsKey(key)) {
        candidates[i] = _cache[key];
        codes[i] = _codeCache[key];
      } else {
        pending.add(i);
      }
    }

    String? warning;
    if (pending.isNotEmpty) {
      try {
        final tileCodes = await _reader
            .readTile(points: [for (final i in pending) points[i]])
            .timeout(totalBudget);
        for (var j = 0; j < pending.length; j++) {
          final i = pending[j];
          final code = j < tileCodes.length ? tileCodes[j] : null;
          candidates[i] = copernicusLc100Candidate(code);
          codes[i] = code;
          final key = _pointKey(points[i]);
          _cache[key] = candidates[i];
          _codeCache[key] = code;
        }
      } on TimeoutException {
        warning = 'Copernicus LC100: лимит времени, часть точек без растра';
      } catch (_) {
        warning =
            'Copernicus LC100 недоступен: покрытие уточнено только по OSM';
      }
    }

    return RasterCoverageResult(
      candidates: candidates,
      codes: codes,
      warning: warning,
    );
  }

  static String _pointKey(TrackSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},${point.lon.toStringAsFixed(4)}';
}

/// Читает LC100 из BigTIFF на Zenodo через HTTP Range.
class CogCopernicusLc100TileReader implements CopernicusLc100TileReader {
  CogCopernicusLc100TileReader({
    CogTileReader? reader,
    this.baseUrl = defaultCopernicusLc100Url,
  }) : _reader = reader ?? CogTileReader();

  final CogTileReader _reader;
  final String baseUrl;

  @override
  Future<List<int?>> readTile({required List<TrackSamplePoint> points}) {
    return _reader.readTile(
      spec: CogTileSpec(
        uriForTile: (_) => Uri.parse(baseUrl),
        targetGroundM: 100,
      ),
      tile: copernicusGlobalTile,
      points: points,
    );
  }
}
