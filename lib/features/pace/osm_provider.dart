/// OSM / Overpass: покрытие, болота, броды и урбанизация.
///
/// Сеть и разбор ответа изолированы здесь. Классификация точек — чистые
/// функции, поэтому её можно тестировать без Overpass.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'environment_data.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'raster_coverage.dart';

/// Точка геометрии OSM.
class OsmPoint {
  const OsmPoint(this.lat, this.lon);

  final double lat;
  final double lon;
}

/// Way или area из Overpass.
class OsmFeature {
  const OsmFeature({
    required this.id,
    required this.tags,
    required this.geometry,
  });

  final int id;
  final Map<String, String> tags;
  final List<OsmPoint> geometry;

  bool get isClosed =>
      geometry.length > 3 &&
      geometry.first.lat == geometry.last.lat &&
      geometry.first.lon == geometry.last.lon;
}

/// Точка `place=...`.
class OsmPlace {
  const OsmPlace({required this.tags, required this.lat, required this.lon});

  final Map<String, String> tags;
  final double lat;
  final double lon;
}

/// Всё, что нужно из OSM для одного трека.
class OsmData {
  const OsmData({
    this.features = const [],
    this.places = const [],
    this.warning,
    this.waterRelationIds = const [],
  });

  final List<OsmFeature> features;
  final List<OsmPlace> places;
  final String? warning;

  /// Водные мультиполигоны, которые OSM API отдал не целиком.
  ///
  /// Крупное озеро обычно описано отношением (`type=multipolygon`), а
  /// `/map` возвращает только те пути, что попали в рамку. Чтобы не
  /// потерять воду, такие отношения догружаются отдельно.
  final List<int> waterRelationIds;
}

/// Контракт OSM-провайдера.
abstract class OsmProvider {
  Future<OsmData> fetch({required List<TrackSamplePoint> points});
}

/// Overpass с несколькими зеркалами и повторами.
class OverpassOsmProvider implements OsmProvider {
  OverpassOsmProvider({
    http.Client? client,
    List<String>? endpoints,
    this.timeout = const Duration(seconds: 25),
    this.totalBudget = const Duration(seconds: 45),
  }) : _client = client ?? http.Client(),
       endpoints =
           endpoints ??
           const [
             // overpass.osm.ch не используем: это выгрузка только Швейцарии.
             // Для остальных стран она отвечает 200 с пустым elements.
             // 'https://overpass.osm.ch/api/interpreter',
             'https://overpass.private.coffee/api/interpreter',
             'https://overpass-api.de/api/interpreter',
             'https://overpass.kumi.systems/api/interpreter',
           ];

  final http.Client _client;
  final List<String> endpoints;

  /// Таймаут одного запроса к зеркалу.
  final Duration timeout;

  /// Общий лимит на все зеркала: при недоступной сети расчёт не должен
  /// висеть минутами. Лучше вернуть грунт и предупреждение.
  final Duration totalBudget;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    if (points.length < 2) return const OsmData();

    final boxes = _corridorBounds(points);
    final query = _buildQuery([for (final box in boxes) box.overpass]);
    return _request(query);
  }

  /// Один запрос с набором рамок вдоль трека.
  ///
  /// Раньше на весь трек брался один bbox с запасом 0,02°: для Г-образной
  /// трассы это десятки километров пустой площади. Несколько рамок вдоль
  /// коридора дают тот же результат для точек трека и заметно меньше данных.
  String _buildQuery(List<String> bboxes) {
    final buffer = StringBuffer('[out:json][timeout:25];\n(\n');
    for (final bbox in bboxes) {
      buffer
        ..writeln('  way["highway"]($bbox);')
        ..writeln(
          '  way["natural"~"water|wetland|bog|marsh|swamp|wood|scrub|grassland|'
          'heath|sand|bare_rock|scree|shingle"]($bbox);',
        )
        ..writeln('  way["surface"="peat"]($bbox);')
        ..writeln(
          '  way["landuse"~"peat_extraction|reservoir|residential|commercial|'
          'industrial|retail|meadow|forest|farmland|orchard|vineyard|grass"]'
          '($bbox);',
        )
        ..writeln('  way["waterway"~"river|stream|ditch"]($bbox);')
        // Крупные озёра и водохранилища часто нарисованы мультиполигоном,
        // а не отдельным путём. Без отношений вода не находится.
        ..writeln('  relation["natural"="water"]($bbox);')
        ..writeln('  relation["landuse"="reservoir"]($bbox);')
        ..writeln('  relation["water"]($bbox);')
        ..writeln('  node["place"~"city|town|village|hamlet"]($bbox);');
    }
    // `body geom` нужен, чтобы у членов отношения была геометрия.
    buffer.write(');\nout body geom;\n');
    return buffer.toString();
  }

  /// Пробует зеркала по очереди, пока одно не вернёт разборчивый ответ.
  ///
  /// HTTP 200 ещё не значит успех: перегруженное или сломанное зеркало может
  /// ответить HTML-ошибкой либо JSON с `remark` и пустым `elements`. Раньше
  /// такой ответ обрывал цепочку, и до рабочего зеркала дело не доходило.
  Future<OsmData> _request(String query) async {
    Object? lastError;
    OsmData? lastEmpty;
    final deadline = DateTime.now().add(totalBudget);
    for (final endpoint in endpoints) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) break;
      try {
        final response = await _client
            .post(
              Uri.parse(endpoint),
              headers: const {
                'User-Agent': 'uRunCalc/2.0 (non-commercial)',
                'Content-Type': 'application/x-www-form-urlencoded',
              },
              body: {'data': query},
            )
            .timeout(remaining < timeout ? remaining : timeout);
        if (response.statusCode != 200) {
          lastError = OsmException(
            'Overpass $endpoint вернул ${response.statusCode}',
          );
          continue;
        }

        final OsmData data;
        try {
          data = _parse(response.body);
        } on OsmException catch (error) {
          lastError = error;
          continue;
        } on FormatException catch (error) {
          lastError = OsmException(
            'Overpass $endpoint вернул не JSON: ${error.message}',
          );
          continue;
        }

        if (data.features.isEmpty && data.places.isEmpty) {
          // Пустой ответ может быть ошибкой зеркала (например, выгрузка
          // только одной страны). Пробуем следующее, но запоминаем
          // предупреждение на случай, если все зеркала пусты.
          lastEmpty = data;
          lastError = OsmException('Overpass $endpoint вернул пустой ответ');
          continue;
        }
        return data;
      } catch (error) {
        lastError = error;
      }
    }
    if (lastEmpty != null) return lastEmpty;
    throw OsmException('Overpass недоступен: $lastError');
  }

  OsmData _parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) throw const OsmException('Overpass вернул не JSON');
    final elements = decoded['elements'];
    if (elements is! List) {
      throw const OsmException('В ответе Overpass нет elements');
    }
    final remark = decoded['remark'];
    final remarkText = remark is String && remark.trim().isNotEmpty
        ? remark.trim()
        : null;
    if (remarkText != null && elements.isEmpty) {
      throw OsmException('Overpass: $remarkText');
    }

    final features = <OsmFeature>[];
    final places = <OsmPlace>[];
    for (final raw in elements) {
      if (raw is! Map) continue;
      final tags = _tags(raw['tags']);
      final type = raw['type'];
      if (type == 'node') {
        final lat = _double(raw['lat']);
        final lon = _double(raw['lon']);
        if (lat != null && lon != null && tags['place'] != null) {
          places.add(OsmPlace(tags: tags, lat: lat, lon: lon));
        }
        continue;
      }
      if (type == 'relation') {
        // Мультиполигон воды: внешняя граница собрана из нескольких путей.
        if (!_isWaterTags(tags)) continue;
        final members = raw['members'];
        if (members is! List) continue;
        final segments = <List<OsmPoint>>[];
        for (final member in members) {
          if (member is! Map) continue;
          if (member['type'] != 'way') continue;
          if (member['role'] == 'inner') continue;
          final memberGeometry = member['geometry'];
          if (memberGeometry is! List) continue;
          final segment = <OsmPoint>[];
          for (final point in memberGeometry) {
            if (point is! Map) continue;
            final lat = _double(point['lat']);
            final lon = _double(point['lon']);
            if (lat != null && lon != null) {
              segment.add(OsmPoint(lat, lon));
            }
          }
          if (segment.length >= 2) segments.add(segment);
        }
        final relationId = _double(raw['id'])?.round() ?? 0;
        final rings = _ringsFromSegments(segments);
        for (var i = 0; i < rings.length; i++) {
          features.add(
            OsmFeature(
              id: _relationFeatureId(relationId, i),
              tags: tags,
              geometry: rings[i],
            ),
          );
        }
        continue;
      }
      final geometryRaw = raw['geometry'];
      if (geometryRaw is! List) continue;
      final geometry = <OsmPoint>[];
      for (final point in geometryRaw) {
        if (point is! Map) continue;
        final lat = _double(point['lat']);
        final lon = _double(point['lon']);
        if (lat != null && lon != null) geometry.add(OsmPoint(lat, lon));
      }
      if (geometry.length < 2) continue;
      features.add(
        OsmFeature(
          id: _double(raw['id'])?.round() ?? 0,
          tags: tags,
          geometry: geometry,
        ),
      );
    }
    if (features.isEmpty && places.isEmpty) {
      return OsmData(
        warning: remarkText ?? 'OSM не вернул объектов в районе трека',
      );
    }
    return OsmData(features: features, places: places, warning: remarkText);
  }

  static Map<String, String> _tags(dynamic raw) {
    if (raw is! Map) return const {};
    final result = <String, String>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value != null) result[key] = '$value';
    }
    return result;
  }

  static double? _double(dynamic value) {
    if (value is num && value.isFinite) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}

/// OSM API (`/api/0.6/map`) — резерв, когда Overpass недоступен.
///
/// API отдаёт весь кусок карты в XML: узлы с координатами, пути со ссылками
/// на узлы. Это тяжелее Overpass и ограничено площадью ~0,25 кв. градуса,
/// зато сервер `api.openstreetmap.org` обычно доступнее зеркал Overpass.
class OsmApiProvider implements OsmProvider {
  OsmApiProvider({
    http.Client? client,
    this.endpoint = 'https://api.openstreetmap.org/api/0.6/map',
    this.timeout = const Duration(seconds: 25),
    this.totalBudget = const Duration(seconds: 45),
    this.maxAreaDeg2 = 0.25,
    this.maxRequests = 40,
    this.maxSplitDepth = 3,
    this.minSplitAreaDeg2 = 0.0002,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String endpoint;
  final Duration timeout;

  /// Общий лимит на запасной источник. Он включается только после отказа
  /// Overpass, поэтому не должен растягивать расчёт на минуты.
  final Duration totalBudget;

  /// Ограничение OSM API: 0,25 кв. градуса. Больше — сервер вернёт 400.
  final double maxAreaDeg2;

  /// Сколько рамок разрешено запросить за один вызов.
  final int maxRequests;

  /// Насколько глубоко дробить рамку, упёршуюся в лимит узлов.
  final int maxSplitDepth;

  /// Меньше этой площади дробить бессмысленно: городской квартал всё равно
  /// может не влезть в лимит узлов.
  final double minSplitAreaDeg2;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    if (points.length < 2) return const OsmData();

    // Коридор из нескольких рамок вместо одного большого bbox: OSM API
    // ограничен 0,25 кв. градуса, а трек может быть длинным и изогнутым.
    final boxes = _corridorBounds(points);
    final features = <int, OsmFeature>{};
    final fetchedRelations = <int>{};
    final places = <OsmPlace>[];
    final placeKeys = <String>{};
    final failures = <String>[];
    String? warning;
    String? emptyWarning;
    var any = false;

    // Очередь, а не один проход: слишком большую рамку или рамку, упёршуюся
    // в лимит узлов, дробим на четыре. Сначала обходим все исходные рамки,
    // чтобы при нехватке времени карта была хотя бы по остальному треку.
    final queue = <({_Bounds bounds, int depth})>[
      for (final box in boxes) (bounds: box, depth: 0),
    ];
    final deadline = DateTime.now().add(totalBudget);
    var requests = 0;

    while (queue.isNotEmpty && requests < maxRequests) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        warning ??= 'OSM API: лимит времени, карта загружена не полностью';
        break;
      }

      final item = queue.removeAt(0);
      final bounds = item.bounds;
      if (bounds.areaDeg2 > maxAreaDeg2) {
        if (_canSplit(bounds, item.depth)) {
          queue.addAll(_split(bounds, item.depth));
        } else {
          failures.add('область больше лимита');
        }
        continue;
      }

      requests++;
      final uri = Uri.parse(endpoint)
          .replace(queryParameters: {'bbox': bounds.osmApi});
      http.Response response;
      try {
        response = await _client
            .get(
              uri,
              headers: const {'User-Agent': 'uRunCalc/2.0 (non-commercial)'},
            )
            .timeout(remaining < timeout ? remaining : timeout);
      } catch (error) {
        failures.add(_errorReason(error));
        continue;
      }

      if (response.statusCode != 200) {
        if (_isNodeLimit(response.body) && _canSplit(bounds, item.depth)) {
          queue.addAll(_split(bounds, item.depth));
          continue;
        }
        failures.add('HTTP ${response.statusCode}');
        continue;
      }

      final OsmData data;
      try {
        data = _parse(response.body);
      } on OsmException catch (error) {
        failures.add(error.message);
        continue;
      }
      if (data.warning != null) {
        if (data.features.isNotEmpty || data.places.isNotEmpty) {
          warning ??= data.warning;
        } else {
          emptyWarning ??= data.warning;
        }
      }
      for (final feature in data.features) {
        features[feature.id] = feature;
        any = true;
      }
      for (final place in data.places) {
        final key = '${place.lat},${place.lon}';
        if (placeKeys.add(key)) {
          places.add(place);
          any = true;
        }
      }

      // `/map` отдаёт только те пути отношения, что попали в рамку. Крупное
      // озеро догружаем сразу, как только отношение встретилось: если
      // отложить это на конец, бюджет времени может закончиться на
      // длинном треке, и озеро останется без воды.
      for (final relationId in data.waterRelationIds) {
        if (!fetchedRelations.add(relationId)) continue;
        // Защита от трека, который пересёк десятки прудов: большие озёра
        // встречаются раньше, а лимит времени важнее редкого пруда.
        if (fetchedRelations.length > 12) continue;
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) break;
        try {
          final uri = Uri.parse(endpoint).replace(
            path: '/api/0.6/relation/$relationId/full',
            queryParameters: const {},
          );
          final response = await _client
              .get(
                uri,
                headers: const {'User-Agent': 'uRunCalc/2.0 (non-commercial)'},
              )
              .timeout(remaining < timeout ? remaining : timeout);
          if (response.statusCode != 200) continue;
          for (final feature in _waterRelationFeatures(response.body)) {
            features[feature.id] = feature;
            any = true;
          }
        } catch (_) {
          // Остальная карта уже загружена. Без воды останется только
          // предупреждение, но покрытие и броды не пострадают.
        }
      }
    }

    if (!any) {
      if (failures.isNotEmpty) {
        throw OsmException('OSM API не отдал карту: ${failures.first}');
      }
      return OsmData(
        warning:
            warning ?? emptyWarning ?? 'OSM не вернул объектов в районе трека',
      );
    }
    if (failures.isNotEmpty || warning != null) {
      warning ??= 'OSM API: часть карты не загружена (${failures.first})';
    }
    return OsmData(
      features: features.values.toList(),
      places: places,
      warning: warning,
    );
  }

  bool _canSplit(_Bounds bounds, int depth) {
    return depth < maxSplitDepth &&
        bounds.areaDeg2 > minSplitAreaDeg2 &&
        bounds.maxLat > bounds.minLat &&
        bounds.maxLon > bounds.minLon;
  }

  List<({_Bounds bounds, int depth})> _split(_Bounds bounds, int depth) {
    final midLat = (bounds.minLat + bounds.maxLat) / 2;
    final midLon = (bounds.minLon + bounds.maxLon) / 2;
    final next = depth + 1;
    return [
      (
        bounds: _Bounds(
          minLat: bounds.minLat,
          maxLat: midLat,
          minLon: bounds.minLon,
          maxLon: midLon,
        ),
        depth: next,
      ),
      (
        bounds: _Bounds(
          minLat: bounds.minLat,
          maxLat: midLat,
          minLon: midLon,
          maxLon: bounds.maxLon,
        ),
        depth: next,
      ),
      (
        bounds: _Bounds(
          minLat: midLat,
          maxLat: bounds.maxLat,
          minLon: bounds.minLon,
          maxLon: midLon,
        ),
        depth: next,
      ),
      (
        bounds: _Bounds(
          minLat: midLat,
          maxLat: bounds.maxLat,
          minLon: midLon,
          maxLon: bounds.maxLon,
        ),
        depth: next,
      ),
    ];
  }

  static bool _isNodeLimit(String body) {
    final lower = body.toLowerCase();
    return lower.contains('too many nodes') || lower.contains('limit is 50000');
  }

  static String _errorReason(Object error) {
    final text = '$error';
    if (text.startsWith('TimeoutException')) return 'таймаут';
    if (text.startsWith('SocketException')) return 'нет сети';
    if (text.startsWith('ClientException')) return 'сеть недоступна';
    if (text.startsWith('FormatException')) return 'неверный ответ';
    return text;
  }

  OsmData _parse(String body) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(body);
    } on XmlException catch (error) {
      throw OsmException('OSM API вернул не XML: ${error.message}');
    }
    final root = document.rootElement;
    if (root.name.local != 'osm') {
      throw const OsmException('OSM API вернул не карту OSM');
    }

    final nodes = <int, OsmPoint>{};
    final nodeTags = <int, Map<String, String>>{};
    final ways = <XmlElement>[];
    final waterRelationIds = <int>[];
    for (final element in root.childElements) {
      switch (element.name.local) {
        case 'node':
          final id = int.tryParse(element.getAttribute('id') ?? '');
          final lat = double.tryParse(element.getAttribute('lat') ?? '');
          final lon = double.tryParse(element.getAttribute('lon') ?? '');
          if (id != null && lat != null && lon != null) {
            nodes[id] = OsmPoint(lat, lon);
            nodeTags[id] = _elementTags(element);
          }
        case 'way':
          // OSM API отдаёт всю карту, включая дома и адреса. Для покрытия,
          // бродов и урбанизации нужны только дороги, природные и земельные
          // полигоны: без фильтра на городском треке приходят десятки тысяч
          // лишних объектов.
          if (_isRelevantWay(_elementTags(element))) ways.add(element);
        case 'relation':
          // Вода часто описана отношением. `/map` отдаёт только часть его
          // путей, поэтому отношение догружается целиком в fetch().
          if (_isWaterTags(_elementTags(element))) {
            final id = int.tryParse(element.getAttribute('id') ?? '');
            if (id != null) waterRelationIds.add(id);
          }
      }
    }

    final features = <OsmFeature>[];
    final places = <OsmPlace>[];
    for (final entry in nodes.entries) {
      final tags = nodeTags[entry.key]!;
      if (tags['place'] == null) continue;
      places.add(
        OsmPlace(tags: tags, lat: entry.value.lat, lon: entry.value.lon),
      );
    }

    for (final way in ways) {
      final geometry = <OsmPoint>[];
      for (final nd in way.childElements) {
        if (nd.name.local != 'nd') continue;
        final ref = int.tryParse(nd.getAttribute('ref') ?? '');
        final point = ref == null ? null : nodes[ref];
        if (point != null) geometry.add(point);
      }
      if (geometry.length < 2) continue;
      features.add(
        OsmFeature(
          id: int.tryParse(way.getAttribute('id') ?? '') ?? 0,
          tags: _elementTags(way),
          geometry: geometry,
        ),
      );
    }

    if (features.isEmpty && places.isEmpty && waterRelationIds.isEmpty) {
      return const OsmData(warning: 'OSM не вернул объектов в районе трека');
    }
    return OsmData(
      features: features,
      places: places,
      waterRelationIds: waterRelationIds,
    );
  }

  static Map<String, String> _elementTags(XmlElement element) {
    final tags = <String, String>{};
    for (final tag in element.childElements) {
      if (tag.name.local != 'tag') continue;
      final key = tag.getAttribute('k');
      final value = tag.getAttribute('v');
      if (key != null && value != null) tags[key] = value;
    }
    return tags;
  }

  static bool _isRelevantWay(Map<String, String> tags) {
    return tags['highway'] != null ||
        tags['natural'] != null ||
        tags['landuse'] != null ||
        tags['surface'] != null ||
        tags['waterway'] != null ||
        tags['wetland'] != null;
  }
}

/// OSM-провайдер с резервом: Overpass, затем OSM API.
class FallbackOsmProvider implements OsmProvider {
  FallbackOsmProvider({required this.primary, required this.fallback});

  final OsmProvider primary;
  final OsmProvider fallback;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    OsmData? primaryData;
    Object? primaryError;
    try {
      primaryData = await primary.fetch(points: points);
    } catch (error) {
      primaryError = error;
    }

    if (primaryData != null &&
        (primaryData.features.isNotEmpty || primaryData.places.isNotEmpty)) {
      return primaryData;
    }

    try {
      final data = await fallback.fetch(points: points);
      if (data.features.isNotEmpty || data.places.isNotEmpty) return data;
      // Оба источника пусты: показываем предупреждение основного.
      return primaryData ?? data;
    } catch (error) {
      if (primaryData != null) return primaryData;
      throw OsmException('OSM недоступен: $primaryError; $error');
    }
  }
}

/// Границы трека с запасом 0,02°.
class _Bounds {
  const _Bounds({
    required this.minLat,
    required this.maxLat,
    required this.minLon,
    required this.maxLon,
  });

  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;

  /// Overpass ждёт `south,west,north,east`.
  String get overpass =>
      '${minLat.toStringAsFixed(5)},${minLon.toStringAsFixed(5)},'
      '${maxLat.toStringAsFixed(5)},${maxLon.toStringAsFixed(5)}';

  /// OSM API ждёт `left,bottom,right,top`, то есть `lon,lat`.
  String get osmApi =>
      '${minLon.toStringAsFixed(5)},${minLat.toStringAsFixed(5)},'
      '${maxLon.toStringAsFixed(5)},${maxLat.toStringAsFixed(5)}';

  double get areaDeg2 => (maxLat - minLat) * (maxLon - minLon);
}

_Bounds _boundsOf(List<TrackSamplePoint> points) {
  var minLat = points.first.lat;
  var maxLat = points.first.lat;
  var minLon = points.first.lon;
  var maxLon = points.first.lon;
  for (final point in points) {
    minLat = math.min(minLat, point.lat);
    maxLat = math.max(maxLat, point.lat);
    minLon = math.min(minLon, point.lon);
    maxLon = math.max(maxLon, point.lon);
  }
  const margin = 0.02;
  return _Bounds(
    minLat: minLat - margin,
    maxLat: maxLat + margin,
    minLon: minLon - margin,
    maxLon: maxLon + margin,
  );
}

/// Рамки вдоль трека с тем же запасом 0,02°, что был у общего bbox.
///
/// Трек режется на участки не длиннее 1/12 длины (но не короче 4 км), затем
/// пересекающиеся рамки объединяются. Для прямой трассы объединение даёт
/// исходный bbox — тогда возвращается одна рамка, без лишних запросов.
/// Для Г-образной или петлявой трассы пустые углы общего bbox отбрасываются.
List<_Bounds> _corridorBounds(List<TrackSamplePoint> points) {
  if (points.isEmpty) {
    return const [_Bounds(minLat: 0, maxLat: 0, minLon: 0, maxLon: 0)];
  }
  final overall = _boundsOf(points);
  if (points.length < 2) return [overall];

  final total = points.last.distanceM - points.first.distanceM;
  if (!total.isFinite || total <= 0) return [overall];

  final segmentM = math.max(4000.0, total / 12);
  final raw = <_Bounds>[];
  var start = 0;
  for (var i = 1; i < points.length; i++) {
    final span = points[i].distanceM - points[start].distanceM;
    final jump =
        _meters(
          points[i - 1].lat,
          points[i - 1].lon,
          points[i].lat,
          points[i].lon,
        ) >
        500;
    final atEnd = i == points.length - 1;
    if (jump) {
      // Скачок координат — пауза, переезд или GPS-телепорт. Не тянем
      // рамку через весь город: запрашиваем части маршрута отдельно.
      raw.add(_boundsOf(points.sublist(start, i)));
      start = i;
      if (atEnd) raw.add(_boundsOf(points.sublist(i)));
      continue;
    }
    if (span >= segmentM || atEnd) {
      raw.add(_boundsOf(points.sublist(start, i + 1)));
      start = i;
    }
  }
  if (raw.isEmpty) return [overall];

  var merged = raw;
  var changed = true;
  while (changed) {
    changed = false;
    final next = <_Bounds>[];
    for (final box in merged) {
      var combined = false;
      for (var i = 0; i < next.length; i++) {
        if (_shouldMerge(next[i], box)) {
          next[i] = _union(next[i], box);
          combined = true;
          changed = true;
          break;
        }
      }
      if (!combined) next.add(box);
    }
    merged = next;
  }

  var sum = 0.0;
  for (final box in merged) {
    sum += box.areaDeg2;
  }
  // Экономия меньше 10% не стоит усложнения запроса.
  if (merged.length <= 1 || sum >= overall.areaDeg2 * 0.9) return [overall];
  return merged;
}

/// Объединяем только те рамки, чей союз не добавляет пустой площади.
///
/// У прямого трека соседние рамки перекрываются, и союз меньше суммы — это
/// выгодно. У поворота две полосы пересекаются, но их союз — большой пустой
/// прямоугольник; такую пару оставляем раздельной.
bool _shouldMerge(_Bounds a, _Bounds b) {
  if (!(a.minLat <= b.maxLat &&
      a.maxLat >= b.minLat &&
      a.minLon <= b.maxLon &&
      a.maxLon >= b.minLon)) {
    return false;
  }
  final union = _union(a, b);
  return union.areaDeg2 <= a.areaDeg2 + b.areaDeg2 + 1e-12;
}

_Bounds _union(_Bounds a, _Bounds b) => _Bounds(
  minLat: math.min(a.minLat, b.minLat),
  maxLat: math.max(a.maxLat, b.maxLat),
  minLon: math.min(a.minLon, b.minLon),
  maxLon: math.max(a.maxLon, b.maxLon),
);

/// Результат классификации OSM.
class OsmSurfaceResult {
  const OsmSurfaceResult({
    required this.runs,
    required this.settlements,
    required this.fords,
    required this.coverage,
    this.rasterCoverage = 0,
  });

  final List<SurfaceRun> runs;
  final List<SettlementRun> settlements;
  final List<Ford> fords;

  /// Доля точек, для которых нашёлся путь OSM.
  final double coverage;

  /// Доля точек, где тип покрытия уточнён растром.
  final double rasterCoverage;
}

/// Строит участки покрытия, населённые пункты и броды по точкам трека.
OsmSurfaceResult buildOsmSurfaceResult({
  required List<TrackSamplePoint> points,
  required OsmData data,
  required FactorProfile profile,
  List<RasterCandidate?> rasterSamples = const [],
}) {
  if (points.isEmpty) {
    return const OsmSurfaceResult(
      runs: [],
      settlements: [],
      fords: [],
      coverage: 0,
    );
  }

  final indexed = [
    for (final feature in data.features) _IndexedFeature(feature),
  ];
  final info = [
    for (var i = 0; i < points.length; i++)
      _classifyPoint(
        points[i],
        indexed,
        data.places,
        profile,
        i < rasterSamples.length ? rasterSamples[i] : null,
      ),
  ];
  final runs = <SurfaceRun>[];
  final settlements = <SettlementRun>[];
  final fords = <Ford>[];

  var groupStart = 0;
  for (var i = 1; i <= points.length; i++) {
    final atEnd = i == points.length;
    final same = !atEnd && info[i].groupKey == info[groupStart].groupKey;
    if (!atEnd && same) continue;

    final startM = points[groupStart].distanceM;
    final endM = atEnd
        ? points.last.distanceM
        : math.max(startM, points[i].distanceM);
    final first = info[groupStart];
    if (endM > startM) {
      runs.add(
        SurfaceRun(
          startM: startM,
          endM: endM,
          type: first.type,
          wetness: Wetness.dry,
          confidence: first.confidence,
          isBog: first.bogKind != null,
          bogKind: first.bogKind,
          bogFactor: first.bogFactor,
          bogConfidence: first.bogConfidence,
          surfaceSource: first.source,
          urbanity: first.urbanity,
          roadClass: first.roadClass,
          isFord: first.ford,
          isWater: first.isWater,
        ),
      );
      settlements.add(
        SettlementRun(
          startM: startM,
          endM: endM,
          context: first.context,
          urbanity: first.urbanity,
          confidence: first.settlementConfidence,
        ),
      );
      if (first.ford) {
        if (fords.isEmpty ||
            (first.distanceM - fords.last.distanceM).abs() > 100) {
          fords.add(
            Ford(
              distanceM: (startM + endM) / 2,
              confirmed: first.fordConfirmed,
            ),
          );
        }
      }
    }
    groupStart = i;
  }

  final coverage = info.where((i) => i.hasRoad).length / info.length;
  final rasterCoverage = info.where((i) => i.fromRaster).length / info.length;
  return OsmSurfaceResult(
    runs: runs,
    settlements: settlements,
    fords: fords,
    coverage: coverage,
    rasterCoverage: rasterCoverage,
  );
}

class _IndexedFeature {
  _IndexedFeature(this.feature) {
    if (feature.geometry.isEmpty) {
      empty = true;
      return;
    }
    var minLat = feature.geometry.first.lat;
    var maxLat = minLat;
    var minLon = feature.geometry.first.lon;
    var maxLon = minLon;
    for (final point in feature.geometry) {
      if (point.lat < minLat) minLat = point.lat;
      if (point.lat > maxLat) maxLat = point.lat;
      if (point.lon < minLon) minLon = point.lon;
      if (point.lon > maxLon) maxLon = point.lon;
    }
    this.minLat = minLat;
    this.maxLat = maxLat;
    this.minLon = minLon;
    this.maxLon = maxLon;
  }

  final OsmFeature feature;
  late final double minLat;
  late final double maxLat;
  late final double minLon;
  late final double maxLon;
  bool empty = false;

  /// Точка не дальше [marginM] от рамки. Быстрый отсев до точной геометрии:
  /// на длинном треке иначе перебираем тысячи чужих путей на каждую точку.
  bool near(double lat, double lon, double marginM) {
    if (empty) return false;
    final latMargin = marginM / 111320;
    final cosLat = math.max(0.05, math.cos(lat * math.pi / 180).abs());
    final lonMargin = marginM / (111320 * cosLat);
    return lat >= minLat - latMargin &&
        lat <= maxLat + latMargin &&
        lon >= minLon - lonMargin &&
        lon <= maxLon + lonMargin;
  }

  bool contains(double lat, double lon) {
    if (empty) return false;
    return lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;
  }
}

class _PointInfo {
  _PointInfo({
    required this.distanceM,
    required this.type,
    required this.source,
    required this.confidence,
    required this.urbanity,
    required this.context,
    required this.settlementConfidence,
    required this.roadClass,
    required this.hasRoad,
    required this.ford,
    required this.fordConfirmed,
    this.fromRaster = false,
    this.isWater = false,
    this.bogKind,
    this.bogConfidence = 1.0,
  }) : bogFactor = 1.0;

  final double distanceM;
  final SurfaceType type;
  final String source;
  final double confidence;
  final double urbanity;
  final SettlementContext context;
  final double settlementConfidence;
  final RoadClass roadClass;
  final bool hasRoad;
  final bool ford;
  final bool fordConfirmed;
  final bool fromRaster;
  final bool isWater;
  final String? bogKind;
  final double bogConfidence;
  double bogFactor;

  String get groupKey =>
      '${type.name}|$source|${isWater ? 1 : 0}|${bogKind ?? ''}|'
      '${bogConfidence.toStringAsFixed(2)}|$ford|'
      '${roadClass.name}|${context.name}';
}

_PointInfo _classifyPoint(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
  List<OsmPlace> places,
  FactorProfile profile,
  RasterCandidate? raster,
) {
  final road = _nearestRoad(point, features);
  final tags = road?.feature.tags ?? const <String, String>{};
  final areaTags = _areaTags(point, features);
  final choice = _surfaceChoice(tags, areaTags: areaTags, raster: raster);
  final roadClass = _roadClass(tags['highway']);
  final urbanity = _urbanity(point, features, places, profile);
  final context = _contextFor(urbanity);
  final osmBogKind = _bogKind(point, features, road, tags);

  // Растровый wetland — только fallback: явный surface/tracktype и OSM-болото
  // всегда важнее. Для жёсткой дороги растр болото не назначает.
  final rasterBog =
      osmBogKind == null &&
          choice.source != 'surface' &&
          choice.source != 'tracktype' &&
          choice.source != 'highway'
      ? choice.bogKind
      : null;
  final bogKind = osmBogKind ?? rasterBog;
  final bogConfidence = osmBogKind != null
      ? 1.0
      : (rasterBog != null ? choice.bogConfidence : 0.0);
  final ford = _ford(point, features, tags);

  final info = _PointInfo(
    distanceM: point.distanceM,
    type: choice.type,
    source: choice.source,
    confidence: choice.confidence,
    urbanity: urbanity,
    context: context,
    settlementConfidence: _settlementConfidence(point, features, places),
    roadClass: roadClass,
    hasRoad: road != null,
    ford: ford != null,
    fordConfirmed: ford?.confirmed ?? false,
    fromRaster: choice.fromRaster,
    isWater: choice.isWater,
    bogKind: bogKind,
    bogConfidence: bogConfidence,
  );
  if (bogKind != null) {
    info.bogFactor = profile.bog[bogKind] ?? 1.0;
  }
  return info;
}

class _SurfaceChoice {
  const _SurfaceChoice({
    required this.type,
    required this.source,
    required this.confidence,
    this.fromRaster = false,
    this.isWater = false,
    this.bogKind,
    this.bogConfidence = 0,
  });

  final SurfaceType type;
  final String source;
  final double confidence;
  final bool fromRaster;
  final bool isWater;
  final String? bogKind;
  final double bogConfidence;
}

class _RoadMatch {
  const _RoadMatch(this.feature, this.distanceM);

  final OsmFeature feature;
  final double distanceM;
}

_RoadMatch? _nearestRoad(
  TrackSamplePoint point,
  List<_IndexedFeature> features, {
  double maxM = 40,
}) {
  _RoadMatch? best;
  for (final indexed in features) {
    final feature = indexed.feature;
    if (feature.tags['highway'] == null) continue;
    if (!indexed.near(point.lat, point.lon, maxM)) continue;
    final distance = _distanceToPolyline(
      point.lat,
      point.lon,
      feature.geometry,
    );
    if (distance > maxM) continue;
    if (best == null || distance < best.distanceM) {
      best = _RoadMatch(feature, distance);
    }
  }
  return best;
}

class _FordInfo {
  const _FordInfo({required this.confirmed});

  final bool confirmed;
}

_FordInfo? _ford(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
  Map<String, String> tags,
) {
  if (tags['bridge'] != null || tags['tunnel'] != null) return null;
  if (tags['ford'] != null && tags['ford'] != 'no') {
    return const _FordInfo(confirmed: true);
  }
  if (tags['highway'] == 'ford') {
    return const _FordInfo(confirmed: true);
  }

  // Возможный брод: вода рядом, моста/тоннеля нет.
  for (final indexed in features) {
    final feature = indexed.feature;
    if (feature.tags['waterway'] == null) continue;
    if (!indexed.near(point.lat, point.lon, 15)) continue;
    final distance = _distanceToPolyline(
      point.lat,
      point.lon,
      feature.geometry,
    );
    if (distance <= 15) return const _FordInfo(confirmed: false);
  }
  return null;
}

String? _bogKind(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
  _RoadMatch? road,
  Map<String, String> roadTags,
) {
  String? kind;
  for (final indexed in features) {
    final tags = indexed.feature.tags;
    if (!_isBogFeature(tags)) continue;
    if (!indexed.contains(point.lat, point.lon)) continue;
    if (!_insidePolygon(point.lat, point.lon, indexed.feature.geometry)) {
      continue;
    }
    kind = _bogKindFromTags(tags);
    if (kind != null) break;
  }

  if (kind == null) {
    // Ближайший путь уже найден в _classifyPoint: второй проход не нужен.
    final peatTags = road?.feature.tags;
    if (peatTags?['surface'] == 'peat') kind = 'peat';
    if (peatTags?['landuse'] == 'peat_extraction') kind = 'peatExtraction';
  }

  if (kind == null) return null;
  if (roadTags['highway'] == 'boardwalk' || roadTags['surface'] == 'wood') {
    return 'boardwalk';
  }
  if (roadTags['highway'] == 'path' && roadTags['surface'] == null) {
    return 'pathInWetland';
  }
  return kind;
}

bool _isBogFeature(Map<String, String> tags) {
  final natural = tags['natural'];
  final landuse = tags['landuse'];
  final surface = tags['surface'];
  return natural == 'wetland' ||
      natural == 'bog' ||
      natural == 'marsh' ||
      natural == 'swamp' ||
      landuse == 'peat_extraction' ||
      surface == 'peat';
}

String? _bogKindFromTags(Map<String, String> tags) {
  final natural = tags['natural'];
  final wetland = tags['wetland'];
  if (natural == 'bog') return 'bog';
  if (natural == 'marsh') return 'marsh';
  if (natural == 'swamp') return 'swamp';
  if (tags['landuse'] == 'peat_extraction') return 'peatExtraction';
  if (tags['surface'] == 'peat') return 'peat';
  return switch (wetland) {
    'bog' => 'bog',
    'fen' => 'fen',
    'marsh' => 'marsh',
    'swamp' => 'swamp',
    'reedbed' => 'reedbed',
    'wet_meadow' => 'wetMeadow',
    _ => natural == 'wetland' ? 'fen' : null,
  };
}

double _urbanity(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
  List<OsmPlace> places,
  FactorProfile profile,
) {
  var urbanity = 0.0;
  for (final indexed in features) {
    final landuse = indexed.feature.tags['landuse'];
    if (landuse == null) continue;
    if (!const {
      'residential',
      'commercial',
      'industrial',
      'retail',
    }.contains(landuse)) {
      continue;
    }
    if (!indexed.contains(point.lat, point.lon)) continue;
    if (_insidePolygon(point.lat, point.lon, indexed.feature.geometry)) {
      urbanity = 1.0;
      break;
    }
  }

  for (final place in places) {
    final type = place.tags['place'];
    if (type == null) continue;
    final context = switch (type) {
      'city' => SettlementContext.urban,
      'town' => SettlementContext.town,
      'village' => SettlementContext.village,
      'hamlet' => SettlementContext.village,
      _ => SettlementContext.rural,
    };
    if (context == SettlementContext.rural) continue;
    final radius = switch (context) {
      SettlementContext.urban => 5000.0,
      SettlementContext.town => 3000.0,
      SettlementContext.village => 1000.0,
      SettlementContext.rural => 0.0,
    };
    final distance = _meters(point.lat, point.lon, place.lat, place.lon);
    if (distance > radius) continue;
    final base = profile.settlement.urbanity[context] ?? 0;
    final value = base * (1 - 0.25 * distance / radius);
    urbanity = math.max(urbanity, value);
  }
  return urbanity.clamp(0.0, 1.0).toDouble();
}

double _settlementConfidence(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
  List<OsmPlace> places,
) {
  for (final indexed in features) {
    if (indexed.feature.tags['landuse'] == null) continue;
    if (!indexed.contains(point.lat, point.lon)) continue;
    if (_insidePolygon(point.lat, point.lon, indexed.feature.geometry)) {
      return 1.0;
    }
  }
  for (final place in places) {
    if (place.tags['place'] != null) return 0.7;
  }
  return 0.2;
}

SettlementContext _contextFor(double urbanity) {
  if (urbanity >= 0.9) return SettlementContext.urban;
  if (urbanity >= 0.6) return SettlementContext.town;
  if (urbanity >= 0.3) return SettlementContext.village;
  return SettlementContext.rural;
}

RoadClass _roadClass(String? highway) {
  return switch (highway) {
    'motorway' ||
    'trunk' ||
    'primary' ||
    'secondary' ||
    'tertiary' => RoadClass.pavedMajor,
    'residential' || 'service' || 'unclassified' => RoadClass.pavedLocal,
    'footway' || 'cycleway' || 'pedestrian' || 'steps' => RoadClass.footway,
    _ => RoadClass.unpaved,
  };
}

/// Выбирает покрытие по приоритетам §6.6.
///
/// Явный `surface` и `tracktype` всегда важнее растра. Растр уточняет
/// «мягкий» путь (лесная подстилка вместо абстрактного грунта) и заполняет
/// полные пробелы OSM, но не превращает тропу в асфальт.
_SurfaceChoice _surfaceChoice(
  Map<String, String> tags, {
  Map<String, String> areaTags = const {},
  RasterCandidate? raster,
}) {
  final explicit = _explicitSurface(tags['surface']);
  if (explicit != null) {
    return _SurfaceChoice(type: explicit, source: 'surface', confidence: 1.0);
  }

  final tracktype = _tracktypeSurface(tags['tracktype']);
  if (tracktype != null) {
    return _SurfaceChoice(
      type: tracktype,
      source: 'tracktype',
      confidence: 0.8,
    );
  }

  final highway = tags['highway'];
  final area = _areaSurface(areaTags);
  final rasterType = raster?.type;

  // Вода: озеро/водохранилище в OSM или водный класс растра. Мост и брод
  // не считаем озером: на мосту поверхность задаёт дорога.
  final water =
      _isWaterTags(areaTags) || (raster?.isWater == true && highway == null);
  if (water && tags['bridge'] != 'yes' && tags['ford'] == null) {
    return const _SurfaceChoice(
      type: SurfaceType.unknown,
      source: 'water',
      confidence: 0.8,
      isWater: true,
    );
  }

  // Пробел OSM: дороги нет, поэтому растр может заполнить его любым
  // классом, включая застройку. Жёсткие дороги ниже это уже не разрешают.
  if (highway == null) {
    if (raster != null) {
      return _SurfaceChoice(
        type: raster.type,
        source: raster.source,
        confidence: raster.weight,
        fromRaster: true,
        bogKind: raster.bogKind,
        bogConfidence: raster.bogConfidence,
      );
    }
    if (area != null) {
      return _SurfaceChoice(type: area, source: 'landuse', confidence: 0.5);
    }
    return const _SurfaceChoice(
      type: SurfaceType.unknown,
      source: 'default',
      confidence: 0.3,
    );
  }

  final soft = _isSoftPath(highway);
  final rasterSoft = rasterType != null && _isSoftSurface(rasterType);

  if (!soft) {
    return _SurfaceChoice(
      type: _hardHighwaySurface(highway),
      source: 'highway',
      confidence: 0.6,
    );
  }

  if (rasterSoft) {
    return _SurfaceChoice(
      type: rasterType,
      source: raster!.source,
      confidence: raster.weight,
      fromRaster: true,
      bogKind: raster.bogKind,
      bogConfidence: raster.bogConfidence,
    );
  }
  if (area != null) {
    return _SurfaceChoice(type: area, source: 'landuse', confidence: 0.5);
  }
  return _SurfaceChoice(
    type: _softHighwaySurface(highway),
    source: 'highway',
    confidence: 0.6,
  );
}

SurfaceType? _explicitSurface(String? surface) => switch (surface) {
  'asphalt' => SurfaceType.asphalt,
  'concrete' || 'concrete:plates' || 'concrete:lanes' => SurfaceType.concrete,
  'paving_stones' || 'paving_stones:30' => SurfaceType.pavingStones,
  'compacted' || 'fine_gravel' => SurfaceType.compacted,
  'dirt' || 'earth' || 'unpaved' => SurfaceType.dirt,
  'ground' => SurfaceType.ground,
  'grass' => SurfaceType.grass,
  'sand' => SurfaceType.sand,
  'mud' => SurfaceType.mud,
  'wood' => SurfaceType.ground,
  _ => null,
};

SurfaceType? _tracktypeSurface(String? tracktype) => switch (tracktype) {
  'grade1' => SurfaceType.compacted,
  'grade2' || 'grade3' => SurfaceType.dirt,
  'grade4' || 'grade5' => SurfaceType.ground,
  _ => null,
};

SurfaceType _softHighwaySurface(String highway) => switch (highway) {
  'footway' ||
  'pedestrian' ||
  'cycleway' ||
  'steps' => SurfaceType.pavingStones,
  'boardwalk' => SurfaceType.ground,
  'path' || 'track' || 'bridleway' => SurfaceType.dirt,
  _ => SurfaceType.unknown,
};

SurfaceType _hardHighwaySurface(String highway) => switch (highway) {
  'service' || 'residential' => SurfaceType.compacted,
  'primary' ||
  'secondary' ||
  'tertiary' ||
  'trunk' ||
  'motorway' => SurfaceType.asphalt,
  _ => SurfaceType.unknown,
};

/// Растр уточняет мягкий путь только мягкими классами.
bool _isSoftSurface(SurfaceType type) => switch (type) {
  SurfaceType.dirt ||
  SurfaceType.ground ||
  SurfaceType.grass ||
  SurfaceType.sand => true,
  _ => false,
};

/// Покрытие по полигону `natural`/`landuse` — приоритет 4 из §6.6.
SurfaceType? _areaSurface(Map<String, String> tags) {
  final natural = tags['natural'];
  final landuse = tags['landuse'];
  if (natural == 'wood' ||
      natural == 'scrub' ||
      natural == 'heath' ||
      landuse == 'forest') {
    return SurfaceType.ground;
  }
  if (natural == 'grassland' ||
      natural == 'meadow' ||
      landuse == 'meadow' ||
      landuse == 'grass') {
    return SurfaceType.grass;
  }
  if (landuse == 'farmland' || landuse == 'orchard' || landuse == 'vineyard') {
    return SurfaceType.dirt;
  }
  if (natural == 'sand' || natural == 'beach') return SurfaceType.sand;
  if (natural == 'bare_rock' || natural == 'scree' || natural == 'shingle') {
    return SurfaceType.ground;
  }
  return null;
}

bool _isSoftPath(String? highway) =>
    highway == null ||
    const {
      'path',
      'track',
      'footway',
      'cycleway',
      'bridleway',
      'pedestrian',
      'steps',
    }.contains(highway);

/// Теги полигона, внутри которого лежит точка. Первый подходящий.
Map<String, String> _areaTags(
  TrackSamplePoint point,
  List<_IndexedFeature> features,
) {
  Map<String, String>? fallback;
  for (final indexed in features) {
    final tags = indexed.feature.tags;
    if (tags['natural'] == null && tags['landuse'] == null) continue;
    if (!indexed.contains(point.lat, point.lon)) continue;
    if (!_insidePolygon(point.lat, point.lon, indexed.feature.geometry)) {
      continue;
    }
    if (_isWaterTags(tags)) return tags;
    fallback ??= tags;
  }
  return fallback ?? const {};
}

bool _isWaterTags(Map<String, String> tags) =>
    tags['natural'] == 'water' ||
    tags['landuse'] == 'reservoir' ||
    tags['water'] != null;

/// Устойчивый ключ для кольца мультиполигона.
///
/// Отрицательные номера не пересекаются с id путей OSM: результат
/// склеивается в один словарь при обходе нескольких рамок.
int _relationFeatureId(int relationId, int ringIndex) =>
    -(relationId * 1000 + ringIndex + 1);

bool _sameOsmPoint(OsmPoint a, OsmPoint b) =>
    (a.lat - b.lat).abs() < 1e-9 && (a.lon - b.lon).abs() < 1e-9;

/// Склеивает куски внешней границы мультиполигона в замкнутые кольца.
///
/// Overpass и OSM API отдают границу озера несколькими путями, которые
/// делят общие узлы. Незамкнутые обрывки пропускаются: по ним нельзя
/// проверить, лежит ли точка внутри воды.
List<List<OsmPoint>> _ringsFromSegments(List<List<OsmPoint>> segments) {
  final remaining = [
    for (final segment in segments)
      if (segment.length >= 2) List<OsmPoint>.from(segment),
  ];
  final rings = <List<OsmPoint>>[];
  while (remaining.isNotEmpty) {
    var ring = remaining.removeAt(0);
    var changed = true;
    while (changed) {
      changed = false;
      for (var i = 0; i < remaining.length; i++) {
        final segment = remaining[i];
        if (_sameOsmPoint(ring.last, segment.first)) {
          ring = [...ring, ...segment.skip(1)];
        } else if (_sameOsmPoint(ring.last, segment.last)) {
          ring = [...ring, ...segment.reversed.skip(1)];
        } else if (_sameOsmPoint(ring.first, segment.last)) {
          ring = [...segment, ...ring.skip(1)];
        } else if (_sameOsmPoint(ring.first, segment.first)) {
          ring = [...segment.reversed, ...ring.skip(1)];
        } else {
          continue;
        }
        remaining.removeAt(i);
        changed = true;
        break;
      }
    }
    if (ring.length >= 4 && _sameOsmPoint(ring.first, ring.last)) {
      rings.add(ring);
    }
  }
  return rings;
}

Map<String, String> _xmlElementTags(XmlElement element) {
  final tags = <String, String>{};
  for (final tag in element.childElements) {
    if (tag.name.local != 'tag') continue;
    final key = tag.getAttribute('k');
    final value = tag.getAttribute('v');
    if (key != null && value != null) tags[key] = value;
  }
  return tags;
}

/// Водные кольца из полного ответа `/relation/{id}/full`.
List<OsmFeature> _waterRelationFeatures(String body) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(body);
  } on XmlException {
    return const [];
  }
  final root = document.rootElement;
  final nodes = <int, OsmPoint>{};
  for (final element in root.childElements) {
    if (element.name.local != 'node') continue;
    final id = int.tryParse(element.getAttribute('id') ?? '');
    final lat = double.tryParse(element.getAttribute('lat') ?? '');
    final lon = double.tryParse(element.getAttribute('lon') ?? '');
    if (id != null && lat != null && lon != null) {
      nodes[id] = OsmPoint(lat, lon);
    }
  }

  final ways = <int, List<OsmPoint>>{};
  for (final element in root.childElements) {
    if (element.name.local != 'way') continue;
    final id = int.tryParse(element.getAttribute('id') ?? '');
    if (id == null) continue;
    final geometry = <OsmPoint>[];
    for (final nd in element.childElements) {
      if (nd.name.local != 'nd') continue;
      final ref = int.tryParse(nd.getAttribute('ref') ?? '');
      final point = ref == null ? null : nodes[ref];
      if (point != null) geometry.add(point);
    }
    if (geometry.length >= 2) ways[id] = geometry;
  }

  final features = <OsmFeature>[];
  for (final element in root.childElements) {
    if (element.name.local != 'relation') continue;
    final tags = _xmlElementTags(element);
    if (!_isWaterTags(tags)) continue;
    final relationId = int.tryParse(element.getAttribute('id') ?? '');
    if (relationId == null) continue;
    final segments = <List<OsmPoint>>[];
    for (final member in element.childElements) {
      if (member.name.local != 'member') continue;
      if (member.getAttribute('type') != 'way') continue;
      if (member.getAttribute('role') == 'inner') continue;
      final ref = int.tryParse(member.getAttribute('ref') ?? '');
      final geometry = ref == null ? null : ways[ref];
      if (geometry != null) segments.add(geometry);
    }
    final rings = _ringsFromSegments(segments);
    for (var i = 0; i < rings.length; i++) {
      features.add(
        OsmFeature(
          id: _relationFeatureId(relationId, i),
          tags: tags,
          geometry: rings[i],
        ),
      );
    }
  }
  return features;
}

bool _insidePolygon(double lat, double lon, List<OsmPoint> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final yi = polygon[i].lat;
    final xi = polygon[i].lon;
    final yj = polygon[j].lat;
    final xj = polygon[j].lon;
    final intersects =
        ((yi > lat) != (yj > lat)) &&
        (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi);
    if (intersects) inside = !inside;
  }
  return inside;
}

double _distanceToPolyline(double lat, double lon, List<OsmPoint> geometry) {
  var best = double.infinity;
  for (var i = 1; i < geometry.length; i++) {
    final distance = _distanceToSegment(
      lat,
      lon,
      geometry[i - 1].lat,
      geometry[i - 1].lon,
      geometry[i].lat,
      geometry[i].lon,
    );
    if (distance < best) best = distance;
  }
  return best;
}

/// Расстояние от точки до отрезка в метрах (локальная равнопромежуточная
/// проекция; для 40 м этого достаточно).
double _distanceToSegment(
  double lat,
  double lon,
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  final latRef = (lat1 + lat2) / 2 * math.pi / 180;
  final x = (lon - lon1) * math.cos(latRef);
  final y = lat - lat1;
  final dx = (lon2 - lon1) * math.cos(latRef);
  final dy = lat2 - lat1;
  final lengthSq = dx * dx + dy * dy;
  if (lengthSq <= 0) return _meters(lat, lon, lat1, lon1);
  final t = ((x * dx + y * dy) / lengthSq).clamp(0.0, 1.0);
  final px = dx * t;
  final py = dy * t;
  final ddx = x - px;
  final ddy = y - py;
  return math.sqrt(ddx * ddx + ddy * ddy) * 111320;
}

double _meters(double lat1, double lon1, double lat2, double lon2) {
  const earth = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final meanLat = (lat1 + lat2) / 2 * math.pi / 180;
  final x = dLon * math.cos(meanLat);
  return math.sqrt(dLat * dLat + x * x) * earth;
}

/// Ошибка Overpass.
class OsmException implements Exception {
  const OsmException(this.message);

  final String message;

  @override
  String toString() => message;
}
