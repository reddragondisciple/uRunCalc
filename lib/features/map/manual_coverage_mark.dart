/// Ручная метка покрытия, поставленная пользователем на карте.
///
/// Метка хранится в таблице дистанции и перекрывает автоматические догадки:
/// брод, болото, песок, грязь, курумник, река, лёд или другой тип. Координаты —
/// WGS-84, [distanceM] — километраж от точки `Start`, если его удалось
/// посчитать по треку.
///
/// Часть типов ставится участком: у такой метки заполнены [endLat], [endLon] и
/// [endDistanceM], а покрытие между точками меняется на выбранный тип.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../pace/environment_data.dart';

/// Тип ручной метки.
enum ManualCoverageKind { ford, bog, sand, mud, kurumlik, river, ice, other }

/// Правила типа метки: как она ставится и какое покрытие задаёт.
extension ManualCoverageKindInfo on ManualCoverageKind {
  /// `true` — метка занимает участок и ставится двумя касаниями.
  bool get isSection => switch (this) {
    ManualCoverageKind.ford || ManualCoverageKind.other => false,
    ManualCoverageKind.bog ||
    ManualCoverageKind.sand ||
    ManualCoverageKind.mud ||
    ManualCoverageKind.kurumlik ||
    ManualCoverageKind.river ||
    ManualCoverageKind.ice => true,
  };

  /// Покрытие, на которое метка меняет участок. `null` — покрытие не меняется.
  SurfaceType? get surfaceType => switch (this) {
    ManualCoverageKind.ford => SurfaceType.mud,
    ManualCoverageKind.bog => SurfaceType.mud,
    ManualCoverageKind.sand => SurfaceType.sand,
    ManualCoverageKind.mud => SurfaceType.mud,
    ManualCoverageKind.kurumlik => SurfaceType.rock,
    ManualCoverageKind.river => SurfaceType.mud,
    ManualCoverageKind.ice => SurfaceType.ice,
    ManualCoverageKind.other => null,
  };

  /// Мокрость участка, заданная типом метки.
  Wetness get wetness => switch (this) {
    ManualCoverageKind.ford => Wetness.saturated,
    ManualCoverageKind.bog => Wetness.bog,
    ManualCoverageKind.sand => Wetness.dry,
    ManualCoverageKind.mud => Wetness.wet,
    ManualCoverageKind.kurumlik => Wetness.dry,
    ManualCoverageKind.river => Wetness.saturated,
    ManualCoverageKind.ice => Wetness.wet,
    ManualCoverageKind.other => Wetness.dry,
  };

  /// Название для меню, подсказок и профиля.
  String get label => switch (this) {
    ManualCoverageKind.ford => AppStrings.trackMapMarkFord,
    ManualCoverageKind.bog => AppStrings.trackMapMarkBog,
    ManualCoverageKind.sand => AppStrings.trackMapMarkSand,
    ManualCoverageKind.mud => AppStrings.trackMapMarkMud,
    ManualCoverageKind.kurumlik => AppStrings.trackMapMarkKurumlik,
    ManualCoverageKind.river => AppStrings.trackMapMarkRiver,
    ManualCoverageKind.ice => AppStrings.trackMapMarkIce,
    ManualCoverageKind.other => AppStrings.trackMapMarkOther,
  };

  /// Иконка метки на карте.
  IconData get icon => switch (this) {
    ManualCoverageKind.ford => Icons.waves,
    ManualCoverageKind.bog => Icons.grass,
    ManualCoverageKind.sand => Icons.landscape_outlined,
    ManualCoverageKind.mud => Icons.blur_on,
    ManualCoverageKind.kurumlik => Icons.terrain,
    ManualCoverageKind.river => Icons.water,
    ManualCoverageKind.ice => Icons.ac_unit,
    ManualCoverageKind.other => Icons.place_outlined,
  };

  /// Цвет метки: он же цвет участка в профиле и на карте.
  Color get color => switch (this) {
    ManualCoverageKind.ford => const Color(0xFF40C4FF),
    ManualCoverageKind.bog => const Color(0xFF8D6E63),
    ManualCoverageKind.sand => const Color(0xFFFFB74D),
    ManualCoverageKind.mud => const Color(0xFF6D4C41),
    ManualCoverageKind.kurumlik => const Color(0xFF9E9E9E),
    ManualCoverageKind.river => const Color(0xFF29B6F6),
    ManualCoverageKind.ice => const Color(0xFF80DEEA),
    ManualCoverageKind.other => Colors.grey,
  };
}

/// Одна ручная метка. JSON-формат стабилен: старые записи без новых полей
/// должны читаться без ошибок.
class ManualCoverageMark {
  const ManualCoverageMark({
    required this.lat,
    required this.lon,
    required this.kind,
    this.comment = '',
    this.distanceM,
    this.createdAtMs = 0,
    this.endLat,
    this.endLon,
    this.endDistanceM,
  });

  final double lat;
  final double lon;
  final ManualCoverageKind kind;
  final String comment;

  /// Километраж от `Start`, м. `null` — трек не загружен или точка вне его.
  final double? distanceM;

  /// Время создания, epoch milliseconds. `0` — старая запись без даты.
  final int createdAtMs;

  /// Конец участка. `null` — метка ставится точкой (брод, «другое»).
  final double? endLat;
  final double? endLon;
  final double? endDistanceM;

  bool get isValid =>
      lat.isFinite &&
      lon.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lon >= -180 &&
      lon <= 180;

  /// Участок задан полностью и оба конца лежат на треке.
  bool get isSection =>
      isValid &&
      endLat != null &&
      endLon != null &&
      endDistanceM != null &&
      endLat!.isFinite &&
      endLon!.isFinite &&
      endDistanceM!.isFinite;

  /// Начало участка по километражу. Для точки — [distanceM].
  double? get fromDistanceM => distanceM;

  /// Конец участка по километражу. Для точки — `null`.
  double? get toDistanceM => isSection ? endDistanceM : null;

  ManualCoverageMark copyWith({
    double? lat,
    double? lon,
    ManualCoverageKind? kind,
    String? comment,
    double? distanceM,
    int? createdAtMs,
    double? endLat,
    double? endLon,
    double? endDistanceM,
  }) {
    return ManualCoverageMark(
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      kind: kind ?? this.kind,
      comment: comment ?? this.comment,
      distanceM: distanceM ?? this.distanceM,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      endLat: endLat ?? this.endLat,
      endLon: endLon ?? this.endLon,
      endDistanceM: endDistanceM ?? this.endDistanceM,
    );
  }

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lon': lon,
    'kind': kind.name,
    if (comment.isNotEmpty) 'comment': comment,
    if (distanceM != null) 'distanceM': distanceM,
    if (endLat != null) 'endLat': endLat,
    if (endLon != null) 'endLon': endLon,
    if (endDistanceM != null) 'endDistanceM': endDistanceM,
    'createdAtMs': createdAtMs,
  };

  static ManualCoverageMark? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final lat = _readDouble(raw['lat']);
    final lon = _readDouble(raw['lon']);
    if (lat == null || lon == null) return null;

    final mark = ManualCoverageMark(
      lat: lat,
      lon: lon,
      kind: _kindFromName(raw['kind']),
      comment: raw['comment'] is String ? raw['comment'] as String : '',
      distanceM: _readNonNegative(raw['distanceM']),
      createdAtMs: raw['createdAtMs'] is int ? raw['createdAtMs'] as int : 0,
      endLat: _readDouble(raw['endLat']),
      endLon: _readDouble(raw['endLon']),
      endDistanceM: _readNonNegative(raw['endDistanceM']),
    );
    return mark.isValid ? mark : null;
  }

  static ManualCoverageKind _kindFromName(dynamic value) {
    if (value is String) {
      for (final kind in ManualCoverageKind.values) {
        if (kind.name == value) return kind;
      }
    }
    return ManualCoverageKind.other;
  }

  static double? _readDouble(dynamic value) {
    if (value is num && value.isFinite) return value.toDouble();
    return null;
  }

  static double? _readNonNegative(dynamic value) {
    final parsed = _readDouble(value);
    if (parsed == null || parsed < 0) return null;
    return parsed;
  }
}
