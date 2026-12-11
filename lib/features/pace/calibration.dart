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

/// Стопки: разрыв больше 60 с или эквивалентная ровная скорость ниже
/// 0.7 м/с не считаем бегом. На подъёме порог проверяется через GAP:
/// медленный шаг в гору — движение, а не остановка. Спуск и равнина
/// остаются на 0.7 м/с сырой скорости. Скачок быстрее 12 м/с — это
/// GPS-телепорт, а не бег.
const double calibrationMaxGapSec = 60;
const double calibrationMinSpeedMps = 0.7;
const double calibrationMaxSpeedMps = 12.0;
const double calibrationMinIntervalM = 0.5;

/// Сценарий загрузки треков.
enum CalibrationScenario {
  city(
    key: 'city',
    label: 'Город / асфальт',
    hint: 'Точка отсчёта: ровный темп на асфальте',
    targetSurface: SurfaceType.asphalt,
    applicable: false,
  ),
  paving(
    key: 'paving',
    label: 'Плитка и бетон',
    hint: 'Твёрдое покрытие: плитка, бетон, брусчатка',
    targetSurface: SurfaceType.pavingStones,
  ),
  dirtDry(
    key: 'dirt_dry',
    label: 'Сухой грунт',
    hint: 'Трейл по сухому грунту и утоптанным тропам',
    targetSurface: SurfaceType.dirt,
  ),
  ground(
    key: 'ground',
    label: 'Лесная подстилка',
    hint: 'Земля, корни, лесная тропа',
    targetSurface: SurfaceType.ground,
  ),
  grass(
    key: 'grass',
    label: 'Трава и луга',
    hint: 'Поле, луг, степь',
    targetSurface: SurfaceType.grass,
  ),
  mud(
    key: 'mud',
    label: 'Грязь и мокрый грунт',
    hint: 'Размокший грунт, грязь, насыщенная почва',
    targetSurface: SurfaceType.mud,
  ),
  sand(
    key: 'sand',
    label: 'Песок',
    hint: 'Песчаные участки и дюны',
    targetSurface: SurfaceType.sand,
  ),
  snow(
    key: 'snow',
    label: 'Снег и лёд',
    hint: 'Укатанный снег, наст, зимняя трасса',
    targetSurface: SurfaceType.snowPacked,
  ),
  mountains(
    key: 'mountains',
    label: 'Горы и большие перепады',
    hint: 'Проверка GAP: коэффициент не меняется',
    targetSurface: null,
    applicable: false,
  );

  const CalibrationScenario({
    required this.key,
    required this.label,
    required this.hint,
    required this.targetSurface,
    this.applicable = true,
  });

  final String key;
  final String label;
  final String hint;
  final SurfaceType? targetSurface;

  /// Можно ли применять результат к профилю.
  final bool applicable;

  /// Подменяет тип покрытия с учётом сценария.
  ///
  /// Сценарий «грязь» переводит грунтовые классы в грязь: OSM и растр
  /// описывают поверхность, но не обязательно её состояние. Сценарий
  /// «сухой грунт» наоборот не даёт случайной грязи испортить оценку.
  SurfaceType adjustType(SurfaceType type) {
    if (this == CalibrationScenario.mud &&
        (type == SurfaceType.dirt ||
            type == SurfaceType.ground ||
            type == SurfaceType.compacted)) {
      return SurfaceType.mud;
    }
    if (this == CalibrationScenario.dirtDry && type == SurfaceType.mud) {
      return SurfaceType.dirt;
    }
    return type;
  }

  static CalibrationScenario? fromKey(String key) {
    for (final scenario in values) {
      if (scenario.key == key) return scenario;
    }
    return null;
  }
}

/// Множитель обуви, на который делится темп трека при загрузке (§4).
///
/// Влажность берётся из сценария, а не из погоды: сценарий «грязь» уже
/// задаёт насыщенный грунт. Благодаря этому множитель можно пересчитать и
/// при смене обуви в сохранённом треке — сырые точки для этого не нужны.
double calibrationShoeFactor({
  required ShoeKind? shoe,
  required CalibrationScenario scenario,
  required SurfaceType surface,
  required FactorProfile profile,
}) {
  if (shoe == null) return 1.0;
  return shoeFactor(
    shoe: shoe,
    surface: surface,
    wetness: scenario == CalibrationScenario.mud
        ? Wetness.saturated
        : Wetness.dry,
    profile: profile,
  );
}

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

/// Итог одного загруженного трека. Сырые точки не храним: для расчёта
/// достаточно агрегатов по покрытиям.
class CalibrationTrack {
  const CalibrationTrack({
    required this.id,
    required this.name,
    required this.scenario,
    required this.totalKm,
    required this.movingKm,
    required this.ascentM,
    required this.flatPaceSecPerKm,
    required this.classifiedShare,
    this.timedPaceSecPerKm,
    this.movingSec,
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
  });

  final String id;
  final String name;
  final CalibrationScenario scenario;
  final double totalKm;
  final double movingKm;
  final double ascentM;
  final double flatPaceSecPerKm;

  /// Фактический темп по интервалам с корректным временем, без GAP и без
  /// приведения к трейловым кроссовкам. Нужен для карточки: ровный темп
  /// может быть заметно быстрее, если трек записан в дорожных кроссовках.
  /// `null` — старая сводка, где это поле не сохранялось.
  final double? timedPaceSecPerKm;

  /// Ходовое время по интервалам, попавшим в расчёт темпа, сек.
  /// `null` — старая сводка без этого поля.
  final double? movingSec;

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
        scenario: scenario,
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
      scenario: scenario,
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

  bool get hasAutoSurface => classifiedShare > 0.05;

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
        scenario: scenario,
        surface: entry.key,
        profile: profile,
      );
      final after = calibrationShoeFactor(
        shoe: next,
        scenario: scenario,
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
      final surface = scenario.targetSurface ?? SurfaceType.dirt;
      final before = calibrationShoeFactor(
        shoe: shoe,
        scenario: scenario,
        surface: surface,
        profile: profile,
      );
      final after = calibrationShoeFactor(
        shoe: next,
        scenario: scenario,
        surface: surface,
        profile: profile,
      );
      pace = flatPaceSecPerKm * after / before;
    }

    return CalibrationTrack(
      id: id,
      name: name,
      scenario: scenario,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: pace,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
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
    );
  }

  /// Копия трека с другим флагом участия в личной модели.
  CalibrationTrack withModelEnabled(bool enabled) {
    if (enabled == modelEnabled) return this;
    return CalibrationTrack(
      id: id,
      name: name,
      scenario: scenario,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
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
    );
  }

  /// Копия трека с флагом DNF. DNF не входит в модель финишного времени.
  CalibrationTrack withDnf(bool dnf) {
    if (dnf == isDnf) return this;
    return CalibrationTrack(
      id: id,
      name: name,
      scenario: scenario,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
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
      scenario: scenario,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      modelAscentM: modelAscentM,
      flatPaceSecPerKm: flatPaceSecPerKm,
      classifiedShare: classifiedShare,
      timedPaceSecPerKm: timedPaceSecPerKm,
      movingSec: movingSec,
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
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'scenario': scenario.key,
    'totalKm': totalKm,
    'movingKm': movingKm,
    'ascentM': ascentM,
    if (modelAscentM != null) 'modelAscent': modelAscentM,
    'flatPace': flatPaceSecPerKm,
    if (timedPaceSecPerKm != null) 'timedPace': timedPaceSecPerKm,
    if (movingSec != null) 'movingSec': movingSec,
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
  };

  static CalibrationTrack? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final scenario = raw['scenario'];
    if (id is! String || name is! String || scenario is! String) return null;
    final parsedScenario = CalibrationScenario.fromKey(scenario);
    if (parsedScenario == null) return null;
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
    final createdMs = _double(raw['createdMs']);
    return CalibrationTrack(
      id: id,
      name: name,
      scenario: parsedScenario,
      totalKm: totalKm,
      movingKm: movingKm,
      ascentM: ascentM,
      modelAscentM: _nonNegative(raw['modelAscent']),
      flatPaceSecPerKm: flatPace,
      classifiedShare: _double(raw['classified']) ?? 0,
      timedPaceSecPerKm: _positive(raw['timedPace']),
      movingSec: _positive(raw['movingSec']),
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
/// [surfaceRuns] — участки OSM/растра в метрах от старта. Если их нет или
/// они не покрывают участок, используется покрытие сценария.
CalibrationBuildResult buildCalibrationTrack({
  required String id,
  required String name,
  required CalibrationScenario scenario,
  required ParsedTrack parsed,
  List<SurfaceRun> surfaceRuns = const [],
  DateTime? createdAt,
  String? city,
  String? region,
  WeatherSummary? weather,
  ShoeKind? shoe,
  FactorProfile? profile,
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
  var movingM = 0.0;
  var timedM = 0.0;
  var timedSec = 0.0;
  var movingSec = 0.0;
  var gapM = 0.0;
  var flatSec = 0.0;
  var classifiedM = 0.0;

  for (var i = 1; i < track.length; i++) {
    if (segments.contains(i)) continue;
    final dt = track.timesSec[i] - track.timesSec[i - 1];
    final d = parsed.metrics.cumDist2d[i] - parsed.metrics.cumDist2d[i - 1];
    if (!dt.isFinite || dt <= 0) {
      gapM += d;
      continue;
    }
    if (dt > calibrationMaxGapSec) {
      // Координаты между точками разошлись, но времени на этот путь нет:
      // это пауза или переезд. В темп не берём, но запоминаем, чтобы
      // предупредить о неполном треке.
      gapM += d;
      continue;
    }
    if (d / dt > calibrationMaxSpeedMps) {
      // GPS-телепорт: расстояние есть, но бежать с такой скоростью нельзя.
      // Не даём скачку раздуть дистанцию и занизить темп.
      gapM += d;
      continue;
    }

    // Дистанцию для карточки считаем только по интервалам с корректным
    // временем. Иначе сегмент без времени раздувает «всего км», хотя в
    // прогноз он не попадает.
    timedM += d;
    timedSec += dt;
    if (d < calibrationMinIntervalM) continue;

    final grade = track.hasElevation
        ? (track.eles[i] - track.eles[i - 1]) / d
        : 0.0;
    final gap = gapFactor(grade);
    // Медленный шаг в гору — это движение, а не остановка. Порог проверяем
    // по эквивалентной ровной скорости; спуск и равнину не смягчаем, иначе
    // в ходовое время попадёт GPS-дрейф на месте.
    final movingSpeed = d / dt * math.max(1.0, gap);
    if (movingSpeed < calibrationMinSpeedMps) continue;

    final middle =
        (parsed.metrics.cumDist2d[i - 1] + parsed.metrics.cumDist2d[i]) / 2;

    final run = _runAt(surfaceRuns, middle);
    var type = run?.type ?? scenario.targetSurface ?? SurfaceType.dirt;
    if (run != null) classifiedM += d;
    type = scenario.adjustType(type);

    // Приводим темп к эталону — трейловым кроссовкам: разница обуви не
    // должна попасть в коэффициент покрытия (§4 документации).
    final shoeDivisor = calibrationShoeFactor(
      shoe: shoe,
      scenario: scenario,
      surface: type,
      profile: factors,
    );
    final intervalFlatSec = dt / gap / shoeDivisor;

    // Нормализация погоды: берём готовый множитель окружения из того же
    // расчёта, что и план. Он уже учитывает покрытие, мокрость, болото,
    // снег, урбанизацию, дорожный класс и укатку. Обувь исключаем — она
    // нормализуется отдельно.
    final double? environment;
    if (weather != null &&
        !weather.isNormals &&
        run != null &&
        run.factor.isFinite &&
        run.factor > 0) {
      final runShoe = run.shoeFactor.isFinite && run.shoeFactor > 0
          ? run.shoeFactor
          : 1.0;
      environment = run.factor / runShoe;
    } else {
      environment = null;
    }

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

  return CalibrationBuildResult.track(
    CalibrationTrack(
      id: id,
      name: name,
      scenario: scenario,
      totalKm: timedM / 1000,
      movingKm: movingM / 1000,
      ascentM: parsed.totalAscentM,
      modelAscentM: parsed.modelAscentM,
      flatPaceSecPerKm: flatSec / movingM * 1000,
      classifiedShare: movingM > 0 ? classifiedM / movingM : 0,
      timedPaceSecPerKm: timedM > 0 ? timedSec / timedM * 1000 : null,
      movingSec: movingSec,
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
    scenario: CalibrationScenario.city,
    surface: SurfaceType.asphalt,
    profile: factors,
  );
  final distanceM = distanceKm * 1000;
  return CalibrationBuildResult.track(
    CalibrationTrack(
      id: id,
      name: name,
      scenario: CalibrationScenario.city,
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
    this.scenarioLabel,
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
  final String? scenarioLabel;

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
      scenarioLabel: scenarioLabel,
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
      scenarioLabel: scenarioLabel,
      alternative: CalibrationFactor(
        surface: surface,
        factor: factor,
        method: method,
        trackCount: trackCount,
        distanceKm: distanceKm,
        quality: quality,
        low: low,
        high: high,
        scenarioLabel: scenarioLabel,
      ),
    );
  }

  bool get hasInterval => low != null && high != null;

  bool get applicable =>
      quality != CalibrationQuality.insufficient &&
      factor.isFinite &&
      factor > 0;
}

/// Проверка GAP по горным трекам: коэффициент не применяется.
class CalibrationCheck {
  const CalibrationCheck({
    required this.label,
    required this.ratio,
    required this.trackCount,
    required this.distanceKm,
    this.low,
    this.high,
  });

  final String label;
  final double ratio;
  final int trackCount;
  final double distanceKm;
  final double? low;
  final double? high;
}

/// Итог калибровки.
class CalibrationReport {
  const CalibrationReport({
    required this.factors,
    required this.checks,
    this.warning,
  });

  final List<CalibrationFactor> factors;
  final List<CalibrationCheck> checks;
  final String? warning;

  bool get isEmpty => factors.isEmpty && checks.isEmpty;
}

/// Регрессия и сравнение с городским эталоном.
class CalibrationEngine {
  CalibrationEngine._();

  static CalibrationReport fit(
    List<CalibrationTrack> allTracks, {
    int bootstrap = 300,
  }) {
    final tracks = allTracks
        .where(
          (track) =>
              !track.referenceOnly &&
              track.movingKm * 1000 >= calibrationMinTrackM,
        )
        .toList();
    final city = tracks
        .where((track) => track.scenario == CalibrationScenario.city)
        .toList();
    if (city.isEmpty) {
      return const CalibrationReport(
        factors: [],
        checks: [],
        warning:
            'Добавьте хотя бы один городской трек: он задаёт точку отсчёта.',
      );
    }

    final within = _fitWithinTrack(tracks, bootstrap);
    final baseline = _fitBaseline(tracks, city, bootstrap);
    final withinBySurface = <SurfaceType, CalibrationFactor>{
      for (final factor in within) factor.surface: factor,
    };
    final bySurface = <SurfaceType, CalibrationFactor>{};
    // Асфальтовый эталон — единственная основная опора. Внутритрековая
    // оценка показывается только рядом с ней, как проверка.
    for (final factor in baseline) {
      final alternative = withinBySurface[factor.surface];
      var chosen = alternative == null
          ? factor
          : factor.withAlternative(alternative);
      // Грубое сравнение с городом на 1–2 треках не должно перебивать
      // внутритрековую оценку, если та опирается на заметно больше данных.
      if (alternative != null &&
          factor.quality == CalibrationQuality.rough &&
          alternative.quality != CalibrationQuality.insufficient &&
          alternative.trackCount > factor.trackCount &&
          alternative.distanceKm > factor.distanceKm) {
        chosen = chosen.withSwappedAlternative();
      }
      bySurface[factor.surface] = chosen;
    }
    final factors = bySurface.values.toList()
      ..sort((a, b) => a.surface.index.compareTo(b.surface.index));

    final checks = _mountainChecks(tracks, city, bootstrap);
    return CalibrationReport(
      factors: factors,
      checks: checks,
      warning: factors.isEmpty && checks.isEmpty
          ? 'Пока нет данных для коэффициентов: добавьте треки в разделы.'
          : null,
    );
  }

  static List<CalibrationFactor> _fitWithinTrack(
    List<CalibrationTrack> tracks,
    int bootstrap,
  ) {
    final candidates = <SurfaceType>{};
    final totalDistance = <SurfaceType, double>{};
    final trackCounts = <SurfaceType, int>{};
    for (final track in tracks) {
      for (final entry in track.classes.entries) {
        totalDistance[entry.key] =
            (totalDistance[entry.key] ?? 0) + entry.value.distanceM;
        if (entry.value.distanceM >= calibrationMinClassM) {
          candidates.add(entry.key);
          trackCounts[entry.key] = (trackCounts[entry.key] ?? 0) + 1;
        }
      }
    }
    candidates.removeWhere(
      (type) => (totalDistance[type] ?? 0) < calibrationMinClassTotalM,
    );
    if (!candidates.contains(SurfaceType.asphalt)) return const [];

    // Класс оценивается внутри трека, только если он связан с асфальтом
    // через треки, где встречаются оба покрытия. Иначе свободные члены
    // треков поглотят весь эффект.
    final dsu = _Dsu(SurfaceType.values.length);
    for (final track in tracks) {
      final present = [
        for (final entry in track.classes.entries)
          if (entry.value.distanceM >= calibrationMinClassM &&
              candidates.contains(entry.key))
            entry.key,
      ];
      for (var i = 1; i < present.length; i++) {
        dsu.union(present[0].index, present[i].index);
      }
    }
    final asphaltRoot = dsu.find(SurfaceType.asphalt.index);
    final classes = {
      for (final type in candidates)
        if (dsu.find(type.index) == asphaltRoot) type,
    };
    if (classes.length < 2) return const [];

    final observations = _observations(tracks, classes);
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
      final active = _classesInObservations(_observations(resampled, classes));
      if (!active.contains(SurfaceType.asphalt)) continue;
      final obs = _observations(resampled, active);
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
      final enoughTracks = (trackCounts[type] ?? 0) >= 2;
      final low = enoughTracks && values.length >= 30
          ? _percentile(values, 0.025)
          : null;
      final high = enoughTracks && values.length >= 30
          ? _percentile(values, 0.975)
          : null;
      final width = low != null && high != null ? high - low : 1.0;
      final km = (totalDistance[type] ?? 0) / 1000;
      final count = trackCounts[type] ?? 0;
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

  static List<CalibrationFactor> _fitBaseline(
    List<CalibrationTrack> tracks,
    List<CalibrationTrack> city,
    int bootstrap,
  ) {
    final reference = _meanLogPace(city, SurfaceType.asphalt);
    if (reference == null) return const [];

    final result = <CalibrationFactor>[];
    for (final scenario in CalibrationScenario.values) {
      if (scenario == CalibrationScenario.city ||
          !scenario.applicable ||
          scenario.targetSurface == null) {
        continue;
      }
      final group = tracks
          .where((track) => track.scenario == scenario)
          .toList();
      if (group.isEmpty) continue;
      final target = scenario.targetSurface!;
      final groupMean = _meanLogPace(group, target);
      if (groupMean == null) continue;
      final factor = math.exp(groupMean - reference);
      if (!factor.isFinite || factor <= 0) continue;

      final values = <double>[];
      final rng = math.Random(11);
      for (var b = 0; b < bootstrap; b++) {
        final groupSample = _resample(group, rng);
        final citySample = _resample(city, rng);
        final groupValue = _meanLogPace(groupSample, target);
        final cityValue = _meanLogPace(citySample, SurfaceType.asphalt);
        if (groupValue == null || cityValue == null) continue;
        values.add(math.exp(groupValue - cityValue));
      }
      final low = group.length >= 2 && city.length >= 2 && values.length >= 30
          ? _percentile(values, 0.025)
          : null;
      final high = group.length >= 2 && city.length >= 2 && values.length >= 30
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
          scenarioLabel: scenario.label,
        ),
      );
    }
    return result;
  }

  /// Длина целевого класса в группе: именно она участвует в среднем.
  static double _classDistanceKm(
    List<CalibrationTrack> tracks,
    SurfaceType target,
  ) {
    var distanceM = 0.0;
    for (final track in tracks) {
      if (track.classes.isEmpty) {
        distanceM += track.movingKm * 1000;
      } else {
        distanceM += track.classes[target]?.distanceM ?? 0;
      }
    }
    return distanceM / 1000;
  }

  static List<CalibrationCheck> _mountainChecks(
    List<CalibrationTrack> tracks,
    List<CalibrationTrack> city,
    int bootstrap,
  ) {
    final group = tracks
        .where((track) => track.scenario == CalibrationScenario.mountains)
        .toList();
    if (group.isEmpty) return const [];
    final groupMean = _meanLogPace(group, null);
    final reference = _meanLogPace(city, SurfaceType.asphalt);
    if (groupMean == null || reference == null) return const [];
    final ratio = math.exp(groupMean - reference);
    if (!ratio.isFinite || ratio <= 0) return const [];

    final values = <double>[];
    final rng = math.Random(13);
    for (var b = 0; b < bootstrap; b++) {
      final groupSample = _resample(group, rng);
      final citySample = _resample(city, rng);
      final groupValue = _meanLogPace(groupSample, null);
      final cityValue = _meanLogPace(citySample, SurfaceType.asphalt);
      if (groupValue == null || cityValue == null) continue;
      values.add(math.exp(groupValue - cityValue));
    }
    return [
      CalibrationCheck(
        label: CalibrationScenario.mountains.label,
        ratio: ratio,
        low: group.length >= 2 && city.length >= 2 && values.length >= 30
            ? _percentile(values, 0.025)
            : null,
        high: group.length >= 2 && city.length >= 2 && values.length >= 30
            ? _percentile(values, 0.975)
            : null,
        trackCount: group.length,
        distanceKm: group.fold<double>(0, (sum, track) => sum + track.movingKm),
      ),
    ];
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
  ) {
    final result = <_Observation>[];
    for (var trackIndex = 0; trackIndex < tracks.length; trackIndex++) {
      final track = tracks[trackIndex];
      for (final type in classes) {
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
