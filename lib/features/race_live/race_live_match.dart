/// Сопоставление названия дистанции приложения с дистанциями RaceResult.
///
/// Названия вводит пользователь, а у RaceResult свои названия (`К40` с
/// кириллической `К`, `50 miles`, `Valhalla Race 100 miles`). Здесь —
/// нормализация, разбор чисел и единиц и аккуратное автосопоставление с
/// запасным ручным выбором в интерфейсе.
library;

/// Кандидат сопоставления дистанции.
class RaceLiveDistanceCandidate {
  const RaceLiveDistanceCandidate({
    required this.contestId,
    required this.name,
    required this.score,
  });

  final int contestId;
  final String name;
  final int score;
}

/// Результат сопоставления: авто-выбор (если уверен) и все кандидаты.
class RaceLiveDistanceMatch {
  const RaceLiveDistanceMatch({
    required this.autoContestId,
    required this.candidates,
  });

  final int? autoContestId;

  /// Кандидаты с ненулевым сходством, от лучшего к худшему.
  final List<RaceLiveDistanceCandidate> candidates;
}

/// Подбирает дистанцию RaceResult по названию дистанции приложения.
///
/// Автовыбор делается только при явном лидере. Если совпадений несколько
/// или нет, [RaceLiveDistanceMatch.autoContestId] равен `null`, и
/// пользователь выбирает дистанцию вручную.
RaceLiveDistanceMatch matchRaceLiveDistance({
  required String distanceName,
  required Map<int, String> contests,
}) {
  final candidates = <RaceLiveDistanceCandidate>[];
  for (final entry in contests.entries) {
    final score = _score(distanceName, entry.value);
    if (score > 0) {
      candidates.add(
        RaceLiveDistanceCandidate(
          contestId: entry.key,
          name: entry.value,
          score: score,
        ),
      );
    }
  }
  candidates.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    return a.contestId.compareTo(b.contestId);
  });

  int? auto;
  if (candidates.isNotEmpty) {
    final best = candidates.first;
    final second = candidates.length > 1 ? candidates[1] : null;
    if (best.score >= 70 &&
        (second == null || best.score - second.score >= 15)) {
      auto = best.contestId;
    }
  }
  return RaceLiveDistanceMatch(autoContestId: auto, candidates: candidates);
}

const Map<String, List<String>> _aliases = {
  // В приложении 100M мигрировала в VR, а на сайте — Valhalla Race 100 miles.
  'vr': ['valhalla'],
  '100m': ['valhalla'],
};

int _score(String userDistance, String contestName) {
  final user = normalizeRaceLiveText(userDistance);
  final contest = normalizeRaceLiveText(contestName);
  if (user.isEmpty || contest.isEmpty) return 0;
  if (user == contest) return 100;

  final userKm = extractRaceLiveDistanceKm(user);
  final contestKm = extractRaceLiveDistanceKm(contest);
  if (userKm != null && contestKm != null) {
    if ((userKm - contestKm).abs() <= 0.05) return 85;
    // Если обе стороны явно называют разную дистанцию, не путаем K40 и K70.
    return 0;
  }

  final aliases = _aliases[user];
  if (aliases != null) {
    for (final alias in aliases) {
      if (RegExp('(^| )${RegExp.escape(alias)}( |\$)').hasMatch(contest)) {
        return 75;
      }
    }
  }

  if (_containsWholePhrase(contest, user)) return 65;

  final userTokens = user.split(' ').where((token) => token.isNotEmpty);
  if (userTokens.isNotEmpty &&
      userTokens.every((token) {
        return _containsWholePhrase(contest, token);
      })) {
    return 60;
  }
  return 0;
}

bool _containsWholePhrase(String haystack, String phrase) {
  if (phrase.isEmpty) return false;
  return RegExp('(^| )${RegExp.escape(phrase)}( |\$)').hasMatch(haystack);
}

/// Нормализует название: регистр, пунктуацию, единицы и кириллические
/// двойники латинских букв.
String normalizeRaceLiveText(String value) {
  var text = value.trim().toLowerCase().replaceAll('ё', 'е');
  text = text.replaceAllMapped(
    RegExp(r'(\d),(\d)'),
    (match) => '${match[1]}.${match[2]}',
  );
  text = text
      .replaceAll(RegExp(r'километр\w*'), 'km')
      .replaceAll('миль', 'miles')
      .replaceAll('мили', 'miles')
      .replaceAll('миля', 'miles')
      .replaceAll('мили', 'miles');
  const homoglyphs = {
    'а': 'a',
    'в': 'b',
    'е': 'e',
    'к': 'k',
    'м': 'm',
    'н': 'h',
    'о': 'o',
    'р': 'p',
    'с': 'c',
    'т': 't',
    'у': 'y',
    'х': 'x',
  };
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(homoglyphs[char] ?? char);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9.]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

/// Достаёт дистанцию в километрах из нормализованного названия.
///
/// Понимает `K70`, `70 км`, `50 miles`, `50M` (мили в этом приложении),
/// `2К` и одиночное число (`177`). `null` — дистанции в строке нет.
double? extractRaceLiveDistanceKm(String normalized) {
  final prefixed = RegExp(r'(?:^| )k\s*(\d+(?:\.\d+)?)(?= |$)')
      .firstMatch(normalized);
  if (prefixed != null) {
    final value = double.tryParse(prefixed.group(1)!);
    if (value != null && value.isFinite && value > 0) return value;
  }

  final withUnit = RegExp(r'(\d+(?:\.\d+)?)\s*(km|k|miles|mile|mi|m)(?= |$)')
      .firstMatch(normalized);
  if (withUnit != null) {
    final value = double.tryParse(withUnit.group(1)!);
    final unit = withUnit.group(2)!;
    if (value != null && value.isFinite && value > 0) {
      if (unit == 'km' || unit == 'k') return value;
      return value * 1.609344;
    }
  }

  if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(normalized)) {
    final value = double.tryParse(normalized);
    if (value != null && value.isFinite && value > 0) return value;
  }
  return null;
}
