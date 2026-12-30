/// Клиент O-time (`reg.o-time.ru`) — ручной разбор HTML-протокола.
///
/// O-time отдаёт результаты обычной HTML-страницей в windows-1251.
/// У события может быть несколько дистанций (`select[name=dist]`); у
/// некоторых событий live-результаты встроены через RaceResult RRPublish —
/// тогда контроллер автоматически переключает источник на RaceResult.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'race_live_match.dart';
import 'race_live_models.dart';
import 'race_live_time.dart';
import 'race_result_client.dart';

/// Разбирает ID события из ссылки `reg.o-time.ru/race/26002` или
/// `race.php?event=26002...`.
int? parseOtimeEventId(String input) {
  final text = input.trim();
  final race = RegExp(
    r'o-time\.ru/race/(\d+)',
    caseSensitive: false,
  ).firstMatch(text);
  if (race != null) {
    final value = int.tryParse(race.group(1)!);
    if (value != null && value > 0) return value;
  }
  final php = RegExp(
    r'o-time\.ru/race\.php\?[^\s#]*\bevent=(\d+)',
    caseSensitive: false,
  ).firstMatch(text);
  if (php != null) {
    final value = int.tryParse(php.group(1)!);
    if (value != null && value > 0) return value;
  }
  return null;
}

/// Декодирует windows-1251 (cp1251) в строку.
String decodeWindows1251(List<int> bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    if (byte < 0x80) {
      buffer.writeCharCode(byte);
    } else {
      buffer.writeCharCode(_cp1251Upper[byte - 0x80]);
    }
  }
  return buffer.toString();
}

const List<int> _cp1251Upper = [
  1026,
  1027,
  8218,
  1107,
  8222,
  8230,
  8224,
  8225,
  8364,
  8240,
  1033,
  8249,
  1034,
  1036,
  1035,
  1039,
  1106,
  8216,
  8217,
  8220,
  8221,
  8226,
  8211,
  8212,
  65533,
  8482,
  1113,
  8250,
  1114,
  1116,
  1115,
  1119,
  160,
  1038,
  1118,
  1032,
  164,
  1168,
  166,
  167,
  1025,
  169,
  1028,
  171,
  172,
  173,
  174,
  1031,
  176,
  177,
  1030,
  1110,
  1169,
  181,
  182,
  183,
  1105,
  8470,
  1108,
  187,
  1112,
  1029,
  1109,
  1111,
  1040,
  1041,
  1042,
  1043,
  1044,
  1045,
  1046,
  1047,
  1048,
  1049,
  1050,
  1051,
  1052,
  1053,
  1054,
  1055,
  1056,
  1057,
  1058,
  1059,
  1060,
  1061,
  1062,
  1063,
  1064,
  1065,
  1066,
  1067,
  1068,
  1069,
  1070,
  1071,
  1072,
  1073,
  1074,
  1075,
  1076,
  1077,
  1078,
  1079,
  1080,
  1081,
  1082,
  1083,
  1084,
  1085,
  1086,
  1087,
  1088,
  1089,
  1090,
  1091,
  1092,
  1093,
  1094,
  1095,
  1096,
  1097,
  1098,
  1099,
  1100,
  1101,
  1102,
  1103,
];

class OtimeDistance {
  const OtimeDistance({
    required this.id,
    required this.name,
    required this.fetchUrl,
    this.km,
  });

  final int id;
  final String name;
  final String fetchUrl;
  final double? km;
}

class OtimeConfig implements RaceLiveEventConfig {
  const OtimeConfig({
    required this.eventId,
    required this.eventName,
    required this.contests,
    required this.distances,
    this.embeddedRaceResultEventId,
    this.eventOver = false,
  });

  @override
  RaceLiveProvider get provider => RaceLiveProvider.otime;
  @override
  final int eventId;
  @override
  final String eventName;
  @override
  final Map<int, String> contests;
  final Map<int, OtimeDistance> distances;

  /// Если на странице O-time встроен RaceResult — его ID события.
  final int? embeddedRaceResultEventId;

  @override
  final bool eventOver;
  @override
  bool get supportsLive => false;
  @override
  Map<int, List<RaceLiveCheckpoint>> get checkpoints => const {};

  @override
  List<RaceResultContest> get contestList {
    final ids = contests.keys.toList()..sort();
    return [
      for (final id in ids) RaceResultContest(id: id, name: contests[id]!),
    ];
  }
}

/// Определяет, завершено ли событие O-time, по дате в заголовке (`дд.мм.гггг`).
///
/// Учитывает запас в двое суток на многодневные ультра-гонки.
bool isOtimeEventOver(String eventName, DateTime now) {
  final match = RegExp(r'(\d{1,2})\.(\d{1,2})\.(\d{4})').firstMatch(eventName);
  if (match == null) return false;
  final day = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final year = int.tryParse(match.group(3)!);
  if (day == null || month == null || year == null) return false;
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return false;
  }
  return now.isAfter(date.add(const Duration(days: 2)));
}

class OtimeClient {
  OtimeClient({
    http.Client? client,
    String baseUrl = 'https://reg.o-time.ru',
    this.timeout = const Duration(seconds: 25),
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _now = now ?? DateTime.now;

  final http.Client _client;
  final bool _ownsClient;
  final String _baseUrl;
  final Duration timeout;
  final DateTime Function() _now;

  static const String _userAgent =
      'uRunCalc/2.0 (com.reddragondisciple.uruncalc)';

  Future<OtimeConfig> fetchConfig(int eventId) async {
    final pageUri = Uri.parse('$_baseUrl/race/$eventId');
    final html = await _getHtml(pageUri);
    final eventName = _parseEventName(html, eventId);

    final embedded = RegExp(
      r'''new\s+RRPublish\s*\(\s*[^,]+,\s*(\d+)\s*,\s*["']live["']''',
      caseSensitive: false,
    ).firstMatch(html);
    final embeddedId = embedded == null
        ? null
        : int.tryParse(embedded.group(1)!);

    final distances = <int, OtimeDistance>{};
    final contests = <int, String>{};
    final select = RegExp(
      r'''<select[^>]*name=["']?dist["']?[^>]*>([\s\S]*?)</select>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (select != null) {
      final options = RegExp(
        r'''<option[^>]*value=["']([^"']+)["'][^>]*>([\s\S]*?)</option>''',
        caseSensitive: false,
      ).allMatches(select.group(1)!);
      var id = 0;
      for (final option in options) {
        final rawUrl = _unescapeHtml(option.group(1)!).trim();
        final name = _stripTags(_unescapeHtml(option.group(2)!)).trim();
        if (rawUrl.isEmpty || name.isEmpty) continue;
        try {
          final uri = Uri.parse(_baseUrl).resolve(rawUrl).removeFragment();
          final km = extractRaceLiveDistanceKm(normalizeRaceLiveText(name));
          id++;
          distances[id] = OtimeDistance(
            id: id,
            name: name,
            fetchUrl: uri.toString(),
            km: km,
          );
          contests[id] = name;
        } catch (_) {
          continue;
        }
      }
    }
    if (distances.isEmpty && embeddedId == null) {
      throw const RaceLiveException(
        RaceLiveErrorKind.format,
        detail: 'O-time: no distances',
      );
    }
    return OtimeConfig(
      eventId: eventId,
      eventName: eventName,
      contests: contests,
      distances: distances,
      embeddedRaceResultEventId: embeddedId,
      eventOver: isOtimeEventOver(eventName, _now()),
    );
  }

  Future<RaceResultListResult> fetchList({
    required OtimeConfig config,
    required int contestId,
  }) async {
    final distance = config.distances[contestId];
    if (distance == null) {
      throw const RaceLiveException(
        RaceLiveErrorKind.format,
        detail: 'O-time: distance not found',
      );
    }
    final html = await _getHtml(Uri.parse(distance.fetchUrl));
    final entries = parseOtimeResults(html, distance: distance);
    return RaceResultListResult(
      entries: entries,
      liveUpdateIntervalSeconds: null,
    );
  }

  Future<String> _getHtml(Uri uri) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': _userAgent,
              'Accept': 'text/html,application/xhtml+xml',
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const RaceLiveException(RaceLiveErrorKind.timeout);
    } on http.ClientException catch (error) {
      throw RaceLiveException(RaceLiveErrorKind.network, detail: '$error');
    } catch (error) {
      throw RaceLiveException(RaceLiveErrorKind.network, detail: '$error');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RaceLiveException(
        RaceLiveErrorKind.http,
        statusCode: response.statusCode,
      );
    }
    final bytes = Uint8List.fromList(response.bodyBytes);
    return decodeWindows1251(bytes);
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

/// Разбирает HTML-таблицу результатов выбранной дистанции O-time.
List<RaceLiveEntry> parseOtimeResults(
  String html, {
  required OtimeDistance distance,
}) {
  final starts = RegExp(
    r'<div class="results[12]"[^>]*>',
    caseSensitive: false,
  ).allMatches(html).toList();
  final entries = <RaceLiveEntry>[];
  for (var index = 0; index < starts.length; index++) {
    final start = starts[index].start;
    final end = index + 1 < starts.length
        ? starts[index + 1].start
        : html.length;
    final block = html.substring(start, end);
    final rankRaw = _stripTags(
      _firstMatch(block, r'<div class="rank">([\s\S]*?)</div>'),
    ).trim();
    final bib = _stripTags(
      _firstMatch(block, r'<div class="rbib">([\s\S]*?)</div>'),
    ).trim();
    if (bib.isEmpty) continue;
    final rres = _firstMatch(block, r'<div class="rres">([\s\S]*?)</div>');
    final times = RegExp(r'(\d+):(\d{2}):(\d{2})(?:[,.](\d+))?')
        .allMatches(rres)
        .toList();
    int? parseTime(RegExpMatch match) {
      final h = int.tryParse(match.group(1)!);
      final m = int.tryParse(match.group(2)!);
      final s = int.tryParse(match.group(3)!);
      if (h == null || m == null || s == null) return null;
      var total = h * 3600 + m * 60 + s;
      final frac = match.group(4);
      if (frac != null && frac.isNotEmpty) {
        final value = int.tryParse(frac) ?? 0;
        final divisor = _pow10(frac.length);
        if (divisor > 0 && value / divisor >= 0.5) total += 1;
      }
      return total;
    }

    final gunSeconds = times.isEmpty ? null : parseTime(times[0]);
    final chipSeconds = times.length > 1 ? parseTime(times[1]) : gunSeconds;

    final rankUpper = rankRaw.toUpperCase();
    final isStatus =
        rankUpper.startsWith('DNF') ||
        rankUpper.startsWith('DSQ') ||
        rankUpper.startsWith('DNS');
    final place = isStatus ? null : int.tryParse(rankRaw);
    final status = isStatus ? rankUpper : null;

    final genderRaw = _stripTags(
      _firstMatch(block, r'<div class="rank_g">([\s\S]*?)</div>'),
    ).trim();
    final genderParsed = _parseCategoryRank(genderRaw);
    final categoryRaw = _stripTags(
      _firstMatch(block, r'<div class="rank_a">([\s\S]*?)</div>'),
    ).trim();
    final categoryParsed = _parseCategoryRank(categoryRaw);

    final paceText = _stripTags(
      _firstMatch(block, r'<div class="rpace">([\s\S]*?)</div>'),
    );
    final paceMatch = RegExp(r'(\d+):(\d{2})').firstMatch(paceText);
    final paceSeconds = paceMatch == null
        ? null
        : parseRaceResultPace('${paceMatch.group(1)}:${paceMatch.group(2)}');

    final isFinish = place != null;
    entries.add(
      RaceLiveEntry(
        bib: bib,
        bib1: bib,
        placeRaw: status ?? (place?.toString() ?? rankRaw),
        place: place,
        splitLabel: isFinish ? 'Finish' : null,
        chipSeconds: chipSeconds,
        gunSeconds: gunSeconds,
        paceSecondsPerKm: paceSeconds,
        genderRankRaw: genderParsed.rankText ?? status ?? '',
        genderPlace: genderParsed.place,
        categoryRaw: categoryParsed.rankText ?? '',
        categoryPlace: categoryParsed.place,
        categoryName: categoryParsed.name,
        checkpointKm: isFinish ? distance.km : null,
        isFinish: isFinish,
      ),
    );
  }
  return entries;
}

({String? name, int? place, String? rankText}) _parseCategoryRank(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text == '—' || text == '-') {
    return (name: null, place: null, rankText: null);
  }
  final parts = text.split(RegExp(r'\s*-\s*'));
  String? name;
  String rankText;
  if (parts.length >= 2) {
    name = parts.sublist(0, parts.length - 1).join('-').trim();
    rankText = parts.last.trim();
  } else {
    rankText = text;
  }
  final upper = rankText.toUpperCase();
  final place = int.tryParse(rankText);
  if (name != null && name.isEmpty) name = null;
  return (
    name: name,
    place: place,
    rankText: upper.startsWith('DNF') || upper.startsWith('DSQ')
        ? upper
        : rankText,
  );
}

String _parseEventName(String html, int eventId) {
  final match = RegExp(
    r'<div class="logonameback3">([\s\S]*?)</div>',
    caseSensitive: false,
  ).firstMatch(html);
  if (match != null) {
    final text = _stripTags(_unescapeHtml(match.group(1)!))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isNotEmpty) return text;
  }
  final title = RegExp(
    r'<title>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  final name = title == null ? '' : _stripTags(title.group(1)!).trim();
  return name.isEmpty ? 'O-time $eventId' : name;
}

String _firstMatch(String source, String pattern) {
  final match = RegExp(pattern, caseSensitive: false).firstMatch(source);
  return match?.group(1) ?? '';
}

String _stripTags(String value) => value.replaceAll(RegExp(r'<[^>]*>'), ' ');

String _unescapeHtml(String value) {
  return value
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final code = int.tryParse(m.group(1)!);
        return code == null ? m.group(0)! : String.fromCharCode(code);
      });
}

int _pow10(int exponent) {
  var value = 1;
  for (var i = 0; i < exponent; i++) {
    value *= 10;
  }
  return value;
}
