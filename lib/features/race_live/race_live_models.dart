/// Модели онлайн-результатов RaceResult.
///
/// Здесь только данные: загрузка и разбор JSON живут в
/// `race_result_client.dart`, расчёт мест и отставаний — в
/// `race_live_board.dart`.
library;

/// Источник онлайн-результатов.
enum RaceLiveProvider { raceresult, myrace, otime }

/// Общий контракт конфигурации события для разных провайдеров.
abstract class RaceLiveEventConfig {
  RaceLiveProvider get provider;
  int get eventId;
  String get eventName;
  Map<int, String> get contests;
  List<RaceResultContest> get contestList;
  bool get eventOver;
  bool get supportsLive;
  Map<int, List<RaceLiveCheckpoint>> get checkpoints;
}

/// Привязка дистанции приложения к событию и дистанции RaceResult.
class RaceLiveLink {
  const RaceLiveLink({
    required this.eventId,
    required this.contestId,
    required this.contestName,
    this.provider = RaceLiveProvider.raceresult,
  });

  final int eventId;
  final int contestId;
  final String contestName;
  final RaceLiveProvider provider;

  Map<String, dynamic> toJson() => {
    'provider': provider.name,
    'eventId': eventId,
    'contestId': contestId,
    'contestName': contestName,
  };

  static RaceLiveLink? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final eventId = raw['eventId'];
    final contestId = raw['contestId'];
    final contestName = raw['contestName'];
    if (eventId is! num || contestId is! num) return null;
    if (!eventId.isFinite || !contestId.isFinite) return null;
    if (contestName is! String || contestName.trim().isEmpty) return null;
    final providerRaw = raw['provider'];
    var provider = RaceLiveProvider.raceresult;
    if (providerRaw is String) {
      for (final value in RaceLiveProvider.values) {
        if (value.name == providerRaw) {
          provider = value;
          break;
        }
      }
    }
    return RaceLiveLink(
      eventId: eventId.toInt(),
      contestId: contestId.toInt(),
      contestName: contestName.trim(),
      provider: provider,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is RaceLiveLink &&
        other.eventId == eventId &&
        other.contestId == contestId &&
        other.contestName == contestName &&
        other.provider == provider;
  }

  @override
  int get hashCode => Object.hash(eventId, contestId, contestName, provider);
}

String raceLiveProviderLabel(RaceLiveProvider provider) => switch (provider) {
  RaceLiveProvider.raceresult => 'RaceResult',
  RaceLiveProvider.myrace => 'MyRace',
  RaceLiveProvider.otime => 'O-time',
};

/// Сохранённые настройки онлайн-результатов для одной дистанции.
class RaceLivePrefs {
  const RaceLivePrefs({this.link, this.bib, this.friends = const <String>[]});

  final RaceLiveLink? link;
  final String? bib;
  final List<String> friends;

  RaceLivePrefs copyWith({
    RaceLiveLink? link,
    String? bib,
    List<String>? friends,
    bool clearLink = false,
    bool clearBib = false,
  }) {
    return RaceLivePrefs(
      link: clearLink ? null : (link ?? this.link),
      bib: clearBib ? null : (bib ?? this.bib),
      friends: friends ?? this.friends,
    );
  }

  Map<String, dynamic> toJson() => {
    if (link != null) 'link': link!.toJson(),
    if (bib != null && bib!.trim().isNotEmpty) 'bib': bib!.trim(),
    if (friends.isNotEmpty) 'friends': friends,
  };

  static RaceLivePrefs tryFromJson(dynamic raw) {
    if (raw is! Map) return const RaceLivePrefs();
    final link = RaceLiveLink.tryFromJson(raw['link']);
    final bibRaw = raw['bib'];
    final bib = bibRaw is String && bibRaw.trim().isNotEmpty
        ? bibRaw.trim()
        : null;
    final friendsRaw = raw['friends'];
    final friends = friendsRaw is List
        ? parseRaceLiveFriendBibs(
            friendsRaw.whereType<Object>().map((value) => '$value').join(','),
          )
        : const <String>[];
    return RaceLivePrefs(link: link, bib: bib, friends: friends);
  }
}

/// Разбирает строку с номерами друзей через запятую, точку с запятой или
/// пробел. Дубликаты по нормализованному номеру отбрасываются.
List<String> parseRaceLiveFriendBibs(String raw) {
  final seen = <String>{};
  final result = <String>[];
  for (final part in raw.split(RegExp(r'[,;\s]+'))) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final key = normalizeRaceBib(trimmed);
    if (key.isEmpty || !seen.add(key)) continue;
    result.add(trimmed);
  }
  return result;
}

/// Дистанция RaceResult (`contests` из `live/config`).
class RaceResultContest {
  const RaceResultContest({required this.id, required this.name});

  final int id;
  final String name;
}

/// Чекпойнт дистанции RaceResult из `splits` конфигурации.
class RaceLiveCheckpoint {
  const RaceLiveCheckpoint({
    required this.label,
    required this.aliases,
    required this.number,
    required this.distanceKm,
    required this.isFinish,
  });

  final String label;

  /// Нормализованные подписи (`Label` и `Name` из `splits`).
  final List<String> aliases;

  /// Номер ПП после старта (`1`, `2`, ...). `null` для финиша.
  final int? number;

  /// Километр ПП из подписи (`14.8km - ...`). Для финиша может быть `null`.
  final double? distanceKm;

  final bool isFinish;
}

/// Нормализует подпись чекпойнта для сопоставления с `splits`.
String normalizeRaceLiveLabel(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Разобранный ответ `live/config`.
class RaceResultConfig implements RaceLiveEventConfig {
  const RaceResultConfig({
    required this.eventId,
    required this.key,
    required this.contests,
    required this.listName,
    required this.tabName,
    required this.eventOver,
    this.eventName = '',
    this.checkpoints = const {},
  });

  @override
  RaceLiveProvider get provider => RaceLiveProvider.raceresult;
  @override
  final int eventId;
  @override
  final String eventName;
  final String key;
  @override
  bool get supportsLive => true;

  /// Дистанции события по ID RaceResult.
  @override
  final Map<int, String> contests;

  /// Название опубликованного live-списка для запроса `live/list`.
  final String listName;

  /// Имя вкладки из `Tab.URLName` (обычно `live`).
  final String tabName;

  @override
  final bool eventOver;

  /// Упорядоченные чекпойнты по ID дистанции.
  @override
  final Map<int, List<RaceLiveCheckpoint>> checkpoints;

  @override
  List<RaceResultContest> get contestList {
    final ids = contests.keys.toList()..sort();
    return [
      for (final id in ids) RaceResultContest(id: id, name: contests[id]!),
    ];
  }

  List<RaceLiveCheckpoint> checkpointsForContest(int contestId) =>
      checkpoints[contestId] ?? const [];

  /// Находит чекпойнт по подписи последнего ПП из live-списка.
  RaceLiveCheckpoint? checkpointForLabel(int contestId, String? label) {
    if (label == null) return null;
    final key = normalizeRaceLiveLabel(label);
    if (key.isEmpty) return null;
    for (final checkpoint in checkpointsForContest(contestId)) {
      if (checkpoint.aliases.contains(key)) return checkpoint;
    }
    return null;
  }
}

/// Одна строка live-списка участника.
class RaceLiveEntry {
  const RaceLiveEntry({
    required this.bib,
    required this.bib1,
    required this.placeRaw,
    required this.place,
    required this.splitLabel,
    required this.chipSeconds,
    required this.paceSecondsPerKm,
    this.gunSeconds,
    this.genderRankRaw = '',
    this.genderPlace,
    this.categoryRaw = '',
    this.categoryPlace,
    this.categoryName,
    this.checkpointNumber,
    this.checkpointKm,
    this.isFinish = false,
  });

  final String bib;
  final String bib1;

  /// Место как в ответе: `58`, `DNF`, `DSQ` или пустая строка.
  final String placeRaw;

  /// Числовое место. `null` для DNF/DSQ/пустого значения.
  final int? place;

  /// Последний пройденный чекпойнт (`Finish`, `72km - Рахманово`).
  final String? splitLabel;

  /// Время по чипу на последнем чекпойнте, секунды.
  final int? chipSeconds;

  /// Средний темп, секунд на километр. `null` — в ответе нет данных.
  final int? paceSecondsPerKm;

  /// Время по выстрелу (gun time), секунды.
  final int? gunSeconds;

  /// Место среди своего пола как в ответе (`513`, `DNF` или пусто).
  final String genderRankRaw;

  /// Числовое место среди своего пола.
  final int? genderPlace;

  /// Место в возрастной категории как в ответе (`278. (M40-49)`).
  final String categoryRaw;

  /// Числовое место в возрастной категории.
  final int? categoryPlace;

  /// Название возрастной категории (`M40-49`).
  final String? categoryName;

  /// Номер последнего ПП после старта. `null` — неизвестен или финиш.
  final int? checkpointNumber;

  /// Километр последнего ПП. Для финиша может подставляться из дистанции.
  final double? checkpointKm;

  /// Последний ПП — финиш.
  final bool isFinish;

  String get displayBib => bib.isNotEmpty ? bib : bib1;

  bool matchesBib(String query) {
    final normalized = normalizeRaceBib(query);
    if (normalized.isEmpty) return false;
    return normalizeRaceBib(bib) == normalized ||
        normalizeRaceBib(bib1) == normalized;
  }

  Map<String, dynamic> toJson() => {
    'bib': bib,
    'bib1': bib1,
    'placeRaw': placeRaw,
    if (place != null) 'place': place,
    if (splitLabel != null) 'splitLabel': splitLabel,
    if (chipSeconds != null) 'chipSeconds': chipSeconds,
    if (paceSecondsPerKm != null) 'paceSecondsPerKm': paceSecondsPerKm,
    if (gunSeconds != null) 'gunSeconds': gunSeconds,
    if (genderRankRaw.isNotEmpty) 'genderRankRaw': genderRankRaw,
    if (genderPlace != null) 'genderPlace': genderPlace,
    if (categoryRaw.isNotEmpty) 'categoryRaw': categoryRaw,
    if (categoryPlace != null) 'categoryPlace': categoryPlace,
    if (categoryName != null) 'categoryName': categoryName,
    if (checkpointNumber != null) 'checkpointNumber': checkpointNumber,
    if (checkpointKm != null) 'checkpointKm': checkpointKm,
    if (isFinish) 'isFinish': true,
  };

  static RaceLiveEntry? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final bib = raw['bib'] is String ? raw['bib'] as String : '';
    final bib1 = raw['bib1'] is String ? raw['bib1'] as String : '';
    if (bib.trim().isEmpty && bib1.trim().isEmpty) return null;
    int? intOrNull(dynamic value) =>
        value is num && value.isFinite ? value.toInt() : null;
    double? doubleOrNull(dynamic value) =>
        value is num && value.isFinite ? value.toDouble() : null;
    String? textOrNull(dynamic value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    final placeRaw = raw['placeRaw'] is String ? raw['placeRaw'] as String : '';
    return RaceLiveEntry(
      bib: bib,
      bib1: bib1,
      placeRaw: placeRaw,
      place: intOrNull(raw['place']),
      splitLabel: textOrNull(raw['splitLabel']),
      chipSeconds: intOrNull(raw['chipSeconds']),
      paceSecondsPerKm: intOrNull(raw['paceSecondsPerKm']),
      gunSeconds: intOrNull(raw['gunSeconds']),
      genderRankRaw: raw['genderRankRaw'] is String
          ? raw['genderRankRaw'] as String
          : '',
      genderPlace: intOrNull(raw['genderPlace']),
      categoryRaw: raw['categoryRaw'] is String
          ? raw['categoryRaw'] as String
          : '',
      categoryPlace: intOrNull(raw['categoryPlace']),
      categoryName: textOrNull(raw['categoryName']),
      checkpointNumber: intOrNull(raw['checkpointNumber']),
      checkpointKm: doubleOrNull(raw['checkpointKm']),
      isFinish: raw['isFinish'] == true,
    );
  }
}

/// Сохранённый снимок результатов завершённой гонки.
class RaceLiveCachedResult {
  const RaceLiveCachedResult({
    required this.link,
    required this.entries,
    required this.savedAt,
    required this.eventOver,
    this.liveUpdateIntervalSeconds,
  });

  final RaceLiveLink link;
  final List<RaceLiveEntry> entries;
  final DateTime savedAt;
  final bool eventOver;
  final int? liveUpdateIntervalSeconds;

  Map<String, dynamic> toJson() => {
    'link': link.toJson(),
    'eventOver': eventOver,
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (liveUpdateIntervalSeconds != null)
      'liveUpdateIntervalSeconds': liveUpdateIntervalSeconds,
    'entries': [for (final entry in entries) entry.toJson()],
  };

  static RaceLiveCachedResult? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final link = RaceLiveLink.tryFromJson(raw['link']);
    if (link == null) return null;
    final savedAtRaw = raw['savedAt'];
    final parsedSavedAt = savedAtRaw is String
        ? DateTime.tryParse(savedAtRaw)
        : null;
    if (parsedSavedAt == null) return null;
    final savedAt = parsedSavedAt.toLocal();
    final entriesRaw = raw['entries'];
    if (entriesRaw is! List) return null;
    final entries = <RaceLiveEntry>[];
    for (final item in entriesRaw) {
      final entry = RaceLiveEntry.tryFromJson(item);
      if (entry != null) entries.add(entry);
    }
    final intervalRaw = raw['liveUpdateIntervalSeconds'];
    final interval = intervalRaw is num && intervalRaw.isFinite
        ? intervalRaw.toInt()
        : null;
    return RaceLiveCachedResult(
      link: link,
      entries: List<RaceLiveEntry>.unmodifiable(entries),
      savedAt: savedAt,
      eventOver: raw['eventOver'] == true,
      liveUpdateIntervalSeconds: interval,
    );
  }
}

/// Ответ `live/list`: участники выбранной дистанции и интервал обновления.
class RaceResultListResult {
  const RaceResultListResult({
    required this.entries,
    required this.liveUpdateIntervalSeconds,
  });

  final List<RaceLiveEntry> entries;
  final int? liveUpdateIntervalSeconds;
}

/// Нормализует номер участника для сравнения.
String normalizeRaceBib(String value) {
  final trimmed = value.trim().toUpperCase();
  if (trimmed.isEmpty) return '';
  if (RegExp(r'^\d+$').hasMatch(trimmed)) {
    final digits = trimmed.replaceFirst(RegExp(r'^0+'), '');
    return digits.isEmpty ? '0' : digits;
  }
  return trimmed
      .replaceAll('А', 'A')
      .replaceAll('В', 'B')
      .replaceAll('С', 'C')
      .replaceAll('Е', 'E')
      .replaceAll('К', 'K')
      .replaceAll('М', 'M')
      .replaceAll('Н', 'H')
      .replaceAll('О', 'O')
      .replaceAll('Р', 'P')
      .replaceAll('Т', 'T')
      .replaceAll('Х', 'X');
}

/// Итоговый статус строки RaceResult.
enum RaceLiveEntryStatus { finished, dnf, dsq, other }

RaceLiveEntryStatus raceLiveEntryStatus(RaceLiveEntry entry) {
  if (entry.place != null) return RaceLiveEntryStatus.finished;
  final raw = entry.placeRaw.trim().toUpperCase();
  if (raw.startsWith('DNF')) return RaceLiveEntryStatus.dnf;
  if (raw.startsWith('DSQ')) return RaceLiveEntryStatus.dsq;
  return RaceLiveEntryStatus.other;
}

/// Сводка по стартовавшим выбранной дистанции.
class RaceLiveStats {
  const RaceLiveStats({
    required this.started,
    required this.finished,
    required this.dnf,
    required this.dsq,
  });

  final int started;
  final int finished;
  final int dnf;
  final int dsq;

  static RaceLiveStats fromEntries(Iterable<RaceLiveEntry> entries) {
    var started = 0;
    var finished = 0;
    var dnf = 0;
    var dsq = 0;
    for (final entry in entries) {
      started++;
      switch (raceLiveEntryStatus(entry)) {
        case RaceLiveEntryStatus.finished:
          if (entry.isFinish) finished++;
        case RaceLiveEntryStatus.dnf:
          dnf++;
        case RaceLiveEntryStatus.dsq:
          dsq++;
        case RaceLiveEntryStatus.other:
          break;
      }
    }
    return RaceLiveStats(
      started: started,
      finished: finished,
      dnf: dnf,
      dsq: dsq,
    );
  }
}
