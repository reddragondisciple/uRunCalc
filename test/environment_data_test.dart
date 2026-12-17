import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/race_time.dart';

void main() {
  group('EnvironmentSettings', () {
    test('defaults: everything off, no start, no shoes', () {
      const settings = EnvironmentSettings.empty;

      expect(settings.surfaceEnabled, isFalse);
      expect(settings.weatherEnabled, isFalse);
      expect(settings.shoesEnabled, isFalse);
      expect(settings.groomedSnow, isFalse);
      expect(settings.weatherSource, WeatherSource.openMeteo);
      expect(settings.startUtc, isNull);
      expect(settings.shoe, isNull);
      expect(settings.anyEnabled, isFalse);
    });

    test('survives a JSON round trip', () {
      final wall = DateTime(2026, 7, 24, 20, 30);
      final settings = EnvironmentSettings(
        surfaceEnabled: true,
        weatherEnabled: true,
        shoesEnabled: true,
        groomedSnow: true,
        weatherSource: WeatherSource.visualCrossing,
        startUtc: DateTime.utc(2026, 7, 24, 19, 3, 33),
        startWallMs: wallClockMs(wall),
        startOffsetMinutes: 180,
        startZoneId: 'Europe/Moscow',
        startZonePointKey: '55.7500,37.6200',
        startOffsetKey: '55.7500,37.6200|2026-07-24',
        shoe: ShoeKind.road,
      );

      final restored = EnvironmentSettings.tryFromJson(settings.toJson());

      expect(restored.surfaceEnabled, isTrue);
      expect(restored.weatherEnabled, isTrue);
      expect(restored.shoesEnabled, isTrue);
      expect(restored.groomedSnow, isTrue);
      expect(restored.weatherSource, WeatherSource.visualCrossing);
      expect(restored.startUtc, DateTime.utc(2026, 7, 24, 19, 3, 33));
      expect(restored.startWallLocal, wall);
      expect(restored.startOffsetMinutes, 180);
      expect(restored.startZoneId, 'Europe/Moscow');
      expect(restored.startZonePointKey, '55.7500,37.6200');
      expect(restored.startOffsetKey, '55.7500,37.6200|2026-07-24');
      expect(restored.shoe, ShoeKind.road);
    });

    test('MET Norway and meteoblue survive a JSON round trip', () {
      for (final source in [WeatherSource.metNorway, WeatherSource.meteoblue]) {
        final settings = EnvironmentSettings(
          weatherSource: source,
          startUtc: DateTime.utc(2026, 7, 24, 19, 3, 33),
        );

        final restored = EnvironmentSettings.tryFromJson(settings.toJson());

        expect(restored.weatherSource, source);
        expect(restored.startUtc, DateTime.utc(2026, 7, 24, 19, 3, 33));
      }
    });

    test('unknown or broken JSON reads as everything off', () {
      expect(EnvironmentSettings.tryFromJson(null).anyEnabled, isFalse);
      expect(EnvironmentSettings.tryFromJson('x').anyEnabled, isFalse);
      expect(
        EnvironmentSettings.tryFromJson({'surfaceEnabled': 'yes'}).anyEnabled,
        isFalse,
      );
      expect(EnvironmentSettings.tryFromJson({'shoe': 'unknown'}).shoe, isNull);
      // Старое имя `minimal` читается как `spikes`.
      expect(
        EnvironmentSettings.tryFromJson({'shoe': 'minimal'}).shoe,
        ShoeKind.spikes,
      );
      expect(
        EnvironmentSettings.tryFromJson({'startUtcMs': 'now'}).startUtc,
        isNull,
      );
      expect(
        EnvironmentSettings.tryFromJson({'weatherSource': 'unknown'})
            .weatherSource,
        WeatherSource.openMeteo,
      );
    });

    test('copyWith changes flags and can clear start and shoes', () {
      final settings = EnvironmentSettings(
        surfaceEnabled: true,
        startUtc: DateTime.utc(2026, 7, 24),
        shoe: ShoeKind.trail,
      );

      final changed = settings.copyWith(
        weatherEnabled: true,
        groomedSnow: true,
        shoe: ShoeKind.spikes,
      );
      expect(changed.surfaceEnabled, isTrue);
      expect(changed.weatherEnabled, isTrue);
      expect(changed.groomedSnow, isTrue);
      expect(changed.shoe, ShoeKind.spikes);
      expect(changed.startUtc, DateTime.utc(2026, 7, 24));

      final cleared = changed.copyWith(clearStart: true, clearShoe: true);
      expect(cleared.startUtc, isNull);
      expect(cleared.shoe, isNull);
      expect(cleared.weatherEnabled, isTrue);
    });
  });

  group('EnvironmentData DNF', () {
    EnvironmentData dataWithOneRun() => const EnvironmentData(
      settings: EnvironmentSettings(surfaceEnabled: true),
      surface: [
        SurfaceRun(
          startM: 0,
          endM: 1000,
          type: SurfaceType.dirt,
          wetness: Wetness.dry,
          confidence: 1,
          factor: 1.5,
        ),
      ],
    );

    test('restores surface factors and the update time', () {
      final data = EnvironmentData(
        settings: const EnvironmentSettings(surfaceEnabled: true),
        surface: const [
          SurfaceRun(
            startM: 0,
            endM: 1000,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
            factor: 1.5,
            surfaceFactor: 1.2,
            heatFactor: 1.1,
            snowFactor: 1.05,
            shoeFactor: 1.15,
            effectiveSnowDepthM: 0.25,
            tempC: -8,
            freshSnowCm: 2,
            crustFactor: 1.1,
          ),
        ],
        updatedAt: DateTime.utc(2026, 7, 24, 19, 3),
      );

      final restored = EnvironmentData.tryFromJson(data.toJson());

      expect(restored, isNotNull);
      expect(restored!.updatedAt, DateTime.utc(2026, 7, 24, 19, 3));
      expect(restored.surface.single.surfaceFactor, 1.2);
      expect(restored.surface.single.heatFactor, 1.1);
      expect(restored.surface.single.snowFactor, 1.05);
      expect(restored.surface.single.shoeFactor, 1.15);
      expect(restored.surface.single.effectiveSnowDepthM, 0.25);
      expect(restored.surface.single.tempC, -8);
      expect(restored.surface.single.freshSnowCm, 2);
      expect(restored.surface.single.crustFactor, 1.1);
    });

    test('inside the covered track returns the run factor', () {
      final data = dataWithOneRun();

      expect(data.factorAt(0), 1.5);
      expect(data.factorAt(500), 1.5);
      expect(data.factorAt(1000), 1.5);
    });

    test('beyond the covered track is 1.00, no extrapolation', () {
      final data = dataWithOneRun();

      expect(data.factorAt(1500), 1.0);
      expect(data.factorBetween(1000, 2000), 1.0);
      expect(data.factorBetween(0, 2000), 1.5);
    });
  });
}
