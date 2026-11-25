/// Откуда взят план: нужен для подписи ряда «План» под таблицей.
///
/// Объект неизменяемый и сериализуется в JSON рядом с таблицей, поэтому
/// подпись переживает перезапуск. Значения не участвуют в расчёте — расчёт
/// хранится в [MountainData.anchor] и самих плановых клетках.
library;

/// Вид источника плана.
enum PlanSourceKind {
  /// Ручная правка или план ещё не считался: показываем просто «План».
  none,

  /// Опорный забег: дистанция и время, возможно с поправкой Ригеля.
  reference,

  /// Плоский темп без опорной дистанции.
  flat,

  /// Итоговый (ходовой) темп — второй вариант диалога.
  adjusted,
}

class PlanSource {
  const PlanSource._(
    this.kind, {
    this.referenceKm,
    this.referenceSec,
    this.riegel = false,
    this.paceSec,
  });

  const PlanSource.none() : this._(PlanSourceKind.none);

  /// Опорный забег: [km] и [sec] — дистанция и время, [riegel] — учитывать
  /// падение темпа по Ригелю, [paceSec] — плоский темп на дистанции
  /// маршрута (для подписи без опорной дистанции).
  const PlanSource.reference({
    required double km,
    required double sec,
    bool riegel = true,
    double? paceSec,
  }) : this._(
         PlanSourceKind.reference,
         referenceKm: km,
         referenceSec: sec,
         riegel: riegel,
         paceSec: paceSec,
       );

  /// Плоский темп (сек/км) без отдельной опорной дистанции.
  const PlanSource.flat(double paceSecPerKm)
    : this._(PlanSourceKind.flat, paceSec: paceSecPerKm);

  /// Итоговый ходовой темп (сек/км), уже с поправкой на условия.
  const PlanSource.adjusted(double paceSecPerKm)
    : this._(PlanSourceKind.adjusted, paceSec: paceSecPerKm);

  final PlanSourceKind kind;
  final double? referenceKm;
  final double? referenceSec;
  final bool riegel;
  final double? paceSec;

  bool get isNone => kind == PlanSourceKind.none;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (referenceKm != null) 'referenceKm': referenceKm,
    if (referenceSec != null) 'referenceSec': referenceSec,
    if (kind == PlanSourceKind.reference) 'riegel': riegel,
    if (paceSec != null) 'paceSec': paceSec,
  };

  static PlanSource? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final kindName = raw['kind'];
    for (final kind in PlanSourceKind.values) {
      if (kind.name != kindName) continue;
      switch (kind) {
        case PlanSourceKind.none:
          return const PlanSource.none();
        case PlanSourceKind.reference:
          final km = _readDouble(raw['referenceKm']);
          final sec = _readDouble(raw['referenceSec']);
          if (km == null || km <= 0 || sec == null || sec <= 0) return null;
          return PlanSource.reference(
            km: km,
            sec: sec,
            riegel: raw['riegel'] is bool ? raw['riegel'] as bool : true,
            paceSec: _readDouble(raw['paceSec']),
          );
        case PlanSourceKind.flat:
          final pace = _readDouble(raw['paceSec']);
          return pace == null || pace <= 0 ? null : PlanSource.flat(pace);
        case PlanSourceKind.adjusted:
          final pace = _readDouble(raw['paceSec']);
          return pace == null || pace <= 0 ? null : PlanSource.adjusted(pace);
      }
    }
    return null;
  }

  static double? _readDouble(dynamic value) =>
      value is num && value.isFinite ? value.toDouble() : null;
}
