/// HTTP-клиент и разбор публичного live-API RaceResult (`my.raceresult.com`).
///
/// Загружает `live/config` (ключ, дистанции, live-список) и `live/list`
/// (участники выбранной дистанции). Сеть и разбор отделены от интерфейса,
/// поэтому клиент проверяется тестами на сохранённых JSON-фикстурах.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'race_live_models.dart';
import 'race_live_time.dart';

/// Вид ошибки RaceResult для понятного сообщения в интерфейсе.
enum RaceLiveErrorKind { network, timeout, http, format, noLiveList }

class RaceLiveException implements Exception {
  const RaceLiveException(this.kind, {this.detail, this.statusCode});

  final RaceLiveErrorKind kind;
  final String? detail;
  final int? statusCode;

  @override
  String toString() =>
      'RaceLiveException(${kind.name}'
      '${statusCode == null ? '' : ', $statusCode'}'
      '${detail == null ? '' : ': $detail'})';
}

/// Разбирает ID события из ссылки `my.raceresult.com/432812/` или числа.
int? parseRaceResultEventId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(trimmed)) {
    final value = int.tryParse(trimmed);
    return value != null && value > 0 ? value : null;
  }
  final fromUrl = RegExp(
    r'raceresult\.com/(?:[^/\s]+/)*?(\d+)(?=/|\?|#|$)',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (fromUrl != null) {
    final value = int.tryParse(fromUrl.group(1)!);
    if (value != null && value > 0) return value;
  }
  return null;
}

class RaceResultClient {
  RaceResultClient({
    http.Client? client,
    String baseUrl = 'https://my.raceresult.com',
    this.timeout = const Duration(seconds: 20),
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

  /// Загружает и разбирает конфигурацию live-вкладки события.
  Future<RaceResultConfig> fetchConfig(int eventId) async {
    final uri = Uri.parse('$_baseUrl/$eventId/live/config')
        .replace(queryParameters: const {'lang': 'en'});
    final json = await _getJson(uri);
    return parseRaceResultConfig(eventId, json);
  }

  /// Загружает live-список и оставляет строки дистанции [contestId].
  Future<RaceResultListResult> fetchList({
    required RaceResultConfig config,
    required int contestId,
  }) async {
    final tab = config.tabName;
    final uri = Uri.parse('$_baseUrl/${config.eventId}/$tab/list').replace(
      queryParameters: {
        'key': config.key,
        'listname': config.listName,
        'page': tab,
        'contest': '0',
        'r': 'all',
        'l': '5',
        'openedGroups': '{}',
        'f': '',
        'mid': '0',
      },
    );
    final json = await _getJson(
      uri,
      headers: {
        'Referer': '$_baseUrl/${config.eventId}/$tab',
        'Accept': 'application/json, text/plain, */*',
      },
    );
    return parseRaceResultList(
      json,
      contestId: contestId,
      checkpoints: config.checkpointsForContest(contestId),
    );
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              'User-Agent': _userAgent,
              ...headers,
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

    dynamic decoded;
    try {
      final text = utf8.decode(response.bodyBytes);
      decoded = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      decoded = null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? detail;
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is String && error.trim().isNotEmpty) {
          detail = error.trim();
        }
      }
      throw RaceLiveException(
        RaceLiveErrorKind.http,
        statusCode: response.statusCode,
        detail: detail,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const RaceLiveException(RaceLiveErrorKind.format);
    }
    return decoded;
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

/// Разбирает JSON `live/config`.
RaceResultConfig parseRaceResultConfig(int eventId, Map<String, dynamic> json) {
  final key = json['key'];
  if (key is! String || key.trim().isEmpty) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'config: no key',
    );
  }
  final contestsRaw = json['contests'];
  final contests = <int, String>{};
  if (contestsRaw is Map) {
    for (final entry in contestsRaw.entries) {
      final id = int.tryParse(entry.key.toString());
      final name = entry.value?.toString().trim();
      if (id == null || name == null || name.isEmpty) continue;
      contests[id] = name;
    }
  }
  if (contests.isEmpty) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'config: no contests',
    );
  }

  final tab = json['Tab'];
  final tabNameRaw = tab is Map ? tab['URLName'] : null;
  final tabName = tabNameRaw is String && tabNameRaw.trim().isNotEmpty
      ? tabNameRaw.trim()
      : 'live';

  final lists = <Map>[];
  final tabConfig = json['TabConfig'];
  if (tabConfig is Map && tabConfig['Lists'] is List) {
    for (final raw in tabConfig['Lists'] as List) {
      if (raw is Map) lists.add(raw);
    }
  }

  Map? chosen;
  for (final list in lists) {
    if (!_isLiveList(list)) continue;
    final mode = (list['Mode'] ?? '').toString().trim();
    final format = (list['Format'] ?? '').toString();
    if (mode == 'hidden') continue;
    chosen ??= list;
    if (mode.isEmpty && format.contains('V')) {
      chosen = list;
      break;
    }
  }
  if (chosen == null) {
    // На случай события без флага Live, но с опубликованным видимым списком.
    for (final list in lists) {
      final mode = (list['Mode'] ?? '').toString().trim();
      if (mode == 'hidden') continue;
      final format = (list['Format'] ?? '').toString();
      if (format.contains('V')) {
        chosen = list;
        break;
      }
    }
  }
  final listNameRaw = chosen?['Name'];
  final listName = listNameRaw is String ? listNameRaw.trim() : '';
  if (listName.isEmpty) {
    throw const RaceLiveException(RaceLiveErrorKind.noLiveList);
  }

  final eventOverRaw = json['EventOver'];
  final eventOver = eventOverRaw == true || eventOverRaw == 1;
  return RaceResultConfig(
    eventId: eventId,
    key: key.trim(),
    contests: contests,
    listName: listName,
    tabName: tabName,
    eventOver: eventOver,
    eventName: (json['eventname'] ?? '').toString().trim(),
    checkpoints: _parseCheckpoints(json['splits']),
  );
}

/// Разбирает `splits` конфигурации в упорядоченные чекпойнты дистанций.
///
/// Старт исключается, финиш встаёт последним, остальные ПП сортируются по
/// километру из подписи (при отсутствии километра — по порядку в массиве).
Map<int, List<RaceLiveCheckpoint>> _parseCheckpoints(dynamic splitsRaw) {
  if (splitsRaw is! List) return const {};
  final groups = <int, List<({int index, String label, String name})>>{};
  var index = 0;
  for (final raw in splitsRaw) {
    if (raw is! Map) continue;
    final contestRaw = raw['Contest'];
    if (contestRaw is! num) continue;
    final label = (raw['Label'] ?? '').toString().trim();
    final name = (raw['Name'] ?? '').toString().trim();
    final order = index++;
    if (label.isEmpty && name.isEmpty) continue;
    groups.putIfAbsent(contestRaw.toInt(), () => []).add((
      index: order,
      label: label,
      name: name,
    ));
  }

  final result = <int, List<RaceLiveCheckpoint>>{};
  for (final entry in groups.entries) {
    final nonFinish = <({int index, String label, String name, double? km})>[];
    RaceLiveCheckpoint? finish;
    for (final split in entry.value) {
      final display = split.label.isNotEmpty ? split.label : split.name;
      final normLabel = normalizeRaceLiveLabel(display);
      final normName = normalizeRaceLiveLabel(split.name);
      final isStart =
          normLabel == 'start' ||
          normLabel == 'старт' ||
          normName == 'start' ||
          normName == 'старт';
      if (isStart) continue;
      final isFinish =
          normLabel.contains('finish') ||
          normLabel.contains('финиш') ||
          normName.contains('finish') ||
          normName.contains('финиш');
      final aliases = <String>{
        normLabel,
        normName,
      }.where((value) => value.isNotEmpty).toList(growable: false);
      if (isFinish) {
        finish ??= RaceLiveCheckpoint(
          label: display,
          aliases: aliases,
          number: null,
          distanceKm: null,
          isFinish: true,
        );
        continue;
      }
      nonFinish.add((
        index: split.index,
        label: display,
        name: split.name,
        km: parseRaceLiveCheckpointKm(display),
      ));
    }
    nonFinish.sort((a, b) {
      final aKm = a.km;
      final bKm = b.km;
      if (aKm != null && bKm != null) {
        final byKm = aKm.compareTo(bKm);
        if (byKm != 0) return byKm;
      } else if (aKm != null) {
        return -1;
      } else if (bKm != null) {
        return 1;
      }
      return a.index.compareTo(b.index);
    });
    final ordered = <RaceLiveCheckpoint>[];
    for (var i = 0; i < nonFinish.length; i++) {
      final split = nonFinish[i];
      final normLabel = normalizeRaceLiveLabel(split.label);
      final normName = normalizeRaceLiveLabel(split.name);
      ordered.add(
        RaceLiveCheckpoint(
          label: split.label,
          aliases: <String>{
            normLabel,
            normName,
          }.where((value) => value.isNotEmpty).toList(growable: false),
          number: i + 1,
          distanceKm: split.km,
          isFinish: false,
        ),
      );
    }
    if (finish != null) ordered.add(finish);
    result[entry.key] = ordered;
  }
  return result;
}

bool _isLiveList(Map list) {
  final live = list['Live'];
  return live == true || live == 1 || live == '1';
}

/// Разбирает JSON `live/list` и оставляет строки дистанции [contestId].
RaceResultListResult parseRaceResultList(
  Map<String, dynamic> json, {
  required int contestId,
  List<RaceLiveCheckpoint> checkpoints = const [],
}) {
  final fieldsRaw = json['DataFields'];
  if (fieldsRaw is! List) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'list: no DataFields',
    );
  }
  final fields = <String>[
    for (final field in fieldsRaw) field?.toString() ?? '',
  ];

  int? indexWhere(bool Function(String) test) {
    for (var index = 0; index < fields.length; index++) {
      if (test(fields[index])) return index;
    }
    return null;
  }

  final bibIndex = indexWhere((field) => field.trim() == 'BIB');
  final bib1Index = indexWhere((field) => field.trim() == 'Bib1');
  final overallIndex = indexWhere(
    (field) => field.contains('.Overall') || field.trim() == 'Overall',
  );
  final labelIndex = indexWhere((field) => field.contains('.LABEL'));
  final chipIndex = indexWhere((field) => field.contains('.CHIP'));
  final gunIndex = indexWhere((field) => field.contains('.GUN'));
  final paceIndex = indexWhere((field) => field.contains('.PACE'));
  final genderIndex = indexWhere(
    (field) => field.contains('.Gender') || field.contains('GenderRank'),
  );
  final categoryIndex = indexWhere(
    (field) =>
        field.contains('AgeGroupRank') ||
        field.contains('AGEGROUP') ||
        field.contains('AgeGroup'),
  );

  if (bibIndex == null && bib1Index == null) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'list: no BIB field',
    );
  }
  if (overallIndex == null) {
    throw const RaceLiveException(
      RaceLiveErrorKind.format,
      detail: 'list: no overall field',
    );
  }

  String textAt(List row, int? index) {
    if (index == null || index < 0 || index >= row.length) return '';
    final value = row[index];
    return value == null ? '' : value.toString().trim();
  }

  final checkpointByAlias = <String, RaceLiveCheckpoint>{};
  for (final checkpoint in checkpoints) {
    for (final alias in checkpoint.aliases) {
      checkpointByAlias[alias] = checkpoint;
    }
  }

  int? leadingRank(String raw) {
    final match = RegExp(r'^\s*(\d+)').firstMatch(raw);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  String? categoryNameFrom(String raw) {
    final match = RegExp(r'\(([^)]+)\)').firstMatch(raw);
    final name = match?.group(1)?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  RaceLiveEntry parseRow(List row) {
    final bib = textAt(row, bibIndex);
    final bib1 = textAt(row, bib1Index);
    final placeRaw = textAt(row, overallIndex);
    final place = leadingRank(placeRaw);
    final splitLabel = textAt(row, labelIndex);
    final chipText = textAt(row, chipIndex);
    final gunText = textAt(row, gunIndex);
    final paceText = textAt(row, paceIndex);
    final genderRaw = textAt(row, genderIndex);
    final categoryRaw = textAt(row, categoryIndex);
    final labelKey = splitLabel.isEmpty
        ? ''
        : normalizeRaceLiveLabel(splitLabel);
    final checkpoint = labelKey.isEmpty ? null : checkpointByAlias[labelKey];
    final isFinish =
        checkpoint?.isFinish ??
        (labelKey.contains('finish') || labelKey.contains('финиш'));
    final checkpointKm =
        checkpoint?.distanceKm ??
        (isFinish ? null : parseRaceLiveCheckpointKm(splitLabel));
    return RaceLiveEntry(
      bib: bib,
      bib1: bib1,
      placeRaw: placeRaw,
      place: place,
      splitLabel: splitLabel.isEmpty ? null : splitLabel,
      chipSeconds: parseRaceResultClock(chipText.isEmpty ? null : chipText),
      gunSeconds: parseRaceResultClock(gunText.isEmpty ? null : gunText),
      paceSecondsPerKm: parseRaceResultPace(paceText.isEmpty ? null : paceText),
      genderRankRaw: genderRaw,
      genderPlace: leadingRank(genderRaw),
      categoryRaw: categoryRaw,
      categoryPlace: leadingRank(categoryRaw),
      categoryName: categoryNameFrom(categoryRaw),
      checkpointNumber: checkpoint?.number,
      checkpointKm: checkpointKm,
      isFinish: isFinish,
    );
  }

  final entries = <RaceLiveEntry>[];
  final data = json['data'];
  if (data is Map) {
    final prefix = '#${contestId}_';
    for (final entry in data.entries) {
      final key = entry.key;
      if (key is! String || !key.startsWith(prefix)) continue;
      _walkContestRows(entry.value, (row) {
        final parsed = parseRow(row);
        if (parsed.bib.isEmpty && parsed.bib1.isEmpty) return;
        entries.add(parsed);
      });
    }
  }

  final intervalRaw = json['LiveUpdateInterval'];
  final interval = intervalRaw is num && intervalRaw > 0
      ? intervalRaw.toInt()
      : null;
  return RaceResultListResult(
    entries: entries,
    liveUpdateIntervalSeconds: interval,
  );
}

/// Рекурсивно обходит вложенные группы RaceResult (`пол → возраст`) и
/// отдаёт найденные строки участников.
void _walkContestRows(dynamic node, void Function(List row) onRow) {
  if (node is Map) {
    for (final value in node.values) {
      _walkContestRows(value, onRow);
    }
    return;
  }
  if (node is! List) return;
  if (_looksLikeRaceResultRow(node)) {
    onRow(node);
    return;
  }
  for (final value in node) {
    _walkContestRows(value, onRow);
  }
}

bool _looksLikeRaceResultRow(List node) {
  if (node.length < 5) return false;
  final first = node[0];
  final second = node[1];
  if (first is! String && first is! num) return false;
  if (second is! String && second is! num) return false;
  return true;
}
