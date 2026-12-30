/// Расчёт топ-10, соседей пользователя и отставания по времени.
///
/// Логика чистая: получает уже разобранные строки RaceResult, не знает о
/// сети и интерфейсе.
library;

import 'race_live_models.dart';
import 'race_live_time.dart';

/// Строка списка с разницей времени относительно пользователя.
class RaceLiveStanding {
  const RaceLiveStanding({
    required this.entry,
    required this.timeDifferenceSeconds,
    required this.estimated,
    this.isFriend = false,
  });

  final RaceLiveEntry entry;

  /// `entry.chipSeconds - user.chipSeconds`; положительное значение —
  /// участник позже пользователя, отрицательное — раньше (впереди).
  final int? timeDifferenceSeconds;

  /// Разница оценена по темпу, потому что участники на разных чекпойнтах.
  final bool estimated;

  /// Участник выбран пользователем как друг.
  final bool isFriend;
}

/// Готовая таблица для экрана: пользователь, топ-10 и соседи.
class RaceLiveBoard {
  const RaceLiveBoard({
    required this.user,
    required this.top,
    required this.ahead,
    required this.behind,
    required this.rankedCount,
    this.finishDistanceKm,
    this.stats = const RaceLiveStats(started: 0, finished: 0, dnf: 0, dsq: 0),
    this.friendResults = const <RaceLiveStanding>[],
    this.gapToWinnerSeconds,
    this.gapToCategoryWinnerSeconds,
    this.overallPercentile,
    this.categoryPercentile,
    this.categoryFinishers,
  });

  final RaceLiveEntry user;

  /// Первые десять мест дистанции.
  final List<RaceLiveStanding> top;

  /// До десяти ближайших мест впереди пользователя плюс друзья дальше
  /// впереди, которых нет в топ-10 и ближайших (по возрастанию места).
  final List<RaceLiveStanding> ahead;

  /// До десяти ближайших мест позади пользователя плюс друзья дальше
  /// позади, которых нет в топ-10 и ближайших (по возрастанию места).
  final List<RaceLiveStanding> behind;

  final int rankedCount;

  /// Километр финиша для строк с последним ПП `Finish`.
  final double? finishDistanceKm;

  /// Сколько стартовало, финишировало, DNF и DSQ на дистанции.
  final RaceLiveStats stats;

  /// Найденные друзья для итоговой сводки (в порядке мест).
  final List<RaceLiveStanding> friendResults;

  /// Отставание от победителя дистанции по времени чипа, сек.
  final int? gapToWinnerSeconds;

  /// Отставание от победителя возрастной категории, сек.
  final int? gapToCategoryWinnerSeconds;

  /// Доля финишировавших, которые оказались впереди пользователя, %.
  final double? overallPercentile;

  /// То же внутри возрастной категории, %.
  final double? categoryPercentile;

  /// Сколько участников финишировало в категории пользователя.
  final int? categoryFinishers;

  /// Строка самого пользователя для вставки между соседями.
  RaceLiveStanding get userStanding => RaceLiveStanding(
    entry: user,
    timeDifferenceSeconds: user.chipSeconds == null ? null : 0,
    estimated: false,
  );
}

/// Собирает таблицу вокруг участника с номером [bib].
///
/// Возвращает `null`, если номер не найден на выбранной дистанции.
/// [friends] — номера друзей: они помечаются в строках; если друга нет в
/// топ-10 и ближайших соседях, он дописывается к соседям впереди (до
/// ближайших) или позади (после ближайших).
/// [finishDistanceKm] нужен только для оценки разницы, когда участники
/// находятся на разных чекпойнтах.
RaceLiveBoard? buildRaceLiveBoard({
  required List<RaceLiveEntry> entries,
  required String bib,
  Iterable<String> friends = const <String>[],
  double? finishDistanceKm,
}) {
  final normalized = normalizeRaceBib(bib);
  if (normalized.isEmpty) return null;

  final matching = entries.where((entry) => entry.matchesBib(bib)).toList();
  if (matching.isEmpty) return null;

  // Если по номеру встретились строки с местом и без, показываем участника
  // с местом: это его актуальная строка в протоколе.
  var user = matching.first;
  for (final entry in matching) {
    if (entry.place != null) {
      user = entry;
      break;
    }
  }

  final ranked = entries.where((entry) => entry.place != null).toList()
    ..sort((a, b) {
      final byPlace = a.place!.compareTo(b.place!);
      if (byPlace != 0) return byPlace;
      final aChip = a.chipSeconds;
      final bChip = b.chipSeconds;
      if (aChip != null && bChip != null) {
        final byChip = aChip.compareTo(bChip);
        if (byChip != 0) return byChip;
      } else if (aChip != null) {
        return -1;
      } else if (bChip != null) {
        return 1;
      }
      return a.displayBib.compareTo(b.displayBib);
    });

  final friendKeys = friends
      .map(normalizeRaceBib)
      .where((key) => key.isNotEmpty && key != normalized)
      .toSet();

  bool isFriend(RaceLiveEntry entry) {
    if (friendKeys.isEmpty) return false;
    return friendKeys.contains(normalizeRaceBib(entry.bib)) ||
        friendKeys.contains(normalizeRaceBib(entry.bib1));
  }

  RaceLiveStanding standing(RaceLiveEntry entry) {
    final diff = _difference(
      user: user,
      other: entry,
      finishDistanceKm: finishDistanceKm,
    );
    return RaceLiveStanding(
      entry: entry,
      timeDifferenceSeconds: diff.seconds,
      estimated: diff.estimated,
      isFriend: isFriend(entry),
    );
  }

  final topEntries = ranked.take(10).toList(growable: false);
  final top = topEntries.map(standing).toList(growable: false);
  final userIndex = ranked.indexOf(user);
  final nearestAhead = <RaceLiveEntry>[];
  final nearestBehind = <RaceLiveEntry>[];
  if (userIndex >= 0) {
    final start = userIndex - 10 < 0 ? 0 : userIndex - 10;
    for (var index = start; index < userIndex; index++) {
      nearestAhead.add(ranked[index]);
    }
    final end = userIndex + 11 > ranked.length ? ranked.length : userIndex + 11;
    for (var index = userIndex + 1; index < end; index++) {
      nearestBehind.add(ranked[index]);
    }
  }

  // Уже показанные номера: топ-10 и ближайшие соседи. Друзей из этого
  // множества не дублируем отдельными строками, только подсвечиваем.
  final shownKeys = <String>{};
  void rememberShown(RaceLiveEntry entry) {
    for (final value in [entry.bib, entry.bib1]) {
      final key = normalizeRaceBib(value);
      if (key.isNotEmpty) shownKeys.add(key);
    }
  }

  for (final entry in topEntries) {
    rememberShown(entry);
  }
  for (final entry in nearestAhead) {
    rememberShown(entry);
  }
  for (final entry in nearestBehind) {
    rememberShown(entry);
  }

  final extraAhead = <({int index, RaceLiveEntry entry})>[];
  final extraBehind = <({int index, RaceLiveEntry entry})>[];
  for (final friendKey in friendKeys) {
    final index = ranked.indexWhere(
      (entry) =>
          normalizeRaceBib(entry.bib) == friendKey ||
          normalizeRaceBib(entry.bib1) == friendKey,
    );
    if (index < 0) continue;
    final entry = ranked[index];
    if (entry.matchesBib(bib)) continue;
    if (shownKeys.contains(friendKey)) continue;
    if (userIndex >= 0 && index < userIndex) {
      extraAhead.add((index: index, entry: entry));
    } else {
      extraBehind.add((index: index, entry: entry));
    }
  }
  extraAhead.sort((a, b) => a.index.compareTo(b.index));
  extraBehind.sort((a, b) => a.index.compareTo(b.index));

  final ahead = <RaceLiveStanding>[
    for (final item in extraAhead) standing(item.entry),
    for (final entry in nearestAhead) standing(entry),
  ];
  final behind = <RaceLiveStanding>[
    for (final entry in nearestBehind) standing(entry),
    for (final item in extraBehind) standing(item.entry),
  ];

  final stats = RaceLiveStats.fromEntries(entries);
  final friendResults = <RaceLiveStanding>[];
  final seenFriends = <String>{};
  for (final friendKey in friendKeys) {
    if (!seenFriends.add(friendKey)) continue;
    final entry = entries.where((item) {
      return normalizeRaceBib(item.bib) == friendKey ||
          normalizeRaceBib(item.bib1) == friendKey;
    });
    if (entry.isEmpty) continue;
    final matches = entry.toList()
      ..sort((a, b) {
        final aPlace = a.place;
        final bPlace = b.place;
        if (aPlace != null && bPlace != null) {
          return aPlace.compareTo(bPlace);
        }
        if (aPlace != null) return -1;
        if (bPlace != null) return 1;
        return a.displayBib.compareTo(b.displayBib);
      });
    if (matches.first.matchesBib(bib)) continue;
    friendResults.add(standing(matches.first));
  }
  friendResults.sort((a, b) {
    final aPlace = a.entry.place;
    final bPlace = b.entry.place;
    if (aPlace != null && bPlace != null) return aPlace.compareTo(bPlace);
    if (aPlace != null) return -1;
    if (bPlace != null) return 1;
    return 0;
  });

  final winner = ranked.isEmpty ? null : ranked.first;
  final userChip = user.chipSeconds;
  final gapToWinner =
      user.place != null &&
          userChip != null &&
          winner != null &&
          winner.chipSeconds != null
      ? userChip - winner.chipSeconds!
      : null;
  final categoryName = user.categoryName;
  RaceLiveEntry? categoryWinner;
  var categoryFinishers = 0;
  if (categoryName != null && user.categoryPlace != null) {
    for (final entry in ranked) {
      if (entry.categoryName != categoryName) continue;
      if (entry.categoryPlace != null) categoryFinishers++;
      if (entry.categoryPlace == 1) categoryWinner ??= entry;
    }
  }
  final gapToCategoryWinner =
      user.categoryPlace != null &&
          userChip != null &&
          categoryWinner != null &&
          categoryWinner.chipSeconds != null
      ? userChip - categoryWinner.chipSeconds!
      : null;
  final overallPercentile = user.place != null && stats.finished > 0
      ? user.place! / stats.finished * 100
      : null;
  final categoryPercentile = user.categoryPlace != null && categoryFinishers > 0
      ? user.categoryPlace! / categoryFinishers * 100
      : null;

  return RaceLiveBoard(
    user: user,
    top: top,
    ahead: ahead,
    behind: behind,
    rankedCount: ranked.length,
    finishDistanceKm: finishDistanceKm,
    stats: stats,
    friendResults: friendResults,
    gapToWinnerSeconds: gapToWinner,
    gapToCategoryWinnerSeconds: gapToCategoryWinner,
    overallPercentile: overallPercentile,
    categoryPercentile: categoryPercentile,
    categoryFinishers: categoryFinishers > 0 ? categoryFinishers : null,
  );
}

({int? seconds, bool estimated}) _difference({
  required RaceLiveEntry user,
  required RaceLiveEntry other,
  double? finishDistanceKm,
}) {
  final userChip = user.chipSeconds;
  final otherChip = other.chipSeconds;
  if (userChip == null || otherChip == null) {
    return (seconds: null, estimated: false);
  }
  final userLabel = user.splitLabel?.trim().toLowerCase();
  final otherLabel = other.splitLabel?.trim().toLowerCase();
  if (userLabel != null &&
      userLabel.isNotEmpty &&
      otherLabel != null &&
      otherLabel.isNotEmpty &&
      userLabel == otherLabel) {
    return (seconds: otherChip - userChip, estimated: false);
  }

  final pace = other.paceSecondsPerKm;
  if (pace == null || pace <= 0) {
    return (seconds: null, estimated: false);
  }
  final userKm = parseRaceLiveCheckpointKm(
    user.splitLabel,
    finishDistanceKm: finishDistanceKm,
  );
  final otherKm = parseRaceLiveCheckpointKm(
    other.splitLabel,
    finishDistanceKm: finishDistanceKm,
  );
  if (userKm == null || otherKm == null) {
    return (seconds: null, estimated: false);
  }
  // Пересчитываем время другого участника к чекпойнту пользователя по его
  // среднему темпу. Если он дальше по трассе, время в точке пользователя
  // будет раньше его текущего времени, и разница выйдет отрицательной.
  final predicted = otherChip + ((userKm - otherKm) * pace).round();
  return (seconds: predicted - userChip, estimated: true);
}
