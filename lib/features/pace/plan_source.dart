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

  /// Прогноз по личной модели треков.
  personal,
}

class PlanSource {
  const PlanSource._(
    this.kind, {
    this.referenceKm,
    this.referenceSec,
    this.riegel = false,
    this.paceSec,
    this.trackCount,
    this.usesKmEffort = false,
    this.usesEndurance = false,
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

  /// Прогноз личной модели: [paceSec] — плоский темп, [tracks] — сколько
  /// треков учтено, [kmEffort] — модель km-effort, [endurance] — модель
  /// очков выносливости.
  const PlanSource.personal({
    required double paceSec,
    required int tracks,
    required bool kmEffort,
    bool endurance = false,
  }) : this._(
         PlanSourceKind.personal,
         paceSec: paceSec,
         trackCount: tracks,
         usesKmEffort: kmEffort,
         usesEndurance: endurance,
       );

  final PlanSourceKind kind;
  final double? referenceKm;
  final double? referenceSec;
  final bool riegel;
  final double? paceSec;

  /// Сколько треков попало в личную модель. Только для
  /// [PlanSourceKind.personal].
  final int? trackCount;

  /// Личная модель выбрана по km-effort, а не по дистанции.
  final bool usesKmEffort;

  /// Личная модель выбрана по очкам выносливости.
  final bool usesEndurance;

  bool get isNone => kind == PlanSourceKind.none;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (referenceKm != null) 'referenceKm': referenceKm,
    if (referenceSec != null) 'referenceSec': referenceSec,
    if (kind == PlanSourceKind.reference) 'riegel': riegel,
    if (paceSec != null) 'paceSec': paceSec,
    if (kind == PlanSourceKind.personal) 'trackCount': trackCount,
    if (kind == PlanSourceKind.personal) 'usesKmEffort': usesKmEffort,
    if (kind == PlanSourceKind.personal) 'usesEndurance': usesEndurance,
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
        case PlanSourceKind.personal:
          final pace = _readDouble(raw['paceSec']);
          if (pace == null || pace <= 0) return null;
          return PlanSource.personal(
            paceSec: pace,
            tracks: _readInt(raw['trackCount']) ?? 0,
            kmEffort: raw['usesKmEffort'] is bool
                ? raw['usesKmEffort'] as bool
                : false,
            endurance: raw['usesEndurance'] is bool
                ? raw['usesEndurance'] as bool
                : false,
          );
      }
    }
    return null;
  }

  static double? _readDouble(dynamic value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  static int? _readInt(dynamic value) =>
      value is num && value.isFinite ? value.round() : null;
}
