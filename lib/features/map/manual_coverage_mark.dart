/// Ручная метка покрытия, поставленная пользователем на карте.
///
/// Метка хранится в таблице дистанции и перекрывает автоматические догадки:
/// брод, болото, песок или другой тип. Координаты — WGS-84, [distanceM] —
/// километраж от точки `Start`, если его удалось посчитать по треку.
library;

/// Тип ручной метки.
enum ManualCoverageKind { ford, bog, sand, other }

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
  });

  final double lat;
  final double lon;
  final ManualCoverageKind kind;
  final String comment;

  /// Километраж от `Start`, м. `null` — трек не загружен или точка вне его.
  final double? distanceM;

  /// Время создания, epoch milliseconds. `0` — старая запись без даты.
  final int createdAtMs;

  bool get isValid =>
      lat.isFinite &&
      lon.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lon >= -180 &&
      lon <= 180;

  ManualCoverageMark copyWith({
    double? lat,
    double? lon,
    ManualCoverageKind? kind,
    String? comment,
    double? distanceM,
    int? createdAtMs,
  }) {
    return ManualCoverageMark(
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      kind: kind ?? this.kind,
      comment: comment ?? this.comment,
      distanceM: distanceM ?? this.distanceM,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lon': lon,
    'kind': kind.name,
    if (comment.isNotEmpty) 'comment': comment,
    if (distanceM != null) 'distanceM': distanceM,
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
