/// Связь личного трека из библиотеки с результатом RaceResult.
///
/// Сводка трека остаётся в `calibration_tracks_v2`, а здесь хранится
/// небольшой паспорт гонки: событие, дистанция, номер, итоговые места и
/// времена, пульс. По нему экран итогов находит уже загруженный трек и
/// строит личную историю.
library;

import '../../core/persisted_json_store.dart';
import 'race_live_models.dart';

class RaceLiveTrackRecord {
  const RaceLiveTrackRecord({
    required this.trackId,
    required this.eventName,
    required this.distanceName,
    required this.bib,
    required this.savedAt,
    this.eventId,
    this.contestId,
    this.chipSeconds,
    this.gunSeconds,
    this.status = 'finish',
    this.placeOverall,
    this.placeGender,
    this.placeCategory,
    this.categoryName,
    this.started,
    this.finished,
    this.dnf,
    this.dsq,
    this.hrMax,
    this.hrDriftPct,
  });

  final String trackId;
  final String eventName;
  final String distanceName;
  final String bib;
  final DateTime savedAt;
  final int? eventId;
  final int? contestId;
  final int? chipSeconds;
  final int? gunSeconds;

  /// `finish`, `dnf` или `dsq`.
  final String status;
  final int? placeOverall;
  final int? placeGender;
  final int? placeCategory;
  final String? categoryName;
  final int? started;
  final int? finished;
  final int? dnf;
  final int? dsq;
  final int? hrMax;
  final double? hrDriftPct;

  bool matchesRace({
    required String eventName,
    required String distanceName,
    required String bib,
    int? eventId,
    int? contestId,
  }) {
    if (this.eventId != null && eventId != null && this.eventId != eventId) {
      return false;
    }
    if (this.contestId != null &&
        contestId != null &&
        this.contestId != contestId) {
      return false;
    }
    return this.eventName == eventName &&
        this.distanceName == distanceName &&
        normalizeRaceBib(this.bib) == normalizeRaceBib(bib);
  }

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'eventName': eventName,
    'distanceName': distanceName,
    'bib': bib,
    'savedAtMs': savedAt.millisecondsSinceEpoch,
    if (eventId != null) 'eventId': eventId,
    if (contestId != null) 'contestId': contestId,
    if (chipSeconds != null) 'chipSeconds': chipSeconds,
    if (gunSeconds != null) 'gunSeconds': gunSeconds,
    'status': status,
    if (placeOverall != null) 'placeOverall': placeOverall,
    if (placeGender != null) 'placeGender': placeGender,
    if (placeCategory != null) 'placeCategory': placeCategory,
    if (categoryName != null) 'categoryName': categoryName,
    if (started != null) 'started': started,
    if (finished != null) 'finished': finished,
    if (dnf != null) 'dnf': dnf,
    if (dsq != null) 'dsq': dsq,
    if (hrMax != null) 'hrMax': hrMax,
    if (hrDriftPct != null) 'hrDriftPct': hrDriftPct,
  };

  static RaceLiveTrackRecord? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final trackId = raw['trackId'];
    final eventName = raw['eventName'];
    final distanceName = raw['distanceName'];
    final bib = raw['bib'];
    final savedAtMs = raw['savedAtMs'];
    if (trackId is! String ||
        trackId.isEmpty ||
        eventName is! String ||
        distanceName is! String ||
        bib is! String ||
        bib.trim().isEmpty ||
        savedAtMs is! num) {
      return null;
    }
    int? readInt(dynamic value) =>
        value is num && value.isFinite ? value.toInt() : null;
    double? readDouble(dynamic value) =>
        value is num && value.isFinite ? value.toDouble() : null;
    final statusRaw = raw['status'];
    final status = statusRaw is String && statusRaw.isNotEmpty
        ? statusRaw
        : 'finish';
    return RaceLiveTrackRecord(
      trackId: trackId,
      eventName: eventName,
      distanceName: distanceName,
      bib: bib.trim(),
      savedAt: DateTime.fromMillisecondsSinceEpoch(savedAtMs.toInt()),
      eventId: readInt(raw['eventId']),
      contestId: readInt(raw['contestId']),
      chipSeconds: readInt(raw['chipSeconds']),
      gunSeconds: readInt(raw['gunSeconds']),
      status: status,
      placeOverall: readInt(raw['placeOverall']),
      placeGender: readInt(raw['placeGender']),
      placeCategory: readInt(raw['placeCategory']),
      categoryName: raw['categoryName'] is String
          ? raw['categoryName'] as String
          : null,
      started: readInt(raw['started']),
      finished: readInt(raw['finished']),
      dnf: readInt(raw['dnf']),
      dsq: readInt(raw['dsq']),
      hrMax: readInt(raw['hrMax']),
      hrDriftPct: readDouble(raw['hrDriftPct']),
    );
  }
}

class RaceLiveTrackRecordStore {
  RaceLiveTrackRecordStore({PersistedJsonStore? store})
    : _store =
          store ??
          PersistedJsonStore(
            storageKey: 'race_live_tracks_v1',
            debounce: const Duration(milliseconds: 300),
          );

  final PersistedJsonStore _store;
  final Map<String, RaceLiveTrackRecord> _records = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.load();
    final records = raw?['records'];
    if (records is! Map) return;
    for (final entry in records.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final record = RaceLiveTrackRecord.tryFromJson(entry.value);
      if (record != null) _records[record.trackId] = record;
    }
  }

  List<RaceLiveTrackRecord> get records =>
      List<RaceLiveTrackRecord>.unmodifiable(_records.values);

  RaceLiveTrackRecord? forTrack(String trackId) => _records[trackId];

  RaceLiveTrackRecord? forRace({
    required String eventName,
    required String distanceName,
    required String bib,
    int? eventId,
    int? contestId,
  }) {
    for (final record in _records.values) {
      if (record.matchesRace(
        eventName: eventName,
        distanceName: distanceName,
        bib: bib,
        eventId: eventId,
        contestId: contestId,
      )) {
        return record;
      }
    }
    return null;
  }

  void saveRecord(RaceLiveTrackRecord record) {
    _records[record.trackId] = record;
    _persist();
  }

  void removeRecord(String trackId) {
    if (_records.remove(trackId) == null) return;
    _persist();
  }

  void _persist() {
    _store.schedule(() {
      return {
        'records': {
          for (final entry in _records.entries) entry.key: entry.value.toJson(),
        },
      };
    });
  }

  Future<void> flush() => _store.flush();

  void dispose() => _store.dispose();
}
