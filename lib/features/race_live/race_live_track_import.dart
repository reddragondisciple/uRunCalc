/// Импорт GPX-трека гонки в «Личные треки».
///
/// Повторяет разбор трейлового трека из `PersonalTracksScreen`: покрытие,
/// погода, место старта, обувь, сегменты для усталостной модели. Если сеть
/// недоступна, трек всё равно сохраняется с неизвестным покрытием и
/// исходником GPX для повторного разбора.
library;

import '../gpx/gpx_track.dart';
import '../gpx/track_parse.dart' show PickedTrackFile;
import '../pace/calibration.dart';
import '../pace/environment_data.dart';
import '../pace/environment_service.dart';
import '../pace/factor_profile.dart';
import '../pace/personal_track_source_store.dart';
import '../pace/track_location_provider.dart';
import '../pace/weather_summary.dart';
import '../gpx/track_parse_async.dart';
import 'poster/poster_track.dart';
import 'poster/poster_track_store.dart';

class RaceLiveTrackImportException implements Exception {
  const RaceLiveTrackImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RaceLiveTrackImportResult {
  const RaceLiveTrackImportResult({
    required this.track,
    this.hrMax,
    this.hrDriftPct,
  });

  final CalibrationTrack track;
  final int? hrMax;
  final double? hrDriftPct;
}

class RaceLiveTrackImporter {
  RaceLiveTrackImporter({
    EnvironmentService? environmentService,
    TrackPlaceProvider? placeProvider,
    this.sourceStore,
    this.geometryStore,
    this.profile,
  }) : _environment = environmentService,
       _ownsEnvironment = environmentService == null,
       _places = placeProvider ?? NominatimPlaceProvider();

  final EnvironmentService? _environment;
  final bool _ownsEnvironment;
  final TrackPlaceProvider _places;
  final PersonalTrackSourceStore? sourceStore;

  /// Куда сохранить упрощённую геометрию для фона-карты на экране итогов.
  final PosterGeometryStore? geometryStore;
  final FactorProfile? profile;
  EnvironmentService? _openedEnvironment;
  PersonalTrackSourceStore? _openedSources;
  PosterGeometryStore? _openedGeometry;

  EnvironmentService _service() {
    final injected = _environment;
    if (injected != null) return injected;
    return _openedEnvironment ??= EnvironmentService.withDefaultRasters();
  }

  Future<PersonalTrackSourceStore> _sources() async {
    final injected = sourceStore;
    if (injected != null) return injected;
    final existing = _openedSources;
    if (existing != null) return existing;
    try {
      final opened = await openPersonalTrackSourceStore();
      _openedSources = opened;
      return opened;
    } catch (_) {
      final memory = MemoryPersonalTrackSourceStore();
      _openedSources = memory;
      return memory;
    }
  }

  Future<PosterGeometryStore> _geometry() async {
    final injected = geometryStore;
    if (injected != null) return injected;
    final existing = _openedGeometry;
    if (existing != null) return existing;
    try {
      return _openedGeometry = await openPosterGeometryStore();
    } catch (_) {
      return _openedGeometry = MemoryPosterGeometryStore();
    }
  }

  Future<RaceLiveTrackImportResult> importFile({
    required PickedTrackFile file,
    required ShoeKind? shoe,
    required String id,
  }) async {
    final parsedResult = await parseTrackFileAsync(file, withCandidates: false);
    final parsed = parsedResult.parsed;
    if (parsed == null) {
      throw RaceLiveTrackImportException(
        parsedResult.error ?? 'Не удалось разобрать трек',
      );
    }
    final track = parsed.track;
    final startSec = track.timesSec.first;
    final startUtc = startSec.isFinite
        ? DateTime.fromMillisecondsSinceEpoch(
            (startSec * 1000).round(),
            isUtc: true,
          )
        : null;
    final factorProfile = profile ?? FactorProfile.defaults();

    Future<TrackPlace?>? placeFuture;
    if (track.lats.isNotEmpty) {
      placeFuture = _places
          .lookup(lat: track.lats.first, lon: track.lons.first)
          .catchError((_) => null);
    }
    var runs = const <SurfaceRun>[];
    WeatherSummary? weather;
    if (startUtc != null) {
      try {
        final data = await _service().compute(
          parsed: parsed,
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: startUtc,
          ),
          profile: factorProfile,
          flatPaceSecPerKm: 360,
          movingSecAt: (distanceM) =>
              calibrationElapsedSecAt(parsed, distanceM),
        );
        runs = data.surface;
        weather = WeatherSummary.fromSamples(data.weather);
      } catch (_) {
        runs = const <SurfaceRun>[];
        weather = null;
      }
    }
    final place = placeFuture == null ? null : await placeFuture;
    final built = buildCalibrationTrack(
      id: id,
      name: file.name,
      kind: CalibrationTrackKind.trail,
      parsed: parsed,
      surfaceRuns: runs,
      snowRuns: runs,
      city: place?.city,
      region: place?.region,
      weather: weather,
      shoe: shoe,
      profile: factorProfile,
      createdAt: startUtc,
    );
    final builtTrack = built.track;
    if (builtTrack == null) {
      throw RaceLiveTrackImportException(
        built.error ?? 'Не удалось построить сводку трека',
      );
    }
    if (!builtTrack.hasAutoSurface) {
      try {
        await (await _sources()).write(builtTrack.id, file.content);
      } catch (_) {
        // Трек остаётся в библиотеке без исходника.
      }
    }
    try {
      await (await _geometry()).save(
        builtTrack.id,
        PosterTrackGeometry.fromGpx(track),
      );
    } catch (_) {
      // Без геометрии трек всё равно сохраняется; карта просто не появится.
    }
    final hr = _heartRateStats(parsed.track, parsed.metrics.cumDist2d);
    return RaceLiveTrackImportResult(
      track: builtTrack,
      hrMax: hr.max,
      hrDriftPct: hr.driftPct,
    );
  }

  void dispose() {
    if (_ownsEnvironment) _openedEnvironment?.dispose();
  }
}

({int? max, double? driftPct}) _heartRateStats(
  GpxTrack track,
  List<double> cumulativeM,
) {
  final values = track.heartRates;
  if (values.isEmpty) return (max: null, driftPct: null);
  int? max;
  var totalDistance = 0.0;
  for (final distance in cumulativeM) {
    if (distance.isFinite && distance > totalDistance) totalDistance = distance;
  }
  var firstSum = 0.0;
  var firstCount = 0;
  var secondSum = 0.0;
  var secondCount = 0;
  for (var i = 0; i < track.length; i++) {
    final hr = values[i];
    if (!hr.isFinite || hr <= 0) continue;
    final rounded = hr.round();
    if (max == null || rounded > max) max = rounded;
    if (totalDistance <= 0 || i >= cumulativeM.length) continue;
    if (cumulativeM[i] <= totalDistance / 2) {
      firstSum += hr;
      firstCount++;
    } else {
      secondSum += hr;
      secondCount++;
    }
  }
  double? drift;
  if (firstCount > 0 && secondCount > 0) {
    final firstAvg = firstSum / firstCount;
    final secondAvg = secondSum / secondCount;
    if (firstAvg > 0 && secondAvg > 0) {
      drift = (secondAvg / firstAvg - 1) * 100;
    }
  }
  return (max: max, driftPct: drift);
}
