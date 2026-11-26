import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/time_math.dart';
import 'pace_calculations.dart';

/// Как считать воду и питание: по времени или по расстоянию.
enum NutritionBasis { time, distance }

/// Что считаем: рекомендацию к потреблению или расход по весу.
enum NutritionMode { recommendation, expenditure }

/// В каких единицах показывать ряд «Еда».
enum NutritionDisplay { calories, gels, carbs }

/// Условия одного сегмента, влияющие на нормы.
///
/// Поля необязательные: если погоды или высот нет, поправка не применяется.
class NutritionSegmentConditions {
  const NutritionSegmentConditions({
    this.temperatureC,
    this.humidityPct,
    this.ascentM = 0,
    this.elevationM,
  });

  final double? temperatureC;
  final double? humidityPct;
  final double ascentM;
  final double? elevationM;
}

/// Настройки расчёта воды и питания. Глобальные для приложения.
class NutritionSettings {
  const NutritionSettings({
    this.basis = NutritionBasis.time,
    this.mode = NutritionMode.recommendation,
    this.display = NutritionDisplay.carbs,
    this.waterPerHour = 600,
    this.carbsPerHour = 75,
    this.waterPerKm = 75,
    this.carbsPerKm = 9,
    this.weightKg = 70,
    this.waterPerKgHour = 8,
    this.waterPerKgKm = 0.9,
    this.kcalPerKgKm = 1,
    this.ascentKmPer100m = 1,
    this.carbsShare = 0.4,
    this.gelCarbs = 25,
    this.gelKcal = 100,
    this.waterHeatPctPerC = 3,
    this.foodHeatPctPerC = 1,
    this.waterColdPctPerC = -2,
    this.foodColdPctPerC = 2,
    this.waterHumidityPctPer10 = 5,
    this.foodHumidityPctPer10 = 0,
    this.waterAscentPctPer100m = 3,
    this.foodAscentPctPer100m = 5,
    this.waterAltitudePctPer1000m = 5,
    this.foodAltitudePctPer1000m = 2,
  });

  static const NutritionSettings defaults = NutritionSettings();

  final NutritionBasis basis;
  final NutritionMode mode;
  final NutritionDisplay display;

  /// Нормы рекомендации.
  final double waterPerHour;
  final double carbsPerHour;
  final double waterPerKm;
  final double carbsPerKm;

  /// Расход по весу.
  final double weightKg;
  final double waterPerKgHour;
  final double waterPerKgKm;
  final double kcalPerKgKm;

  /// Эквивалент набора: сколько плоских километров даёт 100 м подъёма.
  final double ascentKmPer100m;

  /// Доля энерготрат, которую закрывают углеводы.
  final double carbsShare;

  /// Параметры «расчётного» геля.
  final double gelCarbs;
  final double gelKcal;

  /// Поправки на условия. Проценты на единицу условия.
  final double waterHeatPctPerC;
  final double foodHeatPctPerC;
  final double waterColdPctPerC;
  final double foodColdPctPerC;
  final double waterHumidityPctPer10;
  final double foodHumidityPctPer10;
  final double waterAscentPctPer100m;
  final double foodAscentPctPer100m;
  final double waterAltitudePctPer1000m;
  final double foodAltitudePctPer1000m;

  NutritionSettings copyWith({
    NutritionBasis? basis,
    NutritionMode? mode,
    NutritionDisplay? display,
    double? waterPerHour,
    double? carbsPerHour,
    double? waterPerKm,
    double? carbsPerKm,
    double? weightKg,
    double? waterPerKgHour,
    double? waterPerKgKm,
    double? kcalPerKgKm,
    double? ascentKmPer100m,
    double? carbsShare,
    double? gelCarbs,
    double? gelKcal,
    double? waterHeatPctPerC,
    double? foodHeatPctPerC,
    double? waterColdPctPerC,
    double? foodColdPctPerC,
    double? waterHumidityPctPer10,
    double? foodHumidityPctPer10,
    double? waterAscentPctPer100m,
    double? foodAscentPctPer100m,
    double? waterAltitudePctPer1000m,
    double? foodAltitudePctPer1000m,
  }) {
    return NutritionSettings(
      basis: basis ?? this.basis,
      mode: mode ?? this.mode,
      display: display ?? this.display,
      waterPerHour: waterPerHour ?? this.waterPerHour,
      carbsPerHour: carbsPerHour ?? this.carbsPerHour,
      waterPerKm: waterPerKm ?? this.waterPerKm,
      carbsPerKm: carbsPerKm ?? this.carbsPerKm,
      weightKg: weightKg ?? this.weightKg,
      waterPerKgHour: waterPerKgHour ?? this.waterPerKgHour,
      waterPerKgKm: waterPerKgKm ?? this.waterPerKgKm,
      kcalPerKgKm: kcalPerKgKm ?? this.kcalPerKgKm,
      ascentKmPer100m: ascentKmPer100m ?? this.ascentKmPer100m,
      carbsShare: carbsShare ?? this.carbsShare,
      gelCarbs: gelCarbs ?? this.gelCarbs,
      gelKcal: gelKcal ?? this.gelKcal,
      waterHeatPctPerC: waterHeatPctPerC ?? this.waterHeatPctPerC,
      foodHeatPctPerC: foodHeatPctPerC ?? this.foodHeatPctPerC,
      waterColdPctPerC: waterColdPctPerC ?? this.waterColdPctPerC,
      foodColdPctPerC: foodColdPctPerC ?? this.foodColdPctPerC,
      waterHumidityPctPer10:
          waterHumidityPctPer10 ?? this.waterHumidityPctPer10,
      foodHumidityPctPer10: foodHumidityPctPer10 ?? this.foodHumidityPctPer10,
      waterAscentPctPer100m:
          waterAscentPctPer100m ?? this.waterAscentPctPer100m,
      foodAscentPctPer100m: foodAscentPctPer100m ?? this.foodAscentPctPer100m,
      waterAltitudePctPer1000m:
          waterAltitudePctPer1000m ?? this.waterAltitudePctPer1000m,
      foodAltitudePctPer1000m:
          foodAltitudePctPer1000m ?? this.foodAltitudePctPer1000m,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'basis': basis.name,
      'mode': mode.name,
      'display': display.name,
      'waterPerHour': waterPerHour,
      'carbsPerHour': carbsPerHour,
      'waterPerKm': waterPerKm,
      'carbsPerKm': carbsPerKm,
      'weightKg': weightKg,
      'waterPerKgHour': waterPerKgHour,
      'waterPerKgKm': waterPerKgKm,
      'kcalPerKgKm': kcalPerKgKm,
      'ascentKmPer100m': ascentKmPer100m,
      'carbsShare': carbsShare,
      'gelCarbs': gelCarbs,
      'gelKcal': gelKcal,
      'waterHeatPctPerC': waterHeatPctPerC,
      'foodHeatPctPerC': foodHeatPctPerC,
      'waterColdPctPerC': waterColdPctPerC,
      'foodColdPctPerC': foodColdPctPerC,
      'waterHumidityPctPer10': waterHumidityPctPer10,
      'foodHumidityPctPer10': foodHumidityPctPer10,
      'waterAscentPctPer100m': waterAscentPctPer100m,
      'foodAscentPctPer100m': foodAscentPctPer100m,
      'waterAltitudePctPer1000m': waterAltitudePctPer1000m,
      'foodAltitudePctPer1000m': foodAltitudePctPer1000m,
    };
  }

  /// Читает настройки, подставляя значения по умолчанию вместо повреждённых.
  static NutritionSettings tryFromJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return defaults;
    const d = NutritionSettings.defaults;
    return NutritionSettings(
      basis: _enumByName(NutritionBasis.values, raw['basis'], d.basis),
      mode: _enumByName(NutritionMode.values, raw['mode'], d.mode),
      display: _enumByName(NutritionDisplay.values, raw['display'], d.display),
      waterPerHour: _double(raw['waterPerHour'], d.waterPerHour),
      carbsPerHour: _double(raw['carbsPerHour'], d.carbsPerHour),
      waterPerKm: _double(raw['waterPerKm'], d.waterPerKm),
      carbsPerKm: _double(raw['carbsPerKm'], d.carbsPerKm),
      weightKg: _double(raw['weightKg'], d.weightKg),
      waterPerKgHour: _double(raw['waterPerKgHour'], d.waterPerKgHour),
      waterPerKgKm: _double(raw['waterPerKgKm'], d.waterPerKgKm),
      kcalPerKgKm: _double(raw['kcalPerKgKm'], d.kcalPerKgKm),
      ascentKmPer100m: _double(raw['ascentKmPer100m'], d.ascentKmPer100m),
      carbsShare: _double(raw['carbsShare'], d.carbsShare),
      gelCarbs: _double(raw['gelCarbs'], d.gelCarbs),
      gelKcal: _double(raw['gelKcal'], d.gelKcal),
      waterHeatPctPerC: _double(raw['waterHeatPctPerC'], d.waterHeatPctPerC),
      foodHeatPctPerC: _double(raw['foodHeatPctPerC'], d.foodHeatPctPerC),
      waterColdPctPerC: _double(raw['waterColdPctPerC'], d.waterColdPctPerC),
      foodColdPctPerC: _double(raw['foodColdPctPerC'], d.foodColdPctPerC),
      waterHumidityPctPer10: _double(
        raw['waterHumidityPctPer10'],
        d.waterHumidityPctPer10,
      ),
      foodHumidityPctPer10: _double(
        raw['foodHumidityPctPer10'],
        d.foodHumidityPctPer10,
      ),
      waterAscentPctPer100m: _double(
        raw['waterAscentPctPer100m'],
        d.waterAscentPctPer100m,
      ),
      foodAscentPctPer100m: _double(
        raw['foodAscentPctPer100m'],
        d.foodAscentPctPer100m,
      ),
      waterAltitudePctPer1000m: _double(
        raw['waterAltitudePctPer1000m'],
        d.waterAltitudePctPer1000m,
      ),
      foodAltitudePctPer1000m: _double(
        raw['foodAltitudePctPer1000m'],
        d.foodAltitudePctPer1000m,
      ),
    );
  }

  static double _double(dynamic value, double fallback) {
    final parsed = value is num ? value.toDouble() : null;
    return parsed == null || !parsed.isFinite ? fallback : parsed;
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    dynamic raw,
    T fallback,
  ) {
    if (raw is String) {
      for (final value in values) {
        if (value.name == raw) return value;
      }
    }
    return fallback;
  }
}

/// Сохранение глобальных настроек питания.
class NutritionSettingsStore {
  static const String storageKey = 'pace_nutrition_v1';

  Future<NutritionSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return NutritionSettings.defaults;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return NutritionSettings.defaults;
      return NutritionSettings.tryFromJson(decoded);
    } catch (_) {
      return NutritionSettings.defaults;
    }
  }

  Future<void> save(NutritionSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(settings.toJson()));
  }
}

/// Значения одного сегмента без округления.
class NutritionSegment {
  const NutritionSegment({
    required this.hours,
    required this.km,
    required this.waterMl,
    required this.carbsG,
    required this.calories,
    required this.gels,
  });

  final double hours;
  final double km;
  final double waterMl;
  final double carbsG;
  final double calories;
  final double gels;
}

/// Готовые строки для таблицы: индекс 0 — итог, дальше сегменты.
class NutritionRows {
  const NutritionRows({
    required this.available,
    required this.water,
    required this.food,
  });

  final bool available;
  final List<String?> water;
  final List<String?> food;

  static NutritionRows empty(int columns) {
    final count = math.max(0, columns);
    return NutritionRows(
      available: false,
      water: List<String?>.filled(count, null),
      food: List<String?>.filled(count, null),
    );
  }
}

/// Итог расчёта: сегменты и подготовленные строки.
class NutritionResult {
  const NutritionResult({
    required this.available,
    required this.segments,
    required this.rows,
  });

  final bool available;

  /// Индекс 0 — старт с нулевыми значениями.
  final List<NutritionSegment> segments;
  final NutritionRows rows;

  static NutritionResult empty(int columns) {
    final count = math.max(0, columns);
    return NutritionResult(
      available: false,
      segments: List<NutritionSegment>.generate(
        count,
        (_) => const NutritionSegment(
          hours: 0,
          km: 0,
          waterMl: 0,
          carbsG: 0,
          calories: 0,
          gels: 0,
        ),
      ),
      rows: NutritionRows.empty(count),
    );
  }
}

/// Чистый расчёт воды и питания Ultra.
class NutritionCalculator {
  NutritionCalculator._();

  /// Считает значения только при полностью заполненном плане и расстояниях.
  static NutritionResult compute({
    required NutritionSettings settings,
    required List<String> planTimes,
    required List<String> distances,
    required int columns,
    List<NutritionSegmentConditions> conditions = const [],
  }) {
    if (columns < 2 ||
        planTimes.length < columns ||
        distances.length < columns) {
      return NutritionResult.empty(columns);
    }

    final elapsed = PaceTableCalculator.elapsedByColumn(
      planTimes,
      columns: columns,
    );
    final distanceValues = <double>[];
    for (var index = 0; index < columns; index++) {
      if (PaceTableCalculator.parseTime(planTimes[index]) == null) {
        return NutritionResult.empty(columns);
      }
      final distance = parseDecimal(distances[index]);
      if (distance == null) return NutritionResult.empty(columns);
      if (index > 0 && distance < distanceValues[index - 1]) {
        return NutritionResult.empty(columns);
      }
      distanceValues.add(distance);
    }
    if (elapsed.any((value) => value == null)) {
      return NutritionResult.empty(columns);
    }

    final segments = <NutritionSegment>[
      const NutritionSegment(
        hours: 0,
        km: 0,
        waterMl: 0,
        carbsG: 0,
        calories: 0,
        gels: 0,
      ),
    ];
    var totalWater = 0.0;
    var totalCarbs = 0.0;
    var totalCalories = 0.0;
    var totalGels = 0.0;

    for (var index = 1; index < columns; index++) {
      final hours = (elapsed[index]! - elapsed[index - 1]!) / 60.0;
      final km = distanceValues[index] - distanceValues[index - 1];
      final segmentConditions = index < conditions.length
          ? conditions[index]
          : const NutritionSegmentConditions();
      final segment = _computeSegment(settings, hours, km, segmentConditions);
      segments.add(segment);
      totalWater += segment.waterMl;
      totalCarbs += segment.carbsG;
      totalCalories += segment.calories;
      totalGels += segment.gels;
    }

    final water = List<String?>.filled(columns, null);
    final food = List<String?>.filled(columns, null);
    water[0] = formatWater(totalWater);
    food[0] = formatFood(
      display: settings.display,
      carbsG: totalCarbs,
      calories: totalCalories,
      gels: totalGels,
    );
    for (var index = 1; index < columns; index++) {
      final segment = segments[index];
      water[index] = formatWater(segment.waterMl);
      food[index] = formatFood(
        display: settings.display,
        carbsG: segment.carbsG,
        calories: segment.calories,
        gels: segment.gels,
      );
    }

    return NutritionResult(
      available: true,
      segments: List<NutritionSegment>.unmodifiable(segments),
      rows: NutritionRows(
        available: true,
        water: List<String?>.unmodifiable(water),
        food: List<String?>.unmodifiable(food),
      ),
    );
  }

  static NutritionSegment _computeSegment(
    NutritionSettings settings,
    double hours,
    double km,
    NutritionSegmentConditions conditions,
  ) {
    final useDistance = settings.basis == NutritionBasis.distance;
    final waterBase = settings.mode == NutritionMode.recommendation
        ? (useDistance
              ? settings.waterPerKm * km
              : settings.waterPerHour * hours)
        : (useDistance
              ? settings.weightKg * settings.waterPerKgKm * km
              : settings.weightKg * settings.waterPerKgHour * hours);
    final waterFactor = _waterFactor(settings, conditions, useDistance);

    final double carbs;
    final double calories;
    final double gels;
    if (settings.mode == NutritionMode.recommendation) {
      final baseCarbs = useDistance
          ? settings.carbsPerKm * km
          : settings.carbsPerHour * hours;
      final foodFactor = _foodFactor(
        settings,
        conditions,
        useDistance: useDistance,
      );
      carbs = baseCarbs * foodFactor;
      calories = carbs * 4;
      gels = _gelsFor(settings, carbs, calories);
    } else {
      final equivalentKm =
          km + (conditions.ascentM / 100) * settings.ascentKmPer100m;
      final energy =
          settings.weightKg *
          settings.kcalPerKgKm *
          math.max(0, equivalentKm) *
          _foodFactor(settings, conditions, useDistance: false);
      calories = energy;
      carbs = energy * settings.carbsShare / 4;
      gels = _gelsFor(settings, carbs, calories);
    }

    return NutritionSegment(
      hours: hours,
      km: km,
      waterMl: math.max(0, waterBase * waterFactor),
      carbsG: math.max(0, carbs),
      calories: math.max(0, calories),
      gels: math.max(0, gels),
    );
  }

  static double _gelsFor(
    NutritionSettings settings,
    double carbs,
    double calories,
  ) {
    if (settings.gelCarbs > 0) return carbs / settings.gelCarbs;
    if (settings.gelKcal > 0) return calories / settings.gelKcal;
    return 0;
  }

  static double _waterFactor(
    NutritionSettings settings,
    NutritionSegmentConditions conditions,
    bool useDistance,
  ) {
    var factor = 1 + _heat(conditions.temperatureC, settings.waterHeatPctPerC);
    factor += _cold(conditions.temperatureC, settings.waterColdPctPerC);
    factor += _humidity(conditions.humidityPct, settings.waterHumidityPctPer10);
    factor += _altitude(
      conditions.elevationM,
      settings.waterAltitudePctPer1000m,
    );
    if (useDistance) {
      factor += _ascent(conditions.ascentM, settings.waterAscentPctPer100m);
    }
    return factor.clamp(0.2, 3.0);
  }

  static double _foodFactor(
    NutritionSettings settings,
    NutritionSegmentConditions conditions, {
    required bool useDistance,
  }) {
    var factor = 1 + _heat(conditions.temperatureC, settings.foodHeatPctPerC);
    factor += _cold(conditions.temperatureC, settings.foodColdPctPerC);
    factor += _humidity(conditions.humidityPct, settings.foodHumidityPctPer10);
    factor += _altitude(
      conditions.elevationM,
      settings.foodAltitudePctPer1000m,
    );
    if (useDistance) {
      factor += _ascent(conditions.ascentM, settings.foodAscentPctPer100m);
    }
    return factor.clamp(0.2, 3.0);
  }

  static double _heat(double? temperatureC, double pctPerC) {
    if (temperatureC == null || temperatureC <= 20) return 0;
    return (temperatureC - 20) * pctPerC / 100;
  }

  static double _cold(double? temperatureC, double pctPerC) {
    if (temperatureC == null || temperatureC >= 5) return 0;
    return (5 - temperatureC) * pctPerC / 100;
  }

  static double _humidity(double? humidityPct, double pctPer10) {
    if (humidityPct == null || humidityPct <= 60) return 0;
    return (humidityPct - 60) / 10 * pctPer10 / 100;
  }

  static double _altitude(double? elevationM, double pctPer1000m) {
    if (elevationM == null || elevationM <= 0) return 0;
    return elevationM / 1000 * pctPer1000m / 100;
  }

  static double _ascent(double ascentM, double pctPer100m) {
    if (ascentM <= 0) return 0;
    return ascentM / 100 * pctPer100m / 100;
  }

  static String formatWater(double milliliters) {
    if (!milliliters.isFinite) return '—';
    if (milliliters < 1000) {
      final ml = (milliliters / 10).round() * 10;
      return '$ml мл';
    }
    final liters = milliliters / 1000;
    final text = liters.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} л';
  }

  static String formatCarbs(double grams) {
    if (!grams.isFinite) return '—';
    return '${grams.round()} г';
  }

  static String formatCalories(double calories) {
    if (!calories.isFinite) return '—';
    return '${(calories / 10).round() * 10} ккал';
  }

  static String formatGels(double gels) {
    if (!gels.isFinite) return '—';
    final rounded = (gels * 10).round() / 10;
    final text = rounded == rounded.roundToDouble()
        ? '${rounded.round()}'
        : rounded.toStringAsFixed(1);
    return '$text ${_gelWord(rounded)}';
  }

  static String formatFood({
    required NutritionDisplay display,
    required double carbsG,
    required double calories,
    required double gels,
  }) {
    return switch (display) {
      NutritionDisplay.calories => formatCalories(calories),
      NutritionDisplay.gels => formatGels(gels),
      NutritionDisplay.carbs => formatCarbs(carbsG),
    };
  }

  static String _gelWord(double value) {
    if (value != value.roundToDouble()) return 'геля';
    final whole = value.round().abs();
    final mod100 = whole % 100;
    final mod10 = whole % 10;
    if (mod100 >= 11 && mod100 <= 14) return 'гелей';
    if (mod10 == 1) return 'гель';
    if (mod10 >= 2 && mod10 <= 4) return 'геля';
    return 'гелей';
  }
}
