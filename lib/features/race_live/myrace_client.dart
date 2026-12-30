/// Клиент MyRace (G-Live / Wiclax) — ручное чтение `.clax`-файла события.
///
/// Страница `live.myrace.info/events/<id>` публично ссылается на XML-файл
/// события (`var urlclax="..."`). Внутри — трассы, участники, результаты,
/// сплиты и статусы (не стартовал / сошёл / дисквалифицирован). Живой
/// Socket.IO не используется: обновление только по кнопке.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'race_live_models.dart';
import 'race_live_time.dart';
import 'race_result_client.dart';

/// Разбирает ID события из ссылки `myrace.info/events/1654` или
/// `live.myrace.info/events/1654`.
int? parseMyRaceEventId(String input) {
  final match = RegExp(
    r'myrace\.info/events/(\d+)',
    caseSensitive: false,
  ).firstMatch(input.trim());
  if (match == null) return null;
  final value = int.tryParse(match.group(1)!);
  return value != null && value > 0 ? value : null;
}

class MyRaceConfig implements RaceLiveEventConfig {
  const MyRaceConfig({
    required this.eventId,
    required this.eventName,
    required this.contests,
    required this.entriesByContest,
    required this.claxUrl,
    this.eventOver = false,
  });

  @override
  RaceLiveProvider get provider => RaceLiveProvider.myrace;
  @override
  final int eventId;
  @override
  final String eventName;
  @override
  final Map<int, String> contests;

  /// Нормализованные строки участников по ID трассы.
  final Map<int, List<RaceLiveEntry>> entriesByContest;
  final String claxUrl;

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

class MyRaceClient {
  MyRaceClient({
    http.Client? client,
    String baseUrl = 'https://live.myrace.info',
    this.timeout = const Duration(seconds: 25),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl;

  final http.Client _client;
  final bool _ownsClient;
  final String _baseUrl;
  final Duration timeout;

  static const String _userAgent =
      'uRunCalc/2.0 (com.reddragondisciple.uruncalc)';

  /// Загружает страницу G-Live, находит `.clax` и разбирает его.
  Future<MyRaceConfig> fetchConfig(int eventId) async {
    final pageUri = Uri.parse('$_baseUrl/events/$eventId');
    final page = await _getText(pageUri);
    final match = RegExp(r'''var\s+urlclax\s*=\s*["']([^"']+)["']''')
        .firstMatch(page);
    if (match == null) {
      throw const RaceLiveException(
        RaceLiveErrorKind.format,
        detail: 'MyRace: urlclax not found',
      );
    }
    final claxUri = Uri.parse('$_baseUrl/').resolve(match.group(1)!.trim());
    final clax = await _getText(claxUri);
    return parseMyRaceClax(eventId, clax, claxUrl: claxUri.toString());
  }

  /// Возвращает уже разобранные строки выбранной трассы.
  Future<RaceResultListResult> fetchList({
    required MyRaceConfig config,
    required int contestId,
  }) async {
    return RaceResultListResult(
      entries: config.entriesByContest[contestId] ?? const <RaceLiveEntry>[],
      liveUpdateIntervalSeconds: null,
    );
  }

  Future<String> _getText(Uri uri) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': _userAgent,
              'Accept': 'text/html,application/xml,text/xml,*/*',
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
    var text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return text;
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

/// Разбирает XML `.clax` в нормализованные строки по трассам.
MyRaceConfig parseMyRaceClax(int eventId, String xml, {String claxUrl = ''}) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(xml);
  } catch (error) {
    throw RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'MyRace clax: $error',
    );
  }
  final root = document.rootElement;
  final eventName = (root.getAttribute('nom') ?? '').trim();

  final courses = <({int id, String name, double km})>[];
  final parcours = root.findElements('Parcours').firstOrNull;
  var courseId = 0;
  if (parcours != null) {
    for (final pcs in parcours.findElements('Pcs')) {
      final name = (pcs.getAttribute('nom') ?? '').trim();
      if (name.isEmpty) continue;
      final meters = double.tryParse(
        (pcs.getAttribute('distance') ?? '').replaceAll(',', '.'),
      );
      final km = meters != null && meters > 0 ? meters / 1000 : 0.0;
      courses.add((id: ++courseId, name: name, km: km));
    }
  }
  if (courses.isEmpty) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'MyRace clax: no courses',
    );
  }
  final courseByName = {for (final course in courses) course.name: course};
  final contests = <int, String>{
    for (final course in courses)
      course.id: course.km > 0
          ? '${course.name} · ${formatRaceLiveKm(course.km)} км'
          : course.name,
  };

  final etape = _findActiveEtape(root);
  if (etape == null) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'MyRace clax: no stage',
    );
  }

  final pointages = <int, String>{};
  for (final pointagesNode in etape.findElements('Pointages')) {
    for (final p in pointagesNode.findElements('Pointage')) {
      final id = int.tryParse(p.getAttribute('id') ?? '');
      final name = (p.getAttribute('nom') ?? p.getAttribute('int') ?? '')
          .trim();
      if (id != null && name.isNotEmpty) pointages[id] = name;
    }
  }

  final resultsByBib = <String, XmlElement>{};
  for (final resNode in etape.findElements('Resultats')) {
    for (final r in resNode.findElements('R')) {
      final bib = (r.getAttribute('d') ?? '').trim();
      if (bib.isNotEmpty) resultsByBib[bib] = r;
    }
  }

  final participantsByCourse = <String, List<XmlElement>>{};
  for (final engages in etape.findElements('Engages')) {
    for (final e in engages.findElements('E')) {
      if (e.getAttribute('np') == '1') continue; // DNS пропускаем
      final course = (e.getAttribute('p') ?? '').trim();
      if (!courseByName.containsKey(course)) continue;
      participantsByCourse.putIfAbsent(course, () => []).add(e);
    }
  }

  final entriesByContest = <int, List<RaceLiveEntry>>{};
  var hasParticipants = false;
  var allTerminal = true;
  for (final course in courses) {
    final participants =
        participantsByCourse[course.name] ?? const <XmlElement>[];
    final finished = <_MyRaceResult>[];
    final unfinished = <_MyRaceResult>[];
    for (final e in participants) {
      final bib = (e.getAttribute('d') ?? '').trim();
      if (bib.isEmpty) continue;
      final raw = resultsByBib[bib];
      hasParticipants = true;
      if (!_isMyRaceTerminalResult(raw)) allTerminal = false;
      final item = _MyRaceResult(
        bib: bib,
        sex: (e.getAttribute('x') ?? '').trim(),
        category: (e.getAttribute('ca') ?? '').trim(),
        result: raw,
        finishedSeconds: raw == null
            ? null
            : parseWiclaxDuration(raw.getAttribute('t')),
        realSeconds: raw == null
            ? null
            : parseWiclaxDuration(raw.getAttribute('re')),
      );
      if (item.finishedSeconds != null) {
        finished.add(item);
      } else {
        unfinished.add(item);
      }
    }
    finished.sort((a, b) {
      final byTime = a.finishedSeconds!.compareTo(b.finishedSeconds!);
      return byTime != 0 ? byTime : a.bib.compareTo(b.bib);
    });
    final overallPlace = <String, int>{
      for (var i = 0; i < finished.length; i++) finished[i].bib: i + 1,
    };
    final genderPlace = <String, int>{};
    final categoryPlace = <String, int>{};
    for (final group in _groupBy(finished, (item) => item.sex)) {
      for (var i = 0; i < group.length; i++) {
        genderPlace[group[i].bib] = i + 1;
      }
    }
    for (final group in _groupBy(
      finished.where((item) => item.category.isNotEmpty),
      (item) => item.category,
    )) {
      for (var i = 0; i < group.length; i++) {
        categoryPlace[group[i].bib] = i + 1;
      }
    }
    final entries = <RaceLiveEntry>[];
    for (final item in finished) {
      final place = overallPlace[item.bib];
      final gender = genderPlace[item.bib];
      final category = categoryPlace[item.bib];
      final chip = item.realSeconds ?? item.finishedSeconds;
      entries.add(
        RaceLiveEntry(
          bib: item.bib,
          bib1: item.bib,
          placeRaw: '${place ?? ''}',
          place: place,
          splitLabel: 'Finish',
          chipSeconds: chip,
          gunSeconds: item.finishedSeconds,
          paceSecondsPerKm: chip != null && course.km > 0
              ? (chip / course.km).round()
              : null,
          genderRankRaw: gender == null ? '' : '$gender',
          genderPlace: gender,
          categoryRaw: item.category.isEmpty
              ? ''
              : '${item.category} - ${category ?? ''}',
          categoryPlace: category,
          categoryName: item.category.isEmpty ? null : item.category,
          checkpointKm: course.km > 0 ? course.km : null,
          isFinish: true,
        ),
      );
    }
    for (final item in unfinished) {
      final raw = item.result;
      final rawText = (raw?.getAttribute('t') ?? '').trim();
      final tr = (raw?.getAttribute('tr') ?? '').trim();
      final status = rawText.toLowerCase().contains('дисквал') || tr == '5'
          ? 'DSQ'
          : 'DNF';
      String? lastSplit;
      if (raw != null) {
        var lastPointageId = -1;
        for (final id in pointages.keys) {
          if (raw.getAttribute('p$id') != null && id > lastPointageId) {
            lastPointageId = id;
          }
        }
        if (lastPointageId >= 0) lastSplit = pointages[lastPointageId];
      }
      entries.add(
        RaceLiveEntry(
          bib: item.bib,
          bib1: item.bib,
          placeRaw: status,
          place: null,
          splitLabel: lastSplit,
          chipSeconds: null,
          gunSeconds: null,
          paceSecondsPerKm: null,
          genderRankRaw: status,
          genderPlace: null,
          categoryRaw: item.category.isEmpty
              ? ''
              : '$status (${item.category})',
          categoryPlace: null,
          categoryName: item.category.isEmpty ? null : item.category,
          isFinish: false,
        ),
      );
    }
    entriesByContest[course.id] = entries;
  }

  return MyRaceConfig(
    eventId: eventId,
    eventName: eventName,
    contests: contests,
    entriesByContest: entriesByContest,
    claxUrl: claxUrl,
    eventOver: hasParticipants && allTerminal,
  );
}

/// Считает результат терминальным: есть время или статус (DNF/DSQ и т.п.).
bool _isMyRaceTerminalResult(XmlElement? raw) {
  if (raw == null) return false;
  final time = (raw.getAttribute('t') ?? '').trim();
  final status = (raw.getAttribute('tr') ?? '').trim();
  return time.isNotEmpty || status.isNotEmpty;
}

XmlElement? _findActiveEtape(XmlElement root) {
  final etapes = root.findElements('Etapes').firstOrNull;
  if (etapes == null) return null;
  final list = etapes.findElements('Etape').toList();
  if (list.isEmpty) return null;
  final active = int.tryParse(root.getAttribute('etapeActive') ?? '');
  if (active != null && active >= 1 && active <= list.length) {
    return list[active - 1];
  }
  return list.first;
}

/// `00h24'58` или `02h39'39,5` → секунды.
int? parseWiclaxDuration(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r"^(\d+)h(\d+)'(\d+)(?:[.,](\d+))?$").firstMatch(text);
  if (match == null) return null;
  final hours = int.tryParse(match.group(1)!);
  final minutes = int.tryParse(match.group(2)!);
  final seconds = int.tryParse(match.group(3)!);
  if (hours == null || minutes == null || seconds == null) return null;
  if (minutes >= 60 || seconds >= 60) return null;
  var total = hours * 3600 + minutes * 60 + seconds;
  final fraction = match.group(4);
  if (fraction != null && fraction.isNotEmpty) {
    final decimal = int.tryParse(fraction) ?? 0;
    final divisor = _pow10(fraction.length);
    if (divisor > 0 && decimal / divisor >= 0.5) total += 1;
  }
  return total;
}

int _pow10(int exponent) {
  var value = 1;
  for (var i = 0; i < exponent; i++) {
    value *= 10;
  }
  return value;
}

class _MyRaceResult {
  const _MyRaceResult({
    required this.bib,
    required this.sex,
    required this.category,
    required this.result,
    required this.finishedSeconds,
    required this.realSeconds,
  });

  final String bib;
  final String sex;
  final String category;
  final XmlElement? result;
  final int? finishedSeconds;
  final int? realSeconds;
}

List<List<_MyRaceResult>> _groupBy<T>(
  Iterable<_MyRaceResult> items,
  T Function(_MyRaceResult) key,
) {
  final groups = <Object?, List<_MyRaceResult>>{};
  for (final item in items) {
    final k = key(item);
    groups.putIfAbsent(k, () => []).add(item);
  }
  return groups.values.toList(growable: false);
}
