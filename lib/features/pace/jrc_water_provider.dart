/// JRC Global Surface Water 30 м: вспомогательный водный слой.
///
/// Это не тип покрытия, а маска воды. В расчёте темпа не используется:
/// документация §4 прямо запрещает выводить брод из растра. Слой нужен
/// экрану сравнения, чтобы показать воду и короткие пересечения водотоков
/// («возможный брод») отдельно от OSM.
///
/// Данные 2020 v1.3 лежат на публичном Google Storage, без SAS-токена.
/// occurrence — 0…100% времени с водой, seasonality — 0…12 месяцев.
library;

import 'dart:async';

import 'environment_sampling.dart';
import 'jrc_water_tile.dart';
import 'raster_coverage.dart';
import 'cog_tile_reader.dart';

const String _defaultBaseUrl =
    'https://storage.googleapis.com/global-surface-water/downloads2020/';

/// Слои, которые читаем. Extent/recurrence/transitions пока не нужны.
enum JrcWaterLayer { occurrence, seasonality }

/// Значения воды в одной точке трека.
class JrcWaterSample {
  const JrcWaterSample({this.occurrence, this.seasonality});

  /// 0…100: доля времени, когда здесь была вода.
  final int? occurrence;

  /// 0…12: сколько месяцев в году здесь была вода.
  final int? seasonality;

  bool get hasWater => (occurrence ?? 0) > 0;

  bool get isPermanent => (occurrence ?? 0) >= 90 || (seasonality ?? 0) >= 12;

  bool get isSeasonal => !isPermanent && (seasonality ?? 0) > 0;
}

/// Результат водного сэмплирования, выровненный по точкам.
class JrcWaterResult {
  const JrcWaterResult({required this.samples, this.warning});

  final List<JrcWaterSample?> samples;
  final String? warning;
}

/// Читает один слой JRC для точек одного тайла.
abstract class JrcWaterTileReader {
  Future<List<int?>> readTile({
    required String tile,
    required JrcWaterLayer layer,
    required List<TrackSamplePoint> points,
  });
}

/// Провайдер воды с кэшем точек.
class JrcWaterProvider {
  JrcWaterProvider({
    JrcWaterTileReader? reader,
    this.totalBudget = const Duration(seconds: 25),
  }) : _reader = reader ?? CogJrcWaterTileReader();

  final JrcWaterTileReader _reader;
  final Duration totalBudget;

  final Map<String, JrcWaterSample?> _cache = {};

  Future<JrcWaterResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    if (points.isEmpty) {
      return const JrcWaterResult(samples: []);
    }

    final samples = List<JrcWaterSample?>.filled(points.length, null);
    final pending = <String, List<int>>{};
    for (var i = 0; i < points.length; i++) {
      final key = _pointKey(points[i]);
      if (_cache.containsKey(key)) {
        samples[i] = _cache[key];
        continue;
      }
      final tile = jrcWaterTileName(points[i].lat, points[i].lon);
      if (tile == null) continue;
      pending.putIfAbsent(tile, () => []).add(i);
    }

    String? warning;
    final deadline = DateTime.now().add(totalBudget);
    for (final entry in pending.entries) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        warning ??= 'JRC вода: лимит времени, часть точек без воды';
        break;
      }
      final indices = entry.value;
      try {
        final occurrence = await _reader
            .readTile(
              tile: entry.key,
              layer: JrcWaterLayer.occurrence,
              points: [for (final i in indices) points[i]],
            )
            .timeout(remaining);
        List<int?> seasonality = const [];
        final left = deadline.difference(DateTime.now());
        if (left > Duration.zero) {
          try {
            seasonality = await _reader
                .readTile(
                  tile: entry.key,
                  layer: JrcWaterLayer.seasonality,
                  points: [for (final i in indices) points[i]],
                )
                .timeout(left);
          } catch (_) {
            // Без сезонности остаётся occurrence: это не ошибка слоя.
          }
        }
        for (var j = 0; j < indices.length; j++) {
          final sample = JrcWaterSample(
            occurrence: j < occurrence.length ? occurrence[j] : null,
            seasonality: j < seasonality.length ? seasonality[j] : null,
          );
          samples[indices[j]] = sample;
          _cache[_pointKey(points[indices[j]])] = sample;
        }
      } on RasterTileMissingException {
        // Океан/полярная область: воды нет, это не ошибка.
      } on TimeoutException {
        warning ??= 'JRC вода: лимит времени, часть точек без воды';
      } catch (_) {
        warning ??= 'JRC вода недоступна: водный слой не загружен';
      }
    }

    return JrcWaterResult(samples: samples, warning: warning);
  }

  static String _pointKey(TrackSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},${point.lon.toStringAsFixed(4)}';
}

/// Читает JRC GSW из COG на Google Storage через HTTP Range.
class CogJrcWaterTileReader implements JrcWaterTileReader {
  CogJrcWaterTileReader({CogTileReader? reader, this.baseUrl = _defaultBaseUrl})
    : _reader = reader ?? CogTileReader();

  final CogTileReader _reader;
  final String baseUrl;

  @override
  Future<List<int?>> readTile({
    required String tile,
    required JrcWaterLayer layer,
    required List<TrackSamplePoint> points,
  }) {
    return _reader.readTile(
      spec: CogTileSpec(
        uriForTile: (name) =>
            Uri.parse('$baseUrl${layer.name}/${layer.name}_$name.tif'),
        targetGroundM: 60,
      ),
      tile: tile,
      points: points,
    );
  }
}
