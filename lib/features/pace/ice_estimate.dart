/// Оценка толщины льда на водоёме.
///
/// Это не измерение: толщина считается по сумме отрицательных
/// градусо-дней (FDD) от устойчивого ледостава. Диапазон показывает
/// неопределённость модели, а не гарантию безопасности.
library;

class IceEstimate {
  const IceEstimate({
    required this.lat,
    required this.lon,
    required this.startDate,
    required this.freezeDate,
    required this.fdd,
    required this.thicknessCm,
    required this.thicknessMinCm,
    required this.thicknessMaxCm,
    required this.snowCm,
    required this.source,
    this.isForecast = false,
    this.archiveUntil,
    this.warning,
  });

  final double lat;
  final double lon;

  /// Дата гонки (локальная), для которой считался лёд.
  final DateTime startDate;

  /// Дата устойчивого ледостава. `null` — ледостав не найден.
  final DateTime? freezeDate;

  /// Сумма отрицательных градусо-дней от ледостава до гонки.
  final double fdd;

  /// Центральная оценка толщины, см.
  final double thicknessCm;
  final double thicknessMinCm;
  final double thicknessMaxCm;

  /// Снег на льду в день гонки, см. `null` — источник не отдал.
  final double? snowCm;

  final String source;

  /// Оценка использует прогноз на будущую дату, а не только архив.
  final bool isForecast;

  /// До какой даты использован архив, если есть прогнозная часть.
  final DateTime? archiveUntil;

  final String? warning;

  bool get hasIce => thicknessMaxCm > 0;

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lon': lon,
    'startDate': startDate.toIso8601String(),
    if (freezeDate != null) 'freezeDate': freezeDate!.toIso8601String(),
    'fdd': fdd,
    'thicknessCm': thicknessCm,
    'thicknessMinCm': thicknessMinCm,
    'thicknessMaxCm': thicknessMaxCm,
    if (snowCm != null) 'snowCm': snowCm,
    'source': source,
    'isForecast': isForecast,
    if (archiveUntil != null) 'archiveUntil': archiveUntil!.toIso8601String(),
    if (warning != null) 'warning': warning,
  };

  static IceEstimate? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final lat = _double(raw['lat']);
    final lon = _double(raw['lon']);
    final start = _date(raw['startDate']);
    if (lat == null || lon == null || start == null) return null;
    return IceEstimate(
      lat: lat,
      lon: lon,
      startDate: start,
      freezeDate: _date(raw['freezeDate']),
      fdd: _double(raw['fdd']) ?? 0,
      thicknessCm: _double(raw['thicknessCm']) ?? 0,
      thicknessMinCm: _double(raw['thicknessMinCm']) ?? 0,
      thicknessMaxCm: _double(raw['thicknessMaxCm']) ?? 0,
      snowCm: _double(raw['snowCm']),
      source: raw['source'] is String ? raw['source'] as String : '',
      isForecast: raw['isForecast'] == true,
      archiveUntil: _date(raw['archiveUntil']),
      warning: raw['warning'] is String ? raw['warning'] as String : null,
    );
  }

  static double? _double(dynamic value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  static DateTime? _date(dynamic value) =>
      value is String ? DateTime.tryParse(value) : null;
}
