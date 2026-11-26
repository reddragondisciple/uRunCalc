import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/pace_nutrition.dart';

void main() {
  group('NutritionCalculator.compute', () {
    test('считает воду и углеводы по времени для полного плана', () {
      final result = NutritionCalculator.compute(
        settings: NutritionSettings.defaults,
        planTimes: const ['0800', '0900', '1100'],
        distances: const ['0.00', '10', '30'],
        columns: 3,
      );

      expect(result.available, isTrue);
      expect(result.rows.water[0], '1.8 л');
      expect(result.rows.food[0], '225 г');
      expect(result.rows.water[1], '600 мл');
      expect(result.rows.food[1], '75 г');
      expect(result.rows.water[2], '1.2 л');
      expect(result.rows.food[2], '150 г');
    });

    test('по расстоянию берёт нормы на километр', () {
      final result = NutritionCalculator.compute(
        settings: NutritionSettings.defaults.copyWith(
          basis: NutritionBasis.distance,
        ),
        planTimes: const ['0800', '0900', '1100'],
        distances: const ['0.00', '10', '30'],
        columns: 3,
      );

      expect(result.rows.water[1], '750 мл');
      expect(result.rows.food[1], '90 г');
      expect(result.rows.water[0], '2.3 л');
      expect(result.rows.food[0], '270 г');
    });

    test('пустой или неполный план не показывает ничего', () {
      final empty = NutritionCalculator.compute(
        settings: NutritionSettings.defaults,
        planTimes: const ['0800', '', ''],
        distances: const ['0.00', '10', '30'],
        columns: 3,
      );
      expect(empty.available, isFalse);
      expect(empty.rows.water, everyElement(isNull));
      expect(empty.rows.food, everyElement(isNull));
    });

    test('неполные расстояния тоже скрывают расчёт', () {
      final result = NutritionCalculator.compute(
        settings: NutritionSettings.defaults,
        planTimes: const ['0800', '0900', '1100'],
        distances: const ['0.00', '', '30'],
        columns: 3,
      );
      expect(result.available, isFalse);
    });

    test('режим расхода считает энергию по весу и углеводную долю', () {
      final settings = NutritionSettings.defaults.copyWith(
        mode: NutritionMode.expenditure,
        weightKg: 70,
        kcalPerKgKm: 1,
        carbsShare: 0.4,
        waterPerKgHour: 8,
      );
      final result = NutritionCalculator.compute(
        settings: settings,
        planTimes: const ['0800', '0900'],
        distances: const ['0.00', '10'],
        columns: 2,
      );

      // 1 час: 70 × 8 = 560 мл; 10 км × 1 ккал/кг/км × 70 = 700 ккал.
      expect(result.rows.water[1], '560 мл');
      final segment = result.segments[1];
      expect(segment.calories, closeTo(700, 1e-9));
      expect(segment.carbsG, closeTo(70, 1e-9));
    });

    test('погодная поправка увеличивает воду в жару', () {
      final result = NutritionCalculator.compute(
        settings: NutritionSettings.defaults,
        planTimes: const ['0800', '0900'],
        distances: const ['0.00', '10'],
        columns: 2,
        conditions: const [
          NutritionSegmentConditions(),
          NutritionSegmentConditions(temperatureC: 30, humidityPct: 60),
        ],
      );

      // 600 мл + 3%/°C на 10 °C выше 20 = 180 мл.
      expect(result.rows.water[1], '780 мл');
    });

    test('формат по умолчанию — углеводы, гели и калории переключаются', () {
      final gels = NutritionCalculator.compute(
        settings: NutritionSettings.defaults.copyWith(
          display: NutritionDisplay.gels,
          gelCarbs: 25,
        ),
        planTimes: const ['0800', '0900'],
        distances: const ['0.00', '10'],
        columns: 2,
      );
      expect(gels.rows.food[1], '3 геля');

      final calories = NutritionCalculator.compute(
        settings: NutritionSettings.defaults.copyWith(
          display: NutritionDisplay.calories,
        ),
        planTimes: const ['0800', '0900'],
        distances: const ['0.00', '10'],
        columns: 2,
      );
      expect(calories.rows.food[1], '300 ккал');
    });
  });

  group('NutritionSettings', () {
    test('JSON переживает сохранение и загрузку', () {
      final settings = NutritionSettings.defaults.copyWith(
        basis: NutritionBasis.distance,
        mode: NutritionMode.expenditure,
        display: NutritionDisplay.gels,
        weightKg: 82.5,
        waterPerKm: 80,
        carbsShare: 0.45,
      );
      final restored = NutritionSettings.tryFromJson(settings.toJson());

      expect(restored.basis, NutritionBasis.distance);
      expect(restored.mode, NutritionMode.expenditure);
      expect(restored.display, NutritionDisplay.gels);
      expect(restored.weightKg, 82.5);
      expect(restored.waterPerKm, 80);
      expect(restored.carbsShare, 0.45);
    });

    test('повреждённые значения заменяются дефолтами', () {
      final restored = NutritionSettings.tryFromJson({
        'basis': 'unknown',
        'waterPerHour': 'x',
        'weightKg': double.nan,
      });
      expect(restored.basis, NutritionBasis.time);
      expect(restored.waterPerHour, NutritionSettings.defaults.waterPerHour);
      expect(restored.weightKg, NutritionSettings.defaults.weightKg);
    });
  });

  group('форматирование', () {
    test('гели склоняются по числу', () {
      expect(NutritionCalculator.formatGels(1), '1 гель');
      expect(NutritionCalculator.formatGels(2), '2 геля');
      expect(NutritionCalculator.formatGels(5), '5 гелей');
      expect(NutritionCalculator.formatGels(1.5), '1.5 геля');
      expect(NutritionCalculator.formatGels(11), '11 гелей');
    });
  });
}
