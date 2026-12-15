/// История GPS для текущего темпа на карте.
///
/// Экран карты останавливает поток при сворачивании приложения и при ручном
/// выключении сервиса. Чтобы после короткого возврата темп не начинался с
/// нуля, последние измерения хранятся по id трека в `SharedPreferences`.
/// Долгие паузы не очищают историю принудительно: точки просто выпадают из
/// скользящего окна. Чистая логика окна — в `live_checkpoint.dart`.
library;

import 'package:latlong2/latlong.dart';

import '../../core/persisted_json_store.dart';
import 'live_checkpoint.dart';

/// Читает и сохраняет историю [LivePosition] для каждого трека.
class LiveHistoryStore {
  LiveHistoryStore({PersistedJsonStore? store})
    : _store = store ?? PersistedJsonStore(storageKey: 'track_live_history_v1');

  /// Больше 500 точек не нужно: при интервале 8 с это больше часа, а окно
  /// темпа всё равно 20 минут.
  static const int maxSamples = 500;

  /// Старые треки вытесняются: история нужна только для недавних забегов.
  static const int maxTracks = 5;

  final PersistedJsonStore _store;
  final Map<String, List<LivePosition>> _tracks = {};
  final Map<String, int> _savedAt = {};
  bool _loaded = false;

  /// Загружает историю один раз. Повреждённые записи пропускаются.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.load();
    final tracks = raw?['tracks'];
    if (tracks is! Map) return;
    for (final entry in tracks.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty) continue;
      final value = entry.value;
      if (value is! Map) continue;
      var samples = _decodeSamples(value['samples']);
      if (samples.isEmpty) continue;
      if (samples.length > maxSamples) {
        samples = samples.sublist(samples.length - maxSamples);
      }
      _tracks[key] = samples;
      final savedAt = value['savedAtMs'];
      _savedAt[key] = savedAt is int ? savedAt : 0;
    }
    _pruneTracks();
  }

  /// История трека в порядке времени. Пустой список, если данных нет.
  List<LivePosition> historyFor(String trackId) =>
      List<LivePosition>.unmodifiable(
        _tracks[trackId] ?? const <LivePosition>[],
      );

  void save(String trackId, List<LivePosition> samples) {
    if (samples.isEmpty) {
      clear(trackId);
      return;
    }
    final start = samples.length > maxSamples ? samples.length - maxSamples : 0;
    _tracks[trackId] = List<LivePosition>.of(samples.sublist(start));
    _savedAt[trackId] = DateTime.now().millisecondsSinceEpoch;
    _pruneTracks();
    _schedule();
  }

  void clear(String trackId) {
    if (_tracks.remove(trackId) == null && !_savedAt.containsKey(trackId)) {
      return;
    }
    _savedAt.remove(trackId);
    _schedule();
  }

  Future<void> flush() => _store.flush();

  void dispose() => _store.dispose();

  void _pruneTracks() {
    while (_tracks.length > maxTracks) {
      String? oldest;
      var oldestAt = 1 << 62;
      for (final entry in _savedAt.entries) {
        if (!_tracks.containsKey(entry.key)) continue;
        if (entry.value < oldestAt) {
          oldestAt = entry.value;
          oldest = entry.key;
        }
      }
      if (oldest == null) {
        // Страховка от зацикливания, если карты рассинхронизировались.
        _tracks.remove(_tracks.keys.first);
        break;
      }
      _tracks.remove(oldest);
      _savedAt.remove(oldest);
    }
  }

  void _schedule() {
    _store.schedule(() {
      return {
        'tracks': {
          for (final entry in _tracks.entries)
            entry.key: {
              'savedAtMs': _savedAt[entry.key] ?? 0,
              'samples': [for (final sample in entry.value) _encode(sample)],
            },
        },
      };
    });
  }

  static List<dynamic> _encode(LivePosition sample) => [
    sample.time.millisecondsSinceEpoch,
    sample.point.latitude,
    sample.point.longitude,
    sample.accuracyM,
    sample.speedMps,
  ];

  static List<LivePosition> _decodeSamples(dynamic raw) {
    if (raw is! List) return const <LivePosition>[];
    final result = <LivePosition>[];
    for (final item in raw) {
      if (item is! List || item.length < 3) continue;
      final ms = item[0];
      final lat = item[1];
      final lon = item[2];
      if (ms is! num || lat is! num || lon is! num) continue;
      if (!lat.isFinite || !lon.isFinite) continue;
      final accuracy = item.length > 3 && item[3] is num
          ? (item[3] as num).toDouble()
          : null;
      final speed = item.length > 4 && item[4] is num
          ? (item[4] as num).toDouble()
          : null;
      result.add(
        LivePosition(
          point: LatLng(lat.toDouble(), lon.toDouble()),
          time: DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
          accuracyM: accuracy,
          speedMps: speed,
        ),
      );
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }
}
