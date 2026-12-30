/// Калибровка коэффициентов покрытия по личным трекам.
///
/// Чистая логика без Flutter: треки, агрегаты по покрытиям и регрессия.
/// Экран только собирает треки и показывает результат.
///
/// Два режима:
/// 1. внутритрековый контраст — если в треках есть и асфальт, и другое
///    покрытие, свободный член на трек убирает день, погоду и бегуна;
/// 2. сравнение с городским эталоном — если контраста нет, ровный темп
///    раздела сравнивается с городским и помечается как грубая оценка.
library;

import 'dart:math' as math;

import '../gpx/gap_model.dart';
import '../gpx/parsed_track.dart';
import 'weather_summary.dart';
import 'environment_data.dart';
import 'environment_factors.dart';
import 'factor_profile.dart';

/// Минимальная длина класса в треке, чтобы он попал в регрессию, м.
const double calibrationMinClassM = 250;

/// Минимальная суммарная длина класса для показа коэффициента, м.
const double calibrationMinClassTotalM = 1000;

/// Минимальная ходовая длина трека, м.
const double calibrationMinTrackM = 1000;

/// Стопки/остановки: интервал без времени, разрыв больше 60 с без
/// правдоподобного перемещения или эквивалентная ровная скорость ниже
/// 0.7 м/с не считаем бегом. На подъёме порог проверяется через GAP:
/// медленный шаг в гору — движение, а не остановка. Спуск и равнина
/// остаются на 0.7 м/с сырой скорости. Для паузы > 60 с средняя скорость
/// между точками показывает, могло ли движение пройти за это время: если
/// нет, интервал считается отдыхом. Скачок быстрее 12 м/с — это
/// GPS-телепорт, а не бег.
const double calibrationMaxGapSec = 60;
const double calibrationMinSpeedMps = 0.7;
const double calibrationMaxSpeedMps = 12.0;
const double calibrationMinIntervalM = 0.5;

/// Технические пределы коэффициентов снежной кривой при калибровке.
///
/// Это только защита решателя от выброса/нефизичного результата; рабочий
/// диапазон коэффициентов остаётся за пользовательскими данными.
const double calibrationSnowCoeffMin = 0.02;
const double calibrationSnowCoeffMax = 20.0;

/// Параметры оценки усталости по темпу начала и конца трека.
const int calibrationFatigueBins = 10;
const double calibrationMinFatigueTrackM = 2000;
const double calibrationMinFatigueWindowM = 500;

/// Вид личного трека: асфальтовый эталон или трейл с разбором покрытия.
enum CalibrationTrackKind {
  asphalt(
    key: 'asphalt',
    label: 'Асфальт',
    hint: 'Эталон: ровный темп на асфальте',
  ),
  trail(
    key: 'trail',
    label: 'Трейл',
    hint: 'Покрытие определяется разбором GPX',
  );

  const CalibrationTrackKind({
    required this.key,
    required this.label,
    required this.hint,
  });

  final String key;
  final String label;
  final String hint;

  static CalibrationTrackKind? fromKey(String key) {
    for (final kind in values) {
      if (kind.key == key) return kind;
    }
    return null;
  }
}

/// Старые сценарии раздела калибровки: нужны только для миграции сводок,
/// сохранённых до появления «Личных треков».
const Set<String> legacyCalibrationScenarios = {
  'city',
  'paving',
  'dirt_dry',
  'ground',
  'grass',
  'mud',
  'sand',
  'snow',
  'mountains',
};

/// Множитель обуви, на который делится темп трека при загрузке (§4).
///
/// Благодаря этому множитель можно пересчитать и при смене обуви в
/// сохранённом треке — сырые точки для этого не нужны.
double calibrationShoeFactor({
  required ShoeKind? shoe,
  required SurfaceType surface,
  required FactorProfile profile,
}) {
  if (shoe == null) return 1.0;
  return shoeFactor(
    shoe: shoe,
    surface: surface,
    wetness: surface == SurfaceType.mud ? Wetness.saturated : Wetness.dry,
    profile: profile,
  );
}

/// Покрытия, которые профиль умеет калибровать по трекам.
///
/// Асфальт — эталон, снег и лёд калибруются отдельной снежной кривой,
/// `unknown` означает неразобранное покрытие.
bool isCalibratableSurface(SurfaceType type) => switch (type) {
  SurfaceType.asphalt ||
  SurfaceType.snowPacked ||
  SurfaceType.snowDeep ||
  SurfaceType.ice ||
  SurfaceType.lakeIce ||
  SurfaceType.unknown => false,
  _ => true,
};

/// Сумма ровного времени и длины по одному покрытию в треке.
class CalibrationAggregate {
  const CalibrationAggregate({
    required this.distanceM,
    required this.flatSec,
    this.environmentFactor,
  });

  final double distanceM;

  /// Время, приведённое к плоскому по Minetti (`Σ dt / gapFactor`).
  final double flatSec;

  /// Полный множитель окружения для условий трека: покрытие, мокрость,
  /// болото, снег/урбанизация и погода. Обувь сюда не входит — она
  /// нормализуется отдельно.
  ///
  /// `null` — старая сводка или трек без покрытия/погоды: в модели
  /// используется только номинальный коэффициент покрытия.
  final double? environmentFactor;

  double get flatPaceSecPerKm => distanceM > 0 ? flatSec / distanceM * 1000 : 0;

  CalibrationAggregate operator +(CalibrationAggregate other) {
    final total = distanceM + other.distanceM;
    return CalibrationAggregate(
      distanceM: total,
      flatSec: flatSec + other.flatSec,
      environmentFactor: _mergeEnvironmentFactor(
        environmentFactor,
        distanceM,
        other.environmentFactor,
        other.distanceM,
      ),
    );
  }

  static double? _mergeEnvironmentFactor(
    double? a,
    double distanceA,
    double? b,
    double distanceB,
  ) {
    // Пустая заготовка класса (distance = 0) не должна обнулять множитель.
    if (distanceA <= 0) return b;
    if (distanceB <= 0) return a;
    if (a == null || b == null) return null;
    final total = distanceA + distanceB;
    if (total <= 0) return null;
    return (a * distanceA + b * distanceB) / total;
  }

  Map<String, dynamic> toJson() => {
    'm': distanceM,
    's': flatSec,
    if (environmentFactor != null) 'env': environmentFactor,
  };

  static CalibrationAggregate? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final distance = _double(raw['m']);
    final sec = _double(raw['s']);
    if (distance == null || sec == null || distance <= 0 || sec <= 0) {
      return null;
    }
    final environment = _double(raw['env']);
    return CalibrationAggregate(
      distanceM: distance,
      flatSec: sec,
      environmentFactor: environment != null && environment > 0
          ? environment
          : null,
    );
  }
}

/// Снежное наблюдение трека в одной температурной корзине.
///
/// Хранится компактно: расстояния и приведённое время без не-снежных
/// факторов, а также средние эффективная глубина, свежий снег и корка.
class CalibrationSnowBin {
  const CalibrationSnowBin({
    required this.distanceM,
    required this.adjustedFlatSec,
    required this.tempC,
    required this.effectiveDepthM,
    this.freshAdd = 0,
    this.crustFactor = 1.0,
  });

  final double distanceM;

  /// Время, из которого убраны обувь, базовое покрытие и жара.
  final double adjustedFlatSec;

  final double tempC;
  final double effectiveDepthM;
  final double freshAdd;
  final double crustFactor;

  double get adjustedFlatPaceSecPerKm =>
      distanceM > 0 ? adjustedFlatSec / distanceM * 1000 : 0;

  Map<String, dynamic> toJson() => {
    'm': distanceM,
    's': adjustedFlatSec,
    't': tempC,
    'd': effectiveDepthM,
    if (freshAdd != 0) 'f': freshAdd,
    if (crustFactor != 1.0) 'c': crustFactor,
  };

  static CalibrationSnowBin? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final distance = _double(raw['m']);
    final sec = _double(raw['s']);
    final temp = _double(raw['t']);
    final depth = _double(raw['d']);
    if (distance == null ||
        sec == null ||
        temp == null ||
        depth == null ||
        distance <= 0 ||
        sec <= 0) {
      return null;
    }
    return CalibrationSnowBin(
      distanceM: distance,
      adjustedFlatSec: sec,
      tempC: temp,
      effectiveDepthM: depth,
      freshAdd: _nonNegative(raw['f']) ?? 0,
      crustFactor: _positive(raw['c']) ?? 1.0,
    );
  }
}

class _SnowInterval {
  const _SnowInterval({
    required this.distanceM,
    required this.adjustedFlatSec,
    required this.tempC,
    required this.effectiveDepthM,
    required this.freshAdd,
    required this.crustFactor,
    required this.progress,
  });

  final double distanceM;
  final double adjustedFlatSec;
  final double tempC;
  final double effectiveDepthM;
  final double freshAdd;
  final double crustFactor;
  final double progress;
}

class _SnowBinBuilder {
  double distanceM = 0;
  double adjustedFlatSec = 0;
  double tempWeighted = 0;
  double depthWeighted = 0;
  double freshWeighted = 0;
  double crustWeighted = 0;

  void add({
    required double distanceM,
    required double adjustedFlatSec,
    required double tempC,
    required double effectiveDepthM,
    required double freshAdd,
    required double crustFactor,
  }) {
    this.distanceM += distanceM;
    this.adjustedFlatSec += adjustedFlatSec;
    tempWeighted += tempC * distanceM;
    depthWeighted += effectiveDepthM * distanceM;
    freshWeighted += freshAdd * distanceM;
    crustWeighted += crustFactor * distanceM;
  }

  CalibrationSnowBin? build() {
    if (distanceM <= 0 || adjustedFlatSec <= 0) return null;
    return CalibrationSnowBin(
      distanceM: distanceM,
      adjustedFlatSec: adjustedFlatSec,
      tempC: tempWeighted / distanceM,
      effectiveDepthM: depthWeighted / distanceM,
      freshAdd: freshWeighted / distanceM,
      crustFactor: crustWeighted / distanceM,
    );
  }
}

/// Однородный отрезок трека для усталостной модели.
///
/// Накапливается по движению: покрытие/мокрость/снег и до 1 км дистанции.
class CalibrationSegment {
  const CalibrationSegment({
    required this.startM,
    required this.endM,
    required this.distanceM,
    required this.normalizedSec,
    required this.movingSec,
    required this.surface,
    required this.wetness,
    required this.effectiveSnowDepthM,
    required this.surfaceFactor,
    required this.snowFactor,
    required this.heatFactor,
    required this.gapFactor,
    this.restBeforeSec = 0,
  });

  final double startM;
  final double endM;
  final double distanceM;

  /// Время, приведённое к сухому асфальту (GAP, обувь, окружение).
  final double normalizedSec;

  /// Фактическое ходовое время отрезка, сек.
  final double movingSec;

  final SurfaceType surface;
  final Wetness wetness;
  final double effectiveSnowDepthM;
  final double surfaceFactor;
  final double snowFactor;
  final double heatFactor;
  final double gapFactor;

  /// Отдых/остановка перед этим отрезком, сек.
  final double restBeforeSec;

  double get normalizedPaceSecPerKm =>
      distanceM > 0 ? normalizedSec / distanceM * 1000 : 0;

  Map<String, dynamic> toJson() => {
    'startM': startM,
    'endM': endM,
    'm': distanceM,
    'normSec': normalizedSec,
    'moveSec': movingSec,
    'surface': surface.name,
    'wetness': wetness.name,
    if (effectiveSnowDepthM > 0) 'snowM': effectiveSnowDepthM,
    'surfaceFactor': surfaceFactor,
    if (snowFactor != 1.0) 'snowFactor': snowFactor,
    if (heatFactor != 1.0) 'heatFactor': heatFactor,
    if (gapFactor != 1.0) 'gapFactor': gapFactor,
    if (restBeforeSec > 0) 'restBeforeSec': restBeforeSec,
  };

  static CalibrationSegment? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final start = _double(raw['startM']);
    final end = _double(raw['endM']);
    final distance = _double(raw['m']);
    final normalized = _double(raw['normSec']);
    final moving = _double(raw['movingSec'] ?? raw['moveSec']);
    if (start == null ||
        end == null ||
        distance == null ||
        normalized == null ||
        moving == null ||
        distance <= 0 ||
        normalized <= 0 ||
        moving < 0) {
      return null;
    }
    return CalibrationSegment(
      startM: start,
      endM: end,
      distanceM: distance,
      normalizedSec: normalized,
      movingSec: moving,
      surface:
          _surfaceFromName(raw['surface']?.toString() ?? '') ??
          SurfaceType.unknown,
      wetness:
          _wetnessFromName(raw['wetness']?.toString() ?? '') ?? Wetness.dry,
      effectiveSnowDepthM: _nonNegative(raw['snowM']) ?? 0,
      surfaceFactor: _positive(raw['surfaceFactor']) ?? 1,
      snowFactor: _positive(raw['snowFactor']) ?? 1,
      heatFactor: _positive(raw['heatFactor']) ?? 1,
      gapFactor: _positive(raw['gapFactor']) ?? 1,
      restBeforeSec: _nonNegative(raw['restBeforeSec']) ?? 0,
    );
  }
}

class _SegmentBuilder {
  _SegmentBuilder({
    required this.startM,
    required this.key,
    required this.surface,
    required this.wetness,
    required this.restBeforeSec,
  });

  final double startM;
  final String key;
  final SurfaceType surface;
  final Wetness wetness;
  final double restBeforeSec;

  double endM = 0;
  double distanceM = 0;
  double normalizedSec = 0;
  double movingSec = 0;
  double snowDepthWeighted = 0;
  double surfaceFactorWeighted = 0;
  double snowFactorWeighted = 0;
  double heatFactorWeighted = 0;
  double gapFactorWeighted = 0;

  double get distanceKm => distanceM / 1000;

  void add({
    required double endM,
    required double distanceM,
    required double normalizedSec,
    required double movingSec,
    required double effectiveSnowDepthM,
    required double surfaceFactor,
    required double snowFactor,
    required double heatFactor,
    required double gapFactor,
  }) {
    this.endM = endM;
    this.distanceM += distanceM;
    this.normalizedSec += normalizedSec;
    this.movingSec += movingSec;
    snowDepthWeighted += effectiveSnowDepthM * distanceM;
    surfaceFactorWeighted += surfaceFactor * distanceM;
    snowFactorWeighted += snowFactor * distanceM;
    heatFactorWeighted += heatFactor * distanceM;
    gapFactorWeighted += gapFactor * distanceM;
  }

  CalibrationSegment? build() {
    if (distanceM <= 0 || normalizedSec <= 0) return null;
    return CalibrationSegment(
      startM: startM,
      endM: endM,
      distanceM: distanceM,
      normalizedSec: normalizedSec,
      movingSec: movingSec,
      surface: surface,
      wetness: wetness,
      effectiveSnowDepthM: snowDepthWeighted / distanceM,
      surfaceFactor: surfaceFactorWeighted / distanceM,
      snowFactor: snowFactorWeighted / distanceM,
      heatFactor: heatFactorWeighted / distanceM,
      gapFactor: gapFactorWeighted / distanceM,
      restBeforeSec: restBeforeSec,
    );
  }
}

Wetness? _wetnessFromName(String name) {
  for (final value in Wetness.values) {
    if (value.name == name) return value;
  }
  return null;
}

String _segmentConditionKey(
  SurfaceType type,
  Wetness wetness,
  double snowDepthM,
) {
  // Глубину группируем по 10 см, чтобы не плодить сегменты на каждый метр.
  final snowBucket = snowDepthM >= 0.02
      ? (snowDepthM * 10).round().clamp(0, 20)
      : 0;
  return '${type.name}|${wetness.name}|$snowBucket';
}

/// Итог одного загруженного трека. Сырые точки не храним: для расчёта
/// достаточно агрегатов по покрытиям, снежных корзин и сегментов.
class CalibrationTrack {
  const CalibrationTrack({
    required this.id,
    required this.name,
    this.kind = CalibrationTrackKind.trail,
    required this.totalKm,
    required this.movingKm,
    required this.ascentM,
    this.descentM,
    required this.flatPaceSecPerKm,
    required this.classifiedShare,
    this.timedPaceSecPerKm,
    this.movingSec,
    this.elapsedSec,
    this.modelAscentM,
    this.minEleM,
    this.maxEleM,
    this.startLat,
    this.startLon,
    this.finishLat,
    this.finishLon,
    this.modelEnabled = true,
    this.isDnf = false,
    this.referenceOnly = false,
    required this.classes,
    required this.createdAt,
    this.gapKm = 0,
    this.city,
    this.region,
    this.avgHeartRate,
    this.weather,
    this.shoe,
    this.snowBins = const [],
    this.segments = const [],
    this.fatiguePct,
    this.fatigueStartPaceSecPerKm,
    this.fatigueEndPaceSecPerKm,
  });

  final String id;
  final String name;
  final CalibrationTrackKind kind;
  final double totalKm;
  final double movingKm;
  final double ascentM;

  /// Суммарный спуск по треку, м. `null` — старая сводка без этого поля.
  final double? descentM;
  final double flatPaceSecPerKm;

  /// Фактический темп по интервалам с корректным временем, без GAP и без
  /// приведения к трейловым кроссовкам. Нужен для карточки: ровный темп
  /// может быть заметно быстрее, если трек записан в дорожных кроссовках.
  /// `null` — старая сводка, где это поле не сохранялось.
  final double? timedPaceSecPerKm;

  /// Ходовое время по интервалам, попавшим в расчёт темпа, сек.
  /// `null` — старая сводка без этого поля.
  final double? movingSec;

  /// Полное время трека от первой до последней точки, сек, включая все
  /// стоянки и паузы. `null` — старая сводка без этого поля.
  final double? elapsedSec;

  /// Набор высоты для модели, м: по высоте на сетке и со сглаживанием
  /// ([smoothedAscentM]). Его берут личная модель и похожесть треков.
  /// `null` — старая сводка или трек без высот; тогда используется [ascentM].
  final double? modelAscentM;

  /// Минимальная и максимальная высота трека, м. `null` — высот нет.
  final double? minEleM;
  final double? maxEleM;

  /// Координаты старта. Нужны для группировки «эта же трасса».
  final double? startLat;
  final double? startLon;

  /// Координаты финиша. По ним группируются трассы, в том числе вложенные
  /// дистанции с общим финишем.
  final double? finishLat;
  final double? finishLon;

  /// Учитывать трек в личной модели прогноза. Пользователь может снять
  /// галочку для болезни, травмы или аномального дня.
  final bool modelEnabled;

  /// Трек оборвался на ПП и не является финишем. Такие треки не входят
  /// в модель финишного времени.
  final bool isDnf;

  /// Ручной результат для личной модели, а не трек для калибровки
  /// коэффициентов. `flatPaceSecPerKm` задан напрямую, поэтому такой
  /// результат не участвует в отчёте коэффициентов, но входит в прогноз.
  final bool referenceOnly;

  /// Фактический темп для карточки. Новые сводки хранят его напрямую; у
  /// старых восстанавливаем из агрегатов по классам и текущей обуви, чтобы
  /// пояснение работало и без повторного импорта GPX.
  double? actualPaceSecPerKm(FactorProfile profile) {
    final stored = timedPaceSecPerKm;
    if (stored != null) return stored;
    if (classes.isEmpty) return null;
    var seconds = 0.0;
    var distance = 0.0;
    for (final entry in classes.entries) {
      final divisor = calibrationShoeFactor(
        shoe: shoe,
        surface: entry.key,
        profile: profile,
      );
      seconds += entry.value.flatSec * divisor;
      distance += entry.value.distanceM;
    }
    return distance > 0 ? seconds / distance * 1000 : null;
  }

  /// Фактический темп класса покрытия: обратное приведение к обуви трека.
  double? classActualPaceSecPerKm(SurfaceType type, FactorProfile profile) {
    final aggregate = classes[type];
    if (aggregate == null ||
        aggregate.distanceM <= 0 ||
        aggregate.flatPaceSecPerKm <= 0) {
      return null;
    }
    final divisor = calibrationShoeFactor(
      shoe: shoe,
      surface: type,
      profile: profile,
    );
    return aggregate.flatPaceSecPerKm * divisor;
  }

  /// Длина интервалов, выпавших из расчёта из-за разрыва во времени
  /// (пауза, переезд, склейка файлов), км.
  final double gapKm;

  /// Доля ходовой длины, для которой OSM/растр дали покрытие.
  final double classifiedShare;
  final Map<SurfaceType, CalibrationAggregate> classes;
  final DateTime createdAt;

  /// Город старта, если удалось определить.
  final String? city;

  /// Регион старта: показывается, когда города нет.
  final String? region;

  /// Средний пульс трека, уд/мин. `null` — в файле пульса нет.
  final double? avgHeartRate;

  /// Погода за время трека. `null` — данных нет.
  final WeatherSummary? weather;

  /// Обувь, в которой записан трек. Ровный темп уже приведён к эталону —
  /// трейловым кроссовкам; `null` означает «не указано» (тот же эталон).
  final ShoeKind? shoe;

  /// Снежные наблюдения по температурным корзинам для калибровки снежной
  /// кривой. Пусто у старых сводок и не-снежных треков.
  final List<CalibrationSnowBin> snowBins;

  /// Разбиение трека на однородные отрезки для усталостной модели.
  final List<CalibrationSegment> segments;

  /// Замедление к концу трека после поправки на GAP, обувь и окружение, %.
  ///
  /// Положительное значение — бегун стал медленнее (усталость), отрицательное
  /// — разогнался. Вычисляется по первым и последним 20% ходовой дистанции.
  /// `null` — трек слишком короткий или мало данных.
  final double? fatiguePct;
  final double? fatigueStartPaceSecPerKm;
  final double? fatigueEndPaceSecPerKm;

  bool get hasAutoSurface => classifiedShare > 0.05;

  bool get isAsphalt => kind == CalibrationTrackKind.asphalt;

  bool get isTrail => kind == CalibrationTrackKind.trail;

  /// Асфальтовый эталон разбирать не нужно; трейл считается разобранным,
  /// когда OSM/растр классифицировали хотя бы 5% ходовой дистанции.
  bool get isAnalyzed => isAsphalt || hasAutoSurface;

  /// Доли покрытий по разобранным классам трека. `unknown` не показываем.
  Map<SurfaceType, double> get surfaceShares {
    var total = 0.0;
    for (final entry in classes.entries) {
      if (entry.key == SurfaceType.unknown) continue;
      if (entry.value.distanceM.isFinite && entry.value.distanceM > 0) {
        total += entry.value.distanceM;
      }
    }
    if (total <= 0) return const {};
    return {
      for (final entry in classes.entries)
        if (entry.key != SurfaceType.unknown &&
            entry.value.distanceM.isFinite &&
            entry.value.distanceM > 0)
          entry.key: entry.value.distanceM / total,
    };
  }

  /// Для трека сохранён множитель окружения: ровный темп приведён к
  /// «сухому асфальту». У старых сводок этого поля нет.
  bool get hasWeatherNormalization =>
      classes.values.any((aggregate) => aggregate.environmentFactor != null);

  /// В файле есть заметные пропуски времени: часть пути не попала в темп.
  bool get hasTimeGaps => gapKm >= 0.5;

  /// Полная длина трека по координатам, включая разрывы, км.
  double get pathKm => totalKm + gapKm;

  /// Город, а если его нет — регион.
  String? get place => city ?? region;

  /// Копия трека с другой обувью. В сохранённых агрегатах темп уже поделён
  /// на старый множитель, поэтому меняем его на новый по каждому классу —
  /// исходный GPX для этого не нужен.
  CalibrationTrack withShoe(ShoeKind? next, FactorProfile profile) {
    if (next == shoe) return this;

    final nextClasses = <SurfaceType, CalibrationAggregate>{};
    var flatSec = 0.0;
    var distanceM = 0.0;
    for (final entry in classes.entries) {
      final before = calibrationShoeFactor(
        shoe: shoe,
        surface: entry.key,
        profile: profile,
      );
      final after = calibrationShoeFactor(
        shoe: next,
        surface: entry.key,
        profile: profile,
      );
      final aggregate = CalibrationAggregate(
        distanceM: entry.value.distanceM,
        flatSec: entry.value.flatSec * after / before,
        environmentFactor: entry.value.environmentFactor,
      );
      nextClasses[entry.key] = aggregate;
      flatSec += aggregate.flatSec;
      distanceM += aggregate.distanceM;
    }

    var pace = flatPaceSecPerKm;
    if (distanceM > 0) {
      pace = flatSec / distanceM * 1000;
    } else {
      final surface = isAsphalt ? SurfaceType.asphalt : SurfaceType.unknown;
      final before = calibrationShoeFactor(
        shoe: shoe,
        surface: surface,
        profile: profile,
      );
      final after = calibrationShoeFactor(
        shoe: next,
        surface: surface,
        profile: profile,
      );
      pace = flatPaceSecPerKm * after / before;
    }

    return CalibrationTrack(
      id: id,
      name: name,
      kind: kind,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      descentM: descentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: pace,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
      elapsedSec: elapsedSec,
      minEleM: minEleM,
      maxEleM: maxEleM,
      startLat: startLat,
      startLon: startLon,
      finishLat: finishLat,
      finishLon: finishLon,
      modelEnabled: modelEnabled,
      isDnf: isDnf,
      referenceOnly: referenceOnly,
      classes: nextClasses,
      createdAt: createdAt,
      gapKm: gapKm,
      city: city,
      region: region,
      avgHeartRate: avgHeartRate,
      weather: weather,
      shoe: next,
      snowBins: snowBins,
      segments: segments,
      fatiguePct: fatiguePct,
      fatigueStartPaceSecPerKm: fatigueStartPaceSecPerKm,
      fatigueEndPaceSecPerKm: fatigueEndPaceSecPerKm,
    );
  }

  /// Копия трека с другим флагом участия в личной модели.
  CalibrationTrack withModelEnabled(bool enabled) {
    if (enabled == modelEnabled) return this;
    return CalibrationTrack(
      id: id,
      name: name,
      kind: kind,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      descentM: descentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
      elapsedSec: elapsedSec,
      minEleM: minEleM,
      maxEleM: maxEleM,
      startLat: startLat,
      startLon: startLon,
      finishLat: finishLat,
      finishLon: finishLon,
      modelEnabled: enabled,
      isDnf: isDnf,
      referenceOnly: referenceOnly,
      classes: classes,
      createdAt: createdAt,
      gapKm: gapKm,
      city: city,
      region: region,
      avgHeartRate: avgHeartRate,
      weather: weather,
      shoe: shoe,
      snowBins: snowBins,
      segments: segments,
      fatiguePct: fatiguePct,
      fatigueStartPaceSecPerKm: fatigueStartPaceSecPerKm,
      fatigueEndPaceSecPerKm: fatigueEndPaceSecPerKm,
    );
  }

  /// Копия трека с флагом DNF. DNF не входит в модель финишного времени.
  CalibrationTrack withDnf(bool dnf) {
    if (dnf == isDnf) return this;
    return CalibrationTrack(
      id: id,
      name: name,
      kind: kind,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      descentM: descentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
      elapsedSec: elapsedSec,
      minEleM: minEleM,
      maxEleM: maxEleM,
      startLat: startLat,
      startLon: startLon,
      finishLat: finishLat,
      finishLon: finishLon,
      modelEnabled: modelEnabled,
      isDnf: dnf,
      referenceOnly: referenceOnly,
      classes: classes,
      createdAt: createdAt,
      gapKm: gapKm,
      city: city,
      region: region,
      avgHeartRate: avgHeartRate,
      weather: weather,
      shoe: shoe,
      snowBins: snowBins,
      segments: segments,
      fatiguePct: fatiguePct,
      fatigueStartPaceSecPerKm: fatigueStartPaceSecPerKm,
      fatigueEndPaceSecPerKm: fatigueEndPaceSecPerKm,
    );
  }

  /// Копия трека с множителями окружения по классам покрытия. Классы, для
  /// которых значения нет, остаются как были. Сырые времена не меняются.
  CalibrationTrack withClassEnvironment(Map<SurfaceType, double> factors) {
    if (factors.isEmpty) return this;
    final nextClasses = <SurfaceType, CalibrationAggregate>{};
    for (final entry in classes.entries) {
      final factor = factors[entry.key];
      nextClasses[entry.key] = factor == null
          ? entry.value
          : CalibrationAggregate(
              distanceM: entry.value.distanceM,
              flatSec: entry.value.flatSec,
              environmentFactor: factor,
            );
    }
    return CalibrationTrack(
      id: id,
      name: name,
      kind: kind,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      descentM: descentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
      elapsedSec: elapsedSec,
      minEleM: minEleM,
      maxEleM: maxEleM,
      startLat: startLat,
      startLon: startLon,
      finishLat: finishLat,
      finishLon: finishLon,
      modelEnabled: modelEnabled,
      isDnf: isDnf,
      referenceOnly: referenceOnly,
      classes: nextClasses,
      createdAt: createdAt,
      gapKm: gapKm,
      city: city,
      region: region,
      avgHeartRate: avgHeartRate,
      weather: weather,
      shoe: shoe,
      snowBins: snowBins,
      segments: segments,
      fatiguePct: fatiguePct,
      fatigueStartPaceSecPerKm: fatigueStartPaceSecPerKm,
      fatigueEndPaceSecPerKm: fatigueEndPaceSecPerKm,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'totalKm': totalKm,
    'movingKm': movingKm,
    'ascentM': ascentM,
    if (descentM != null) 'descentM': descentM,
    if (modelAscentM != null) 'modelAscent': modelAscentM,
    'flatPace': flatPaceSecPerKm,
    if (timedPaceSecPerKm != null) 'timedPace': timedPaceSecPerKm,
    if (movingSec != null) 'movingSec': movingSec,
    if (elapsedSec != null) 'elapsedSec': elapsedSec,
    if (minEleM != null) 'minEle': minEleM,
    if (maxEleM != null) 'maxEle': maxEleM,
    if (startLat != null) 'startLat': startLat,
    if (startLon != null) 'startLon': startLon,
    if (finishLat != null) 'finishLat': finishLat,
    if (finishLon != null) 'finishLon': finishLon,
    if (!modelEnabled) 'modelEnabled': false,
    if (isDnf) 'isDnf': true,
    if (referenceOnly) 'refOnly': true,
    if (gapKm > 0) 'gapKm': gapKm,
    'classified': classifiedShare,
    'classes': {
      for (final entry in classes.entries) entry.key.name: entry.value.toJson(),
    },
    'createdMs': createdAt.millisecondsSinceEpoch,
    if (city != null) 'city': city,
    if (region != null) 'region': region,
    if (avgHeartRate != null) 'hr': avgHeartRate,
    if (weather != null) 'weather': weather!.toJson(),
    if (shoe != null) 'shoe': shoe!.name,
    if (snowBins.isNotEmpty)
      'snowBins': [for (final bin in snowBins) bin.toJson()],
    if (segments.isNotEmpty)
      'segments': [for (final segment in segments) segment.toJson()],
    if (fatiguePct != null) 'fatigue': fatiguePct,
    if (fatigueStartPaceSecPerKm != null)
      'fatigueStart': fatigueStartPaceSecPerKm,
    if (fatigueEndPaceSecPerKm != null) 'fatigueEnd': fatigueEndPaceSecPerKm,
  };

  static CalibrationTrack? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || name is! String) return null;
    CalibrationTrackKind? parsedKind;
    var legacy = false;
    final rawKind = raw['kind'];
    if (rawKind is String) {
      parsedKind = CalibrationTrackKind.fromKey(rawKind);
    } else {
      final rawScenario = raw['scenario'];
      if (rawScenario is! String ||
          !legacyCalibrationScenarios.contains(rawScenario)) {
        return null;
      }
      legacy = true;
      parsedKind = rawScenario == 'city'
          ? CalibrationTrackKind.asphalt
          : CalibrationTrackKind.trail;
    }
    if (parsedKind == null) return null;
    final totalKm = _double(raw['totalKm']);
    final movingKm = _double(raw['movingKm']);
    final ascentM = _double(raw['ascentM']);
    final flatPace = _double(raw['flatPace']);
    if (totalKm == null ||
        movingKm == null ||
        ascentM == null ||
        flatPace == null ||
        movingKm <= 0) {
      return null;
    }
    final classes = <SurfaceType, CalibrationAggregate>{};
    final rawClasses = raw['classes'];
    if (rawClasses is Map) {
      for (final entry in rawClasses.entries) {
        final type = _surfaceFromName(entry.key.toString());
        final aggregate = CalibrationAggregate.tryFromJson(entry.value);
        if (type != null && aggregate != null) classes[type] = aggregate;
      }
    }
    final snowBins = <CalibrationSnowBin>[];
    final rawSnowBins = raw['snowBins'];
    if (rawSnowBins is List) {
      for (final item in rawSnowBins) {
        final bin = CalibrationSnowBin.tryFromJson(item);
        if (bin != null) snowBins.add(bin);
      }
      snowBins.sort((a, b) => a.tempC.compareTo(b.tempC));
    }
    final segments = <CalibrationSegment>[];
    final rawSegments = raw['segments'];
    if (rawSegments is List) {
      for (final item in rawSegments) {
        final segment = CalibrationSegment.tryFromJson(item);
        if (segment != null) segments.add(segment);
      }
    }
    final createdMs = _double(raw['createdMs']);
    var classifiedShare = _double(raw['classified']) ?? 0;
    // Старые трейлы без OSM сохраняли запасной класс раздела: после
    // миграции считаем их разобранными, чтобы они не выглядели битыми.
    if (legacy &&
        parsedKind == CalibrationTrackKind.trail &&
        classifiedShare == 0 &&
        classes.isNotEmpty) {
      classifiedShare = 1;
    }
    return CalibrationTrack(
      id: id,
      name: name,
      kind: parsedKind,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      descentM: _nonNegative(raw['descentM']),
      modelAscentM: _nonNegative(raw['modelAscent']),
      flatPaceSecPerKm: flatPace,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: _positive(raw['timedPace']),
      movingSec: _positive(raw['movingSec']),
      elapsedSec: _positive(raw['elapsedSec']),
      minEleM: _double(raw['minEle']),
      maxEleM: _double(raw['maxEle']),
      startLat: _double(raw['startLat']),
      startLon: _double(raw['startLon']),
      finishLat: _double(raw['finishLat']),
      finishLon: _double(raw['finishLon']),
      modelEnabled: raw['modelEnabled'] is bool
          ? raw['modelEnabled'] as bool
          : true,
      isDnf: raw['isDnf'] is bool ? raw['isDnf'] as bool : false,
      referenceOnly: raw['refOnly'] == true,
      classes: classes,
      createdAt: createdMs == null
          ? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(createdMs.round()),
      gapKm: _double(raw['gapKm']) ?? 0,
      city: _string(raw['city']),
      region: _string(raw['region']),
      avgHeartRate: _double(raw['hr']),
      weather: WeatherSummary.tryFromJson(raw['weather']),
      shoe: _shoe(raw['shoe']),
      snowBins: snowBins,
      segments: segments,
      fatiguePct: _double(raw['fatigue']),
      fatigueStartPaceSecPerKm: _positive(raw['fatigueStart']),
      fatigueEndPaceSecPerKm: _positive(raw['fatigueEnd']),
    );
  }

  static ShoeKind? _shoe(dynamic value) {
    if (value is! String) return null;
    for (final kind in ShoeKind.values) {
      if (kind.name == value) return kind;
    }
    return null;
  }

  static String? _string(dynamic value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }
}

/// Результат сборки трека: либо агрегаты, либо понятная ошибка.
class CalibrationBuildResult {
  const CalibrationBuildResult.track(this.track) : error = null;
  const CalibrationBuildResult.failure(this.error) : track = null;

  final CalibrationTrack? track;
  final String? error;
}

/// Считает ровный темп и агрегаты по покрытиям.
///
/// [surfaceRuns] — участки OSM/растра в метрах от старта. Без покрытия
/// участок попадает в [SurfaceType.unknown] (трейл ждёт повторного разбора),
/// а для асфальтового эталона берётся [SurfaceType.asphalt].
CalibrationBuildResult buildCalibrationTrack({
  required String id,
  required String name,
  required CalibrationTrackKind kind,
  required ParsedTrack parsed,
  List<SurfaceRun> surfaceRuns = const [],
  List<SurfaceRun>? snowRuns,
  DateTime? createdAt,
  String? city,
  String? region,
  WeatherSummary? weather,
  ShoeKind? shoe,
  FactorProfile? profile,
  bool modelEnabled = true,
  bool isDnf = false,
}) {
  final factors = profile ?? FactorProfile.defaults();
  final track = parsed.track;
  if (track.length < 2) {
    return const CalibrationBuildResult.failure('В треке меньше двух точек.');
  }
  if (!track.hasTime) {
    return const CalibrationBuildResult.failure(
      'В треке нет времени — по нему нельзя считать темп.',
    );
  }
  if (parsed.metrics.totalDistance2d < calibrationMinTrackM) {
    return const CalibrationBuildResult.failure('Трек короче 1 км.');
  }

  final segments = track.segmentStarts.toSet();
  final classes = <SurfaceType, CalibrationAggregate>{};
  final snowRunsForBins = snowRuns ?? surfaceRuns;
  final snowIntervals = <_SnowInterval>[];
  final enduranceSegments = <CalibrationSegment>[];
  _SegmentBuilder? segmentBuilder;
  var pendingRestSec = 0.0;
  void flushSegment() {
    final built = segmentBuilder?.build();
    if (built != null) enduranceSegments.add(built);
    segmentBuilder = null;
  }

  final fatigueDist = List<double>.filled(calibrationFatigueBins, 0);
  final fatigueSec = List<double>.filled(calibrationFatigueBins, 0);
  final totalPathM = parsed.metrics.totalDistance2d;
  var movingM = 0.0;
  var timedM = 0.0;
  var timedSec = 0.0;
  var movingSec = 0.0;
  var fullElapsedSec = 0.0;
  var gapM = 0.0;
  var flatSec = 0.0;
  var classifiedM = 0.0;

  for (var i = 1; i < track.length; i++) {
    final dt = track.timesSec[i] - track.timesSec[i - 1];
    // Полное время трека: все интервалы с корректным временем, включая
    // стоянки, медленные участки и паузы между сегментами.
    if (dt.isFinite && dt > 0) fullElapsedSec += dt;
    if (segments.contains(i)) {
      // Граница trkseg — пауза/переезд: путь между сегментами не бежим,
      // но время паузы учитываем как отдых перед следующим сегментом.
      if (dt.isFinite && dt > 0) pendingRestSec += dt;
      continue;
    }
    final d = parsed.metrics.cumDist2d[i] - parsed.metrics.cumDist2d[i - 1];
    if (!dt.isFinite || dt <= 0) {
      gapM += d;
      continue;
    }
    if (d / dt > calibrationMaxSpeedMps) {
      // GPS-телепорт: расстояние есть, но бежать с такой скоростью нельзя.
      // Не даём скачку раздуть дистанцию и занизить темп.
      gapM += d;
      continue;
    }
    final grade = track.hasElevation && d > 0
        ? (track.eles[i] - track.eles[i - 1]) / d
        : 0.0;
    final gap = gapFactor(grade);
    final movingSpeed = d > 0 ? d / dt * math.max(1.0, gap) : 0.0;
    if (dt > calibrationMaxGapSec) {
      // Длинный разрыв: по следующей точке оцениваем, какая средняя
      // скорость нужна была, чтобы пройти d за dt. Если она ниже порога
      // бега, интервал — отдых/потеря GPS; если выше — это движение
      // (например, редкая запись трека) и его можно учесть в темпе.
      if (movingSpeed < calibrationMinSpeedMps) {
        gapM += d;
        pendingRestSec += dt;
        continue;
      }
    }

    // Дистанцию для карточки считаем только по интервалам с корректным
    // временем. Иначе сегмент без времени раздувает «всего км», хотя в
    // прогноз он не попадает.
    timedM += d;
    timedSec += dt;
    if (d < calibrationMinIntervalM) continue;

    // Медленный шаг в гору — это движение, а не остановка. Порог проверяем
    // по эквивалентной ровной скорости; спуск и равнина не смягчаем, иначе
    // в ходовое время попадёт GPS-дрейф на месте.
    if (movingSpeed < calibrationMinSpeedMps) {
      // Почти стояние: для модели усталости это отдых, а не темп.
      if (movingSpeed < 0.5) pendingRestSec += dt;
      continue;
    }

    final middle =
        (parsed.metrics.cumDist2d[i - 1] + parsed.metrics.cumDist2d[i]) / 2;

    final run = _runAt(surfaceRuns, middle);
    final type =
        run?.type ??
        (kind == CalibrationTrackKind.asphalt
            ? SurfaceType.asphalt
            : SurfaceType.unknown);
    if (run != null) classifiedM += d;

    // Приводим темп к эталону — трейловым кроссовкам: разница обуви не
    // должна попасть в коэффициент покрытия (§4 документации).
    final shoeDivisor = calibrationShoeFactor(
      shoe: shoe,
      surface: type,
      profile: factors,
    );
    final intervalFlatSec = dt / gap / shoeDivisor;

    // Нормализация погоды: берём готовый множитель окружения из того же
    // расчёта, что и план. Он уже учитывает покрытие, мокрость, болото,
    // снег, урбанизацию, дорожный класс и укатку. Обувь исключаем — она
    // нормализуется отдельно.
    final double? environment;
    final runShoe = run != null && run.shoeFactor.isFinite && run.shoeFactor > 0
        ? run.shoeFactor
        : 1.0;
    if (weather != null &&
        !weather.isNormals &&
        run != null &&
        run.factor.isFinite &&
        run.factor > 0) {
      environment = run.factor / runShoe;
    } else {
      environment = null;
    }

    // Нормированный темп для оценки усталости: из него уже убраны GAP,
    // обувь, покрытие, погода и снег. Если полного env нет, используем
    // только то, что известно из участка.
    var normalizedSec = intervalFlatSec;
    final envForFatigue =
        environment ??
        (run != null && run.factor.isFinite && run.factor > 0
            ? run.factor / runShoe
            : 1.0);
    if (envForFatigue.isFinite && envForFatigue > 0) {
      normalizedSec = intervalFlatSec / envForFatigue;
    }
    final progress = totalPathM > 0
        ? (middle / totalPathM).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final fatigueBin = (progress * calibrationFatigueBins).floor().clamp(
      0,
      calibrationFatigueBins - 1,
    );
    fatigueDist[fatigueBin] += d;
    fatigueSec[fatigueBin] += normalizedSec;

    if (kind == CalibrationTrackKind.trail) {
      final snowRun = _runAt(snowRunsForBins, middle);
      final tempC = snowRun?.tempC;
      if (snowRun != null &&
          tempC != null &&
          tempC.isFinite &&
          snowRun.type != SurfaceType.lakeIce &&
          snowRun.effectiveSnowDepthM >= factors.snow.thresholdM &&
          snowRun.snowFactor > 1.0) {
        final nonSnow = snowRun.surfaceFactor * snowRun.heatFactor;
        if (nonSnow.isFinite && nonSnow > 0) {
          final adjustedFlatSec = intervalFlatSec / nonSnow;
          final freshAdd = math.min(
            factors.snow.freshAddMax,
            snowRun.freshSnowCm * factors.snow.freshAddPerCm,
          );
          snowIntervals.add(
            _SnowInterval(
              distanceM: d,
              adjustedFlatSec: adjustedFlatSec,
              tempC: tempC,
              effectiveDepthM: snowRun.effectiveSnowDepthM,
              freshAdd: freshAdd,
              crustFactor: snowRun.crustFactor > 0 ? snowRun.crustFactor : 1.0,
              progress: progress,
            ),
          );
        }
      }
    }

    // Сегмент для усталостной модели: однородные условия или ~1 км.
    var restBefore = 0.0;
    if (pendingRestSec >= 30) {
      flushSegment();
      restBefore = pendingRestSec;
    }
    pendingRestSec = 0;
    final surfaceType = type;
    final segmentWetness = run?.wetness ?? Wetness.dry;
    final snowDepth = run?.effectiveSnowDepthM ?? 0;
    final segmentKey = _segmentConditionKey(
      surfaceType,
      segmentWetness,
      snowDepth,
    );
    if (segmentBuilder != null &&
        (segmentBuilder!.key != segmentKey ||
            segmentBuilder!.distanceM >= 1000)) {
      flushSegment();
    }
    segmentBuilder ??= _SegmentBuilder(
      startM: middle - d / 2,
      key: segmentKey,
      surface: surfaceType,
      wetness: segmentWetness,
      restBeforeSec: restBefore,
    );
    segmentBuilder!.add(
      endM: middle + d / 2,
      distanceM: d,
      normalizedSec: normalizedSec,
      movingSec: dt,
      effectiveSnowDepthM: snowDepth,
      surfaceFactor: run?.surfaceFactor ?? 1,
      snowFactor: run?.snowFactor ?? 1,
      heatFactor: run?.heatFactor ?? 1,
      gapFactor: gap,
    );

    movingM += d;
    movingSec += dt;
    flatSec += intervalFlatSec;
    classes[type] =
        (classes[type] ??
            const CalibrationAggregate(distanceM: 0, flatSec: 0)) +
        CalibrationAggregate(
          distanceM: d,
          flatSec: intervalFlatSec,
          environmentFactor: environment,
        );
  }
  flushSegment();

  if (movingM < calibrationMinTrackM) {
    return const CalibrationBuildResult.failure(
      'Ходовой части меньше 1 км: слишком много стоянок.',
    );
  }

  double? minEleM;
  double? maxEleM;
  if (track.hasElevation) {
    for (final ele in track.eles) {
      if (!ele.isFinite) continue;
      if (minEleM == null || ele < minEleM) minEleM = ele;
      if (maxEleM == null || ele > maxEleM) maxEleM = ele;
    }
  }

  final startLat = track.lats.isNotEmpty ? track.lats.first : null;
  final startLon = track.lons.isNotEmpty ? track.lons.first : null;
  final finishLat = track.lats.isNotEmpty ? track.lats.last : null;
  final finishLon = track.lons.isNotEmpty ? track.lons.last : null;

  // Усталость: сравниваем нормированный темп в первых и последних 20%
  // ходовой дистанции. Разница темпов — это не снег и не рельеф, а
  // накопившееся замедление бегуна.
  double? fatiguePct;
  double? fatigueStartPace;
  double? fatigueEndPace;
  final startDist = fatigueDist[0] + fatigueDist[1];
  final endDist =
      fatigueDist[calibrationFatigueBins - 2] +
      fatigueDist[calibrationFatigueBins - 1];
  if (movingM >= calibrationMinFatigueTrackM &&
      startDist >= calibrationMinFatigueWindowM &&
      endDist >= calibrationMinFatigueWindowM) {
    final startSec = fatigueSec[0] + fatigueSec[1];
    final endSec =
        fatigueSec[calibrationFatigueBins - 2] +
        fatigueSec[calibrationFatigueBins - 1];
    if (startSec > 0 && endSec > 0) {
      fatigueStartPace = startSec / startDist * 1000;
      fatigueEndPace = endSec / endDist * 1000;
      if (fatigueStartPace > 0) {
        fatiguePct = (fatigueEndPace / fatigueStartPace - 1) * 100;
      }
    }
  }

  final snowBuilders = <int, _SnowBinBuilder>{};
  final fatigueSlope =
      fatigueStartPace != null && fatigueEndPace != null && fatigueStartPace > 0
      ? ((fatigueEndPace / fatigueStartPace - 1) / 0.8)
            .clamp(-0.8, 3.0)
            .toDouble()
      : null;
  for (final interval in snowIntervals) {
    var adjusted = interval.adjustedFlatSec;
    if (fatigueSlope != null) {
      // Приводим темп участка к «свежему» темпу начала трека: линейный
      // тренд усталости убираем, чтобы она не попала в снежный коэффициент.
      final multiplier = 1 + fatigueSlope * (interval.progress - 0.1);
      if (multiplier.isFinite && multiplier > 0.1) {
        adjusted = adjusted / multiplier;
      }
    }
    snowBuilders
        .putIfAbsent(interval.tempC.round(), _SnowBinBuilder.new)
        .add(
          distanceM: interval.distanceM,
          adjustedFlatSec: adjusted,
          tempC: interval.tempC,
          effectiveDepthM: interval.effectiveDepthM,
          freshAdd: interval.freshAdd,
          crustFactor: interval.crustFactor,
        );
  }
  final snowBins = <CalibrationSnowBin>[];
  for (final key in snowBuilders.keys.toList()..sort()) {
    final bin = snowBuilders[key]!.build();
    if (bin != null) snowBins.add(bin);
  }

  return CalibrationBuildResult.track(
    CalibrationTrack(
      id: id,
      name: name,
      kind: kind,
      totalKm: timedM / 1000,
      movingKm: movingM / 1000,
      ascentM: parsed.totalAscentM,
      descentM: track.hasElevation ? parsed.totalDescentM : null,
      modelAscentM: parsed.modelAscentM,
      modelEnabled: modelEnabled,
      isDnf: isDnf,
      flatPaceSecPerKm: flatSec / movingM * 1000,
      classifiedShare: movingM > 0 ? classifiedM / movingM : 0,
      timedPaceSecPerKm: timedM > 0 ? timedSec / timedM * 1000 : null,
      movingSec: movingSec,
      elapsedSec: fullElapsedSec > 0 ? fullElapsedSec : null,
      minEleM: minEleM,
      maxEleM: maxEleM,
      startLat: startLat,
      startLon: startLon,
      finishLat: finishLat,
      finishLon: finishLon,
      classes: classes,
      createdAt: createdAt ?? DateTime.now(),
      gapKm: gapM / 1000,
      city: city,
      region: region,
      avgHeartRate: track.averageHeartRate,
      weather: weather,
      shoe: shoe,
      snowBins: snowBins,
      segments: enduranceSegments,
      fatiguePct: fatiguePct,
      fatigueStartPaceSecPerKm: fatigueStartPace,
      fatigueEndPaceSecPerKm: fatigueEndPace,
    ),
  );
}

/// Время от старта трека до точки [distanceM], сек.
///
/// [distanceM] — километраж от Start, как в `EnvironmentService`. Нужно,
/// чтобы историческая погода в калибровке выбиралась на фактическое время
/// прохождения, а не на условные 6:00/км. Трек должен иметь время во всех
/// точках: `buildCalibrationTrack` это уже требует.
double calibrationElapsedSecAt(ParsedTrack parsed, double distanceM) {
  final track = parsed.track;
  final cum = parsed.metrics.cumDist2d;
  if (!track.hasTime || cum.isEmpty || track.timesSec.isEmpty) return 0;
  final first = track.timesSec.first;
  final target = distanceM - parsed.startOffsetM;
  if (!target.isFinite || target <= 0) return 0;
  if (target >= cum.last) return track.timesSec.last - first;

  var lo = 0;
  var hi = cum.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (cum[mid] < target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final index = lo;
  if (index <= 0) return 0;
  final d0 = cum[index - 1];
  final d1 = cum[index];
  final t0 = track.timesSec[index - 1];
  final t1 = track.timesSec[index];
  if (!d0.isFinite || !d1.isFinite || d1 <= d0) return t0 - first;
  final fraction = ((target - d0) / (d1 - d0)).clamp(0.0, 1.0).toDouble();
  return t0 + (t1 - t0) * fraction - first;
}

/// Собирает эталонный асфальтовый забег из дистанции и времени.
///
/// Для городского раздела не нужно разбирать покрытие: пользователь знает
/// дистанцию и время, а трек нужен только чтобы их подставить. Темп
/// приводится к трейловым кроссовкам тем же множителем обуви, что и у
/// остальных треков.
CalibrationBuildResult buildCalibrationReference({
  required String id,
  required String name,
  required double distanceKm,
  required double timeSec,
  ShoeKind? shoe,
  FactorProfile? profile,
  DateTime? createdAt,
  double? avgHeartRate,
}) {
  if (!distanceKm.isFinite || distanceKm <= 0) {
    return const CalibrationBuildResult.failure(
      'Дистанция должна быть больше нуля.',
    );
  }
  if (!timeSec.isFinite || timeSec <= 0) {
    return const CalibrationBuildResult.failure(
      'Время должно быть больше нуля.',
    );
  }

  final factors = profile ?? FactorProfile.defaults();
  final actualPace = timeSec / distanceKm;
  final divisor = calibrationShoeFactor(
    shoe: shoe,
    surface: SurfaceType.asphalt,
    profile: factors,
  );
  final distanceM = distanceKm * 1000;
  return CalibrationBuildResult.track(
    CalibrationTrack(
      id: id,
      name: name,
      kind: CalibrationTrackKind.asphalt,
      totalKm: distanceKm,
      movingKm: distanceKm,
      ascentM: 0,
      flatPaceSecPerKm: actualPace / divisor,
      timedPaceSecPerKm: actualPace,
      movingSec: timeSec,
      classifiedShare: 0,
      classes: {
        SurfaceType.asphalt: CalibrationAggregate(
          distanceM: distanceM,
          flatSec: timeSec / divisor,
        ),
      },
      createdAt: createdAt ?? DateTime.now(),
      avgHeartRate: avgHeartRate,
      shoe: shoe,
    ),
  );
}

/// Откуда получен коэффициент.
enum CalibrationMethod { withinTrack, baseline }

/// Насколько результату можно доверять.
enum CalibrationQuality { strong, rough, insufficient }

/// Один коэффициент покрытия.
class CalibrationFactor {
  const CalibrationFactor({
    required this.surface,
    required this.factor,
    required this.method,
    required this.trackCount,
    required this.distanceKm,
    required this.quality,
    this.low,
    this.high,
    this.alternative,
  });

  final SurfaceType surface;
  final double factor;
  final CalibrationMethod method;
  final int trackCount;
  final double distanceKm;
  final CalibrationQuality quality;
  final double? low;
  final double? high;

  /// Альтернативная оценка того же покрытия. Основная — сравнение с
  /// городским эталоном; внутритрековая остаётся справочной и не заменяет её.
  final CalibrationFactor? alternative;

  CalibrationFactor withAlternative(CalibrationFactor alternative) {
    return CalibrationFactor(
      surface: surface,
      factor: factor,
      method: method,
      trackCount: trackCount,
      distanceKm: distanceKm,
      quality: quality,
      low: low,
      high: high,
      alternative: alternative,
    );
  }

  /// Меняет основную и альтернативную оценки местами.
  ///
  /// Нужно, когда сравнение с городом грубое (мало треков), а
  /// внутритрековая оценка опирается на заметно больше данных: тогда
  /// внутритрековая становится основной.
  CalibrationFactor withSwappedAlternative() {
    final alt = alternative;
    if (alt == null) return this;
    return CalibrationFactor(
      surface: surface,
      factor: alt.factor,
      method: alt.method,
      trackCount: alt.trackCount,
      distanceKm: alt.distanceKm,
      quality: alt.quality,
      low: alt.low,
      high: alt.high,
      alternative: CalibrationFactor(
        surface: surface,
        factor: factor,
        method: method,
        trackCount: trackCount,
        distanceKm: distanceKm,
        quality: quality,
        low: low,
        high: high,
      ),
    );
  }

  bool get hasInterval => low != null && high != null;

  bool get applicable =>
      quality != CalibrationQuality.insufficient &&
      factor.isFinite &&
      factor > 0;
}

/// Узел снежной кривой: температура, было/стало и подтверждение данными.
class CalibrationSnowKnot {
  const CalibrationSnowKnot({
    required this.tempC,
    required this.before,
    required this.after,
    required this.distanceKm,
    required this.calibrated,
  });

  final double tempC;
  final double before;
  final double after;
  final double distanceKm;

  /// Узел реально участвовал в наблюдениях; иначе он сглажен/усреднён.
  final bool calibrated;

  bool get changed => (after - before).abs() >= 0.005;
}

/// Результат калибровки температурной части снежной кривой.
class CalibrationSnowCurve {
  const CalibrationSnowCurve({
    required this.current,
    required this.proposed,
    required this.knots,
    required this.referenceDepthM,
    required this.referenceTempC,
    required this.minObservedTempC,
    required this.maxObservedTempC,
    required this.minObservedDepthM,
    required this.maxObservedDepthM,
    required this.trackCount,
    required this.distanceKm,
    required this.quality,
    this.note,
  });

  final ProfileCurve current;
  final ProfileCurve proposed;
  final List<CalibrationSnowKnot> knots;

  /// Опорные значения для графиков: медианы по снежным трекам.
  final double referenceDepthM;
  final double referenceTempC;

  final double minObservedTempC;
  final double maxObservedTempC;
  final double minObservedDepthM;
  final double maxObservedDepthM;
  final int trackCount;
  final double distanceKm;
  final CalibrationQuality quality;
  final String? note;

  bool get applicable => quality != CalibrationQuality.insufficient;
  bool get hasData => knots.any((knot) => knot.calibrated);
}

/// Итог калибровки.
class CalibrationReport {
  const CalibrationReport({
    required this.factors,
    this.snowCurve,
    this.warning,
  });

  final List<CalibrationFactor> factors;
  final CalibrationSnowCurve? snowCurve;
  final String? warning;

  bool get isEmpty => factors.isEmpty && (snowCurve?.applicable != true);
}

/// Выбор треков для расчёта коэффициентов: эталон и треки по покрытиям.
///
/// Без явного выбора движок берёт все подходящие треки; экран калибровки
/// всегда передаёт выбор, собранный из галочек пользователя.
class CalibrationTrackSelection {
  const CalibrationTrackSelection({
    this.baselineIds = const {},
    this.surfaceIds = const {},
    this.snowIds = const {},
  });

  /// Асфальтовые треки, задающие точку отсчёта.
  final Set<String> baselineIds;

  /// Какие треки считать для каждого покрытия.
  final Map<SurfaceType, Set<String>> surfaceIds;

  /// Треки для снежной кривой.
  final Set<String> snowIds;
}

/// Регрессия и сравнение с городским эталоном.
class CalibrationEngine {
  CalibrationEngine._();

  static CalibrationReport fit(
    List<CalibrationTrack> allTracks, {
    int bootstrap = 300,
    FactorProfile? profile,
    CalibrationTrackSelection? selection,
  }) {
    final factorProfile = profile ?? FactorProfile.defaults();
    final tracks = allTracks
        .where(
          (track) =>
              !track.referenceOnly &&
              track.movingKm * 1000 >= calibrationMinTrackM,
        )
        .toList();
    final byId = <String, CalibrationTrack>{
      for (final track in tracks) track.id: track,
    };
    final asphaltTracks = tracks.where((track) => track.isAsphalt).toList();
    final baselineIds = selection == null
        ? {for (final track in asphaltTracks) track.id}
        : selection.baselineIds;
    final baseline = [
      for (final track in asphaltTracks)
        if (baselineIds.contains(track.id)) track,
    ];
    if (baseline.isEmpty) {
      return const CalibrationReport(
        factors: [],
        warning:
            'Отметьте хотя бы один асфальтовый трек: он задаёт точку отсчёта.',
      );
    }
    final referenceLog = _meanLogPace(baseline, SurfaceType.asphalt);
    if (referenceLog == null) {
      return const CalibrationReport(
        factors: [],
        warning: 'Асфальтовых треков слишком мало для точки отсчёта.',
      );
    }

    final selectedBySurface = _selectedTracksBySurface(tracks, byId, selection);
    final within = _fitWithinTrack(tracks, selectedBySurface, bootstrap);
    final baselineFactors = <SurfaceType, CalibrationFactor>{
      for (final factor in _fitBaseline(
        selectedBySurface,
        baseline,
        referenceLog,
        bootstrap,
      ))
        factor.surface: factor,
    };
    final withinBySurface = <SurfaceType, CalibrationFactor>{
      for (final factor in within) factor.surface: factor,
    };
    final bySurface = <SurfaceType, CalibrationFactor>{};
    final surfaces = {...baselineFactors.keys, ...withinBySurface.keys};
    for (final surface in surfaces) {
      final primary = baselineFactors[surface];
      final alternative = withinBySurface[surface];
      if (primary == null) {
        if (alternative != null) bySurface[surface] = alternative;
        continue;
      }
      var chosen = alternative == null
          ? primary
          : primary.withAlternative(alternative);
      if (alternative != null &&
          primary.quality == CalibrationQuality.rough &&
          alternative.quality != CalibrationQuality.insufficient &&
          alternative.trackCount > primary.trackCount &&
          alternative.distanceKm > primary.distanceKm) {
        chosen = chosen.withSwappedAlternative();
      }
      bySurface[surface] = chosen;
    }
    final factors = bySurface.values.toList()
      ..sort((a, b) => a.surface.index.compareTo(b.surface.index));
    final snowCurve = _fitSnowCurve(
      tracks,
      byId,
      referenceLog,
      factorProfile,
      selection,
    );
    return CalibrationReport(
      factors: factors,
      snowCurve: snowCurve,
      warning: factors.isEmpty && (snowCurve == null || !snowCurve.applicable)
          ? 'Пока нет данных для коэффициентов: отметьте разобранные треки.'
          : null,
    );
  }

  /// Треки-кандидаты по каждому покрытию: явный выбор или все подходящие.
  static Map<SurfaceType, List<CalibrationTrack>> _selectedTracksBySurface(
    List<CalibrationTrack> tracks,
    Map<String, CalibrationTrack> byId,
    CalibrationTrackSelection? selection,
  ) {
    final result = <SurfaceType, List<CalibrationTrack>>{};
    if (selection != null) {
      for (final entry in selection.surfaceIds.entries) {
        if (!isCalibratableSurface(entry.key)) continue;
        final list = <CalibrationTrack>[];
        for (final id in entry.value) {
          final track = byId[id];
          if (track == null || track.isAsphalt) continue;
          final aggregate = track.classes[entry.key];
          if (aggregate == null ||
              aggregate.distanceM < calibrationMinClassM ||
              aggregate.flatPaceSecPerKm <= 0) {
            continue;
          }
          list.add(track);
        }
        if (list.isNotEmpty) result[entry.key] = list;
      }
      return result;
    }
    for (final track in tracks) {
      if (track.isAsphalt) continue;
      for (final entry in track.classes.entries) {
        if (!isCalibratableSurface(entry.key)) continue;
        if (entry.value.distanceM < calibrationMinClassM ||
            entry.value.flatPaceSecPerKm <= 0) {
          continue;
        }
        result.putIfAbsent(entry.key, () => <CalibrationTrack>[]).add(track);
      }
    }
    return result;
  }

  static List<CalibrationFactor> _fitBaseline(
    Map<SurfaceType, List<CalibrationTrack>> selectedBySurface,
    List<CalibrationTrack> baseline,
    double referenceLog,
    int bootstrap,
  ) {
    final result = <CalibrationFactor>[];
    var seed = 11;
    for (final entry in selectedBySurface.entries) {
      final target = entry.key;
      final group = entry.value;
      final groupMean = _meanLogPace(group, target);
      if (groupMean == null) continue;
      final factor = math.exp(groupMean - referenceLog);
      if (!factor.isFinite || factor <= 0) continue;
      final values = <double>[];
      final rng = math.Random(seed++);
      for (var b = 0; b < bootstrap; b++) {
        final groupSample = _resample(group, rng);
        final citySample = _resample(baseline, rng);
        final groupValue = _meanLogPace(groupSample, target);
        final cityValue = _meanLogPace(citySample, SurfaceType.asphalt);
        if (groupValue == null || cityValue == null) continue;
        values.add(math.exp(groupValue - cityValue));
      }
      final low =
          group.length >= 2 && baseline.length >= 2 && values.length >= 30
          ? _percentile(values, 0.025)
          : null;
      final high =
          group.length >= 2 && baseline.length >= 2 && values.length >= 30
          ? _percentile(values, 0.975)
          : null;
      final width = low != null && high != null ? high - low : 1.0;
      final quality = group.length >= 3 && width <= 0.10
          ? CalibrationQuality.strong
          : group.isNotEmpty
          ? CalibrationQuality.rough
          : CalibrationQuality.insufficient;
      result.add(
        CalibrationFactor(
          surface: target,
          factor: factor,
          low: low,
          high: high,
          method: CalibrationMethod.baseline,
          trackCount: group.length,
          distanceKm: _classDistanceKm(group, target),
          quality: quality,
        ),
      );
    }
    return result;
  }

  static List<CalibrationFactor> _fitWithinTrack(
    List<CalibrationTrack> tracks,
    Map<SurfaceType, List<CalibrationTrack>> selectedBySurface,
    int bootstrap,
  ) {
    if (selectedBySurface.isEmpty) return const [];
    final totalDistance = <SurfaceType, double>{};
    final trackCounts = <SurfaceType, int>{};
    for (final entry in selectedBySurface.entries) {
      final type = entry.key;
      final seen = <String>{};
      for (final track in entry.value) {
        if (!seen.add(track.id)) continue;
        final aggregate = track.classes[type];
        if (aggregate == null || aggregate.distanceM < calibrationMinClassM) {
          continue;
        }
        totalDistance[type] = (totalDistance[type] ?? 0) + aggregate.distanceM;
        trackCounts[type] = (trackCounts[type] ?? 0) + 1;
      }
    }
    final classes = _connectedWithinClasses(tracks, selectedBySurface);
    if (classes.length < 2) return const [];

    final observations = _observations(tracks, classes, selectedBySurface);
    if (observations.isEmpty) return const [];
    final beta = _solveFactors(observations, classes, ridge: true);
    if (beta == null) return const [];

    final samples = <SurfaceType, List<double>>{};
    final rng = math.Random(7);
    for (var b = 0; b < bootstrap; b++) {
      final order = [
        for (var i = 0; i < tracks.length; i++) rng.nextInt(tracks.length),
      ];
      final resampled = <CalibrationTrack>[
        for (final index in order) tracks[index],
      ];
      final active = _classesInObservations(
        _observations(resampled, classes, selectedBySurface),
      );
      if (!active.contains(SurfaceType.asphalt)) continue;
      final obs = _observations(resampled, active, selectedBySurface);
      final fitted = _solveFactors(obs, active, ridge: true);
      if (fitted == null) continue;
      for (final entry in fitted.entries) {
        if (entry.key == SurfaceType.asphalt) continue;
        samples.putIfAbsent(entry.key, () => []).add(entry.value);
      }
    }

    final result = <CalibrationFactor>[];
    for (final type in classes) {
      if (type == SurfaceType.asphalt) continue;
      final factor = beta[type];
      if (factor == null || factor <= 0) continue;
      final values = samples[type] ?? const <double>[];
      final count = trackCounts[type] ?? 0;
      final enoughTracks = count >= 2;
      final low = enoughTracks && values.length >= 30
          ? _percentile(values, 0.025)
          : null;
      final high = enoughTracks && values.length >= 30
          ? _percentile(values, 0.975)
          : null;
      final width = low != null && high != null ? high - low : 1.0;
      final km = (totalDistance[type] ?? 0) / 1000;
      final quality = count >= 2 && km >= 2 && width <= 0.12
          ? CalibrationQuality.strong
          : count >= 1 && km >= 1
          ? CalibrationQuality.rough
          : CalibrationQuality.insufficient;
      result.add(
        CalibrationFactor(
          surface: type,
          factor: factor,
          low: low,
          high: high,
          method: CalibrationMethod.withinTrack,
          trackCount: count,
          distanceKm: km,
          quality: quality,
        ),
      );
    }
    return result;
  }

  /// Классы, связанные с асфальтом через выбранные треки, где они
  /// встречаются вместе. Иначе свободный член трека поглотит эффект.
  static Set<SurfaceType> _connectedWithinClasses(
    List<CalibrationTrack> tracks,
    Map<SurfaceType, List<CalibrationTrack>> selectedBySurface,
  ) {
    final selectedIdsBySurface = <SurfaceType, Set<String>>{
      for (final entry in selectedBySurface.entries)
        entry.key: {for (final track in entry.value) track.id},
    };
    final dsu = _Dsu(SurfaceType.values.length);
    for (final track in tracks) {
      final selectedAny = selectedIdsBySurface.values.any(
        (ids) => ids.contains(track.id),
      );
      final present = <SurfaceType>[];
      final asphalt = track.classes[SurfaceType.asphalt];
      if ((track.isAsphalt || selectedAny) &&
          asphalt != null &&
          asphalt.distanceM >= calibrationMinClassM) {
        present.add(SurfaceType.asphalt);
      }
      for (final entry in selectedIdsBySurface.entries) {
        if (entry.key == SurfaceType.asphalt) continue;
        if (!entry.value.contains(track.id)) continue;
        final aggregate = track.classes[entry.key];
        if (aggregate == null || aggregate.distanceM < calibrationMinClassM) {
          continue;
        }
        present.add(entry.key);
      }
      for (var i = 1; i < present.length; i++) {
        dsu.union(present[0].index, present[i].index);
      }
    }
    final asphaltRoot = dsu.find(SurfaceType.asphalt.index);
    final connected = <SurfaceType>{
      for (final entry in selectedIdsBySurface.entries)
        if (dsu.find(entry.key.index) == asphaltRoot) entry.key,
    };
    if (connected.isEmpty) return const {};
    connected.add(SurfaceType.asphalt);
    return connected;
  }

  /// Длина целевого класса в группе: именно она участвует в среднем.
  static double _classDistanceKm(
    List<CalibrationTrack> tracks,
    SurfaceType target,
  ) {
    var distanceM = 0.0;
    for (final track in tracks) {
      final aggregate = track.classes[target];
      if (aggregate != null) distanceM += aggregate.distanceM;
    }
    return distanceM / 1000;
  }

  static CalibrationSnowCurve? _fitSnowCurve(
    List<CalibrationTrack> tracks,
    Map<String, CalibrationTrack> byId,
    double referenceLog,
    FactorProfile profile,
    CalibrationTrackSelection? selection,
  ) {
    final List<CalibrationTrack> snowTracks;
    if (selection == null) {
      snowTracks = [
        for (final track in tracks)
          if (track.snowBins.isNotEmpty) track,
      ];
    } else {
      snowTracks = [
        for (final id in selection.snowIds)
          if (byId[id] != null && byId[id]!.snowBins.isNotEmpty) byId[id]!,
      ];
    }
    if (snowTracks.isEmpty) return null;

    final current = profile.snow.tempCoeff;
    final xs = [for (final point in current.points) point.x];
    final oldYs = [for (final point in current.points) point.y];
    if (xs.length < 2) {
      return _snowCurveInsufficient(
        current: current,
        note: 'Нет городского асфальтового эталона для снежной калибровки.',
      );
    }
    final cityPace = math.exp(referenceLog);
    final snow = profile.snow;
    final observations = <_SnowObs>[];
    final depthValues = <({double value, double weight})>[];
    final tempValues = <({double value, double weight})>[];
    final usedTracks = <String>{};
    var totalSnowDistance = 0.0;

    for (final track in snowTracks) {
      for (final bin in track.snowBins) {
        if (bin.distanceM <= 0 ||
            !bin.adjustedFlatSec.isFinite ||
            bin.adjustedFlatSec <= 0 ||
            !bin.tempC.isFinite ||
            bin.tempC > 0) {
          continue;
        }
        if (bin.effectiveDepthM < snow.thresholdM) continue;
        final observedFactor = bin.adjustedFlatPaceSecPerKm / cityPace;
        if (!observedFactor.isFinite || observedFactor <= 0) continue;
        final crust = bin.crustFactor.isFinite && bin.crustFactor > 0
            ? bin.crustFactor
            : 1.0;
        final fresh = bin.freshAdd.isFinite && bin.freshAdd > 0
            ? bin.freshAdd
            : 0.0;
        final y = observedFactor / crust - 1 - fresh;
        if (y <= 0) continue;
        final depth = math.min(bin.effectiveDepthM, snow.maxDepthM);
        var depthTerm = snow.depthCoeff * depth;
        if (depth > snow.deepFromM && bin.tempC >= snow.deepMinTempC) {
          depthTerm += snow.deepCoeff * (depth - snow.deepFromM);
        }
        if (!depthTerm.isFinite || depthTerm <= 0) continue;
        observations.add(
          _SnowObs(
            tempC: bin.tempC,
            cObs: (y / depthTerm)
                .clamp(calibrationSnowCoeffMin, calibrationSnowCoeffMax)
                .toDouble(),
            depthTerm: depthTerm,
            weight: bin.distanceM,
          ),
        );
        depthValues.add((value: bin.effectiveDepthM, weight: bin.distanceM));
        tempValues.add((value: bin.tempC, weight: bin.distanceM));
        totalSnowDistance += bin.distanceM;
        usedTracks.add(track.id);
      }
    }

    final trackCount = usedTracks.length;
    final distanceKm = totalSnowDistance / 1000;
    if (observations.isEmpty || totalSnowDistance < calibrationMinClassTotalM) {
      return _snowCurveInsufficient(
        current: current,
        trackCount: trackCount,
        distanceKm: distanceKm,
        referenceDepthM: depthValues.isEmpty
            ? 0.25
            : _weightedMedian(depthValues),
        referenceTempC: tempValues.isEmpty ? -8 : _weightedMedian(tempValues),
        minTempC: tempValues.isEmpty
            ? -8
            : tempValues.map((item) => item.value).reduce(math.min),
        maxTempC: tempValues.isEmpty
            ? -8
            : tempValues.map((item) => item.value).reduce(math.max),
        minDepthM: depthValues.isEmpty
            ? 0.25
            : depthValues.map((item) => item.value).reduce(math.min),
        maxDepthM: depthValues.isEmpty
            ? 0.25
            : depthValues.map((item) => item.value).reduce(math.max),
        note:
            'Недостаточно данных со снегом: нужно от 1 км снежных участков '
            'с глубиной, температурой и эффективной расчисткой. '
            'Старые снежные сводки нужно переимпортировать.',
      );
    }

    final totalWeight = observations.fold<double>(
      0,
      (sum, obs) => sum + obs.weight,
    );
    final depthTermValues = [
      for (final obs in observations)
        (value: obs.depthTerm, weight: obs.weight),
    ];
    final depthTermRef = _weightedMedian(depthTermValues);
    final n = xs.length;
    final matrix = List.generate(n, (_) => List<double>.filled(n, 0));
    final rhs = List<double>.filled(n, 0);
    final knotWeight = List<double>.filled(n, 0);
    for (final obs in observations) {
      final weights = _curveInterpolationWeights(xs, obs.tempC);
      final scale = depthTermRef > 0 ? obs.depthTerm / depthTermRef : 1.0;
      final w =
          obs.weight /
          totalWeight *
          (scale * scale).clamp(0.05, 4.0).toDouble();
      for (var j = 0; j < n; j++) {
        final wj = weights[j];
        if (wj == 0) continue;
        knotWeight[j] += obs.weight * wj;
        rhs[j] += w * wj * obs.cObs;
        for (var k = 0; k < n; k++) {
          final wk = weights[k];
          if (wk == 0) continue;
          matrix[j][k] += w * wj * wk;
        }
      }
    }

    // Узлы без данных держим около текущей кривой, а соседние связываем
    // штрафом на излом: переход получается плавным, без ступеньки.
    for (var j = 0; j < n; j++) {
      final prior = knotWeight[j] > 0 ? 0.01 : 1.0;
      matrix[j][j] += prior;
      rhs[j] += prior * oldYs[j];
    }
    const smoothness = 0.03;
    for (var j = 1; j < n - 1; j++) {
      const coeff = [1.0, -2.0, 1.0];
      for (var a = 0; a < 3; a++) {
        for (var b = 0; b < 3; b++) {
          matrix[j - 1 + a][j - 1 + b] += smoothness * coeff[a] * coeff[b];
        }
      }
    }
    final solution = _solve(matrix, rhs);
    final proposedYs = List<double>.of(oldYs);
    if (solution != null) {
      for (var j = 0; j < n; j++) {
        final value = solution[j];
        if (!value.isFinite) continue;
        proposedYs[j] = value
            .clamp(calibrationSnowCoeffMin, calibrationSnowCoeffMax)
            .toDouble();
      }
    }
    final knots = [
      for (var j = 0; j < n; j++)
        CalibrationSnowKnot(
          tempC: xs[j],
          before: oldYs[j],
          after: proposedYs[j],
          distanceKm: knotWeight[j] / 1000,
          calibrated: knotWeight[j] > 0,
        ),
    ];
    final quality = trackCount >= 3 && distanceKm >= 5
        ? CalibrationQuality.strong
        : trackCount >= 1 && distanceKm >= 1
        ? CalibrationQuality.rough
        : CalibrationQuality.insufficient;
    final minTemp = tempValues.map((item) => item.value).reduce(math.min);
    final maxTemp = tempValues.map((item) => item.value).reduce(math.max);
    final minDepth = depthValues.map((item) => item.value).reduce(math.min);
    final maxDepth = depthValues.map((item) => item.value).reduce(math.max);
    return CalibrationSnowCurve(
      current: current,
      proposed: ProfileCurve([
        for (var j = 0; j < n; j++) (x: xs[j], y: proposedYs[j]),
      ]),
      knots: knots,
      referenceDepthM: _weightedMedian(depthValues),
      referenceTempC: _weightedMedian(tempValues),
      minObservedTempC: minTemp,
      maxObservedTempC: maxTemp,
      minObservedDepthM: minDepth,
      maxObservedDepthM: maxDepth,
      trackCount: trackCount,
      distanceKm: distanceKm,
      quality: quality,
      note: quality == CalibrationQuality.insufficient
          ? 'Недостаточно данных для уверенной калибровки снежной кривой.'
          : null,
    );
  }

  static CalibrationSnowCurve _snowCurveInsufficient({
    required ProfileCurve current,
    required String note,
    int trackCount = 0,
    double distanceKm = 0,
    double referenceDepthM = 0.25,
    double referenceTempC = -8,
    double minTempC = -8,
    double maxTempC = -8,
    double minDepthM = 0.25,
    double maxDepthM = 0.25,
  }) {
    return CalibrationSnowCurve(
      current: current,
      proposed: current,
      knots: [
        for (final point in current.points)
          CalibrationSnowKnot(
            tempC: point.x,
            before: point.y,
            after: point.y,
            distanceKm: 0,
            calibrated: false,
          ),
      ],
      referenceDepthM: referenceDepthM,
      referenceTempC: referenceTempC,
      minObservedTempC: minTempC,
      maxObservedTempC: maxTempC,
      minObservedDepthM: minDepthM,
      maxObservedDepthM: maxDepthM,
      trackCount: trackCount,
      distanceKm: distanceKm,
      quality: CalibrationQuality.insufficient,
      note: note,
    );
  }

  static List<double> _curveInterpolationWeights(List<double> xs, double x) {
    final result = List<double>.filled(xs.length, 0);
    if (xs.isEmpty) return result;
    if (x <= xs.first) {
      result.first = 1;
      return result;
    }
    if (x >= xs.last) {
      result.last = 1;
      return result;
    }
    for (var i = 0; i + 1 < xs.length; i++) {
      if (x <= xs[i + 1]) {
        final span = xs[i + 1] - xs[i];
        final t = span > 0 ? (x - xs[i]) / span : 0.0;
        result[i] = 1 - t;
        result[i + 1] = t;
        return result;
      }
    }
    result.last = 1;
    return result;
  }

  static double _weightedMedian(List<({double value, double weight})> items) {
    if (items.isEmpty) return 0;
    final sorted = List.of(items)..sort((a, b) => a.value.compareTo(b.value));
    var total = 0.0;
    for (final item in sorted) {
      total += item.weight;
    }
    if (total <= 0) return sorted.first.value;
    var cumulative = 0.0;
    for (final item in sorted) {
      cumulative += item.weight;
      if (cumulative >= total / 2) return item.value;
    }
    return sorted.last.value;
  }

  /// Средний лог темпа по классу покрытия.
  ///
  /// Если у трека есть классы, берётся только целевой класс: асфальтовые
  /// участки грязевого трека не должны становиться опорой. Для старых сводок
  /// и треков без авто-покрытия классы пусты — тогда используется темп всего
  /// трека.
  static double? _meanLogPace(
    List<CalibrationTrack> tracks,
    SurfaceType? surface,
  ) {
    var weighted = 0.0;
    var weight = 0.0;
    for (final track in tracks) {
      if (surface == null || track.classes.isEmpty) {
        if (!track.flatPaceSecPerKm.isFinite ||
            track.flatPaceSecPerKm <= 0 ||
            track.movingKm <= 0) {
          continue;
        }
        final distanceM = track.movingKm * 1000;
        weighted += math.log(track.flatPaceSecPerKm) * distanceM;
        weight += distanceM;
        continue;
      }
      final aggregate = track.classes[surface];
      if (aggregate == null ||
          aggregate.distanceM < calibrationMinClassM ||
          aggregate.flatPaceSecPerKm <= 0) {
        continue;
      }
      weighted += math.log(aggregate.flatPaceSecPerKm) * aggregate.distanceM;
      weight += aggregate.distanceM;
    }
    if (surface != null && weight < calibrationMinClassTotalM) return null;
    if (weight <= 0) return null;
    return weighted / weight;
  }

  static List<CalibrationTrack> _resample(
    List<CalibrationTrack> tracks,
    math.Random rng,
  ) {
    return [
      for (var i = 0; i < tracks.length; i++)
        tracks[rng.nextInt(tracks.length)],
    ];
  }

  static List<_Observation> _observations(
    List<CalibrationTrack> tracks,
    Set<SurfaceType> classes,
    Map<SurfaceType, List<CalibrationTrack>> selectedBySurface,
  ) {
    final selectedIds = <SurfaceType, Set<String>>{
      for (final entry in selectedBySurface.entries)
        entry.key: {for (final track in entry.value) track.id},
    };
    final result = <_Observation>[];
    for (var trackIndex = 0; trackIndex < tracks.length; trackIndex++) {
      final track = tracks[trackIndex];
      final selectedAny = selectedIds.values.any(
        (ids) => ids.contains(track.id),
      );
      for (final type in classes) {
        if (type == SurfaceType.asphalt) {
          if (!track.isAsphalt && !selectedAny) continue;
        } else if (!(selectedIds[type]?.contains(track.id) ?? false)) {
          continue;
        }
        final aggregate = track.classes[type];
        if (aggregate == null ||
            aggregate.distanceM < calibrationMinClassM ||
            aggregate.flatPaceSecPerKm <= 0) {
          continue;
        }
        result.add(
          _Observation(
            trackIndex: trackIndex,
            type: type,
            y: math.log(aggregate.flatPaceSecPerKm),
            weight: aggregate.distanceM,
          ),
        );
      }
    }
    return result;
  }

  static Set<SurfaceType> _classesInObservations(
    List<_Observation> observations,
  ) {
    return {for (final observation in observations) observation.type};
  }

  /// Решает нормальные уравнения с гребнем на коэффициентах классов.
  ///
  /// Свободные члены заводятся только для треков, у которых есть хотя бы
  /// одно наблюдение: иначе неиспользуемый трек раздувает систему.
  static Map<SurfaceType, double>? _solveFactors(
    List<_Observation> observations,
    Set<SurfaceType> classes, {
    required bool ridge,
  }) {
    if (!observations.any((o) => o.type == SurfaceType.asphalt)) return null;
    final activeTracks = <int, int>{};
    for (final observation in observations) {
      activeTracks.putIfAbsent(
        observation.trackIndex,
        () => activeTracks.length,
      );
    }
    final ordered = classes.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final betaIndex = <SurfaceType, int>{};
    var size = activeTracks.length;
    for (final type in ordered) {
      if (type == SurfaceType.asphalt) continue;
      betaIndex[type] = size++;
    }
    if (size <= 0 || observations.length < size) return null;

    final matrix = List.generate(size, (_) => List<double>.filled(size, 0));
    final rhs = List<double>.filled(size, 0);
    var totalWeight = 0.0;
    for (final observation in observations) {
      final indices = <int>[activeTracks[observation.trackIndex]!];
      final beta = betaIndex[observation.type];
      if (beta != null) indices.add(beta);
      for (final i in indices) {
        rhs[i] += observation.weight * observation.y;
        for (final j in indices) {
          matrix[i][j] += observation.weight;
        }
      }
      totalWeight += observation.weight;
    }
    if (ridge && betaIndex.isNotEmpty) {
      final lambda = totalWeight / observations.length * 0.001;
      for (final index in betaIndex.values) {
        matrix[index][index] += lambda;
      }
    }
    final solution = _solve(matrix, rhs);
    if (solution == null) return null;

    final result = <SurfaceType, double>{SurfaceType.asphalt: 1.0};
    for (final entry in betaIndex.entries) {
      final value = math.exp(solution[entry.value]);
      if (!value.isFinite || value <= 0) return null;
      result[entry.key] = value;
    }
    return result;
  }

  static List<double>? _solve(List<List<double>> matrix, List<double> rhs) {
    final n = rhs.length;
    for (var col = 0; col < n; col++) {
      var pivot = col;
      for (var row = col + 1; row < n; row++) {
        if (matrix[row][col].abs() > matrix[pivot][col].abs()) pivot = row;
      }
      if (matrix[pivot][col].abs() < 1e-12) return null;
      if (pivot != col) {
        final row = matrix[pivot];
        matrix[pivot] = matrix[col];
        matrix[col] = row;
        final value = rhs[pivot];
        rhs[pivot] = rhs[col];
        rhs[col] = value;
      }
      final divisor = matrix[col][col];
      for (var row = col + 1; row < n; row++) {
        final factor = matrix[row][col] / divisor;
        if (factor == 0) continue;
        for (var c = col; c < n; c++) {
          matrix[row][c] -= factor * matrix[col][c];
        }
        rhs[row] -= factor * rhs[col];
      }
    }
    final result = List<double>.filled(n, 0);
    for (var row = n - 1; row >= 0; row--) {
      var value = rhs[row];
      for (var col = row + 1; col < n; col++) {
        value -= matrix[row][col] * result[col];
      }
      result[row] = value / matrix[row][row];
    }
    return result;
  }

  static double _percentile(List<double> values, double fraction) {
    final sorted = List<double>.of(values)..sort();
    final index = ((sorted.length - 1) * fraction).round();
    return sorted[index.clamp(0, sorted.length - 1)];
  }
}

class _SnowObs {
  const _SnowObs({
    required this.tempC,
    required this.cObs,
    required this.depthTerm,
    required this.weight,
  });

  final double tempC;
  final double cObs;
  final double depthTerm;
  final double weight;
}

class _Observation {
  const _Observation({
    required this.trackIndex,
    required this.type,
    required this.y,
    required this.weight,
  });

  final int trackIndex;
  final SurfaceType type;
  final double y;
  final double weight;
}

class _Dsu {
  _Dsu(int size) : _parent = List<int>.generate(size, (index) => index);

  final List<int> _parent;

  int find(int value) {
    var root = value;
    while (_parent[root] != root) {
      root = _parent[root];
    }
    var current = value;
    while (_parent[current] != current) {
      final next = _parent[current];
      _parent[current] = root;
      current = next;
    }
    return root;
  }

  void union(int a, int b) {
    final rootA = find(a);
    final rootB = find(b);
    if (rootA != rootB) _parent[rootB] = rootA;
  }
}

SurfaceRun? _runAt(List<SurfaceRun> runs, double distanceM) {
  for (final run in runs) {
    if (distanceM >= run.startM && distanceM <= run.endM) return run;
  }
  return null;
}

SurfaceType? _surfaceFromName(String name) {
  for (final type in SurfaceType.values) {
    if (type.name == name) return type;
  }
  return null;
}

double? _double(dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

double? _positive(dynamic value) {
  final parsed = _double(value);
  return parsed != null && parsed > 0 ? parsed : null;
}

/// Набор высоты может быть ровно нулём у плоского трека, поэтому ноль
/// сохраняем, а отрицательные и битые значения отбрасываем.
double? _nonNegative(dynamic value) {
  final parsed = _double(value);
  return parsed != null && parsed >= 0 ? parsed : null;
}
