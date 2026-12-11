import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/pace_catalog.dart';

void main() {
  group('defaults', () {
    test('contain the built-in events and distances', () {
      final events = PaceCatalog.defaults();

      expect(events.map((event) => event.name), [
        'GRUT',
        'Mad Fox Ultra',
        'RWT',
        'UTMB',
      ]);
      expect(events.first.distances.map((distance) => distance.name), [
        'T100',
        'T80',
        'T50',
      ]);
      expect(events[1].distances.map((distance) => distance.name), [
        'VR',
        '50M',
        'K70',
        'K40',
      ]);
      expect(events[2].distances.map((distance) => distance.name), ['MK180']);
      expect(events.last.distances.map((distance) => distance.name), ['177']);
      expect(events.first.distances.first.checkpoints, 6);
      expect(events[1].distances.first.checkpoints, 9);
      expect(events[2].distances.first.checkpoints, 8);
      expect(events.last.distances.first.checkpoints, 12);
    });

    test('fill the known distances with start values', () {
      final events = PaceCatalog.defaults();

      final t100 = events.first.distances.first;
      expect(t100.defaultTimes, isNotEmpty);
      expect(t100.defaultDistances.first, '');
      expect(t100.defaultTimes.first, '0500');

      final vr = events[1].distances.first;
      expect(vr.defaultTimes, isNotEmpty);
      expect(vr.defaultDistances.first, '');
      expect(vr.defaultTimes.first, '1600');

      final mk180 = events[2].distances.first;
      expect(mk180.defaultTimes, [
        '2200',
        '0700',
        '1200',
        '1430',
        '2200',
        '0430',
        '1330',
        '1830',
        '2130',
        '2300',
      ]);
      expect(mk180.defaultDistances, [
        '',
        '36',
        '52',
        '59',
        '83',
        '105',
        '139',
        '152',
        '166',
        '180',
      ]);

      final utmb = events.last.distances.first;
      expect(utmb.defaultTimes, [
        '1745',
        '2200',
        '0000',
        '0200',
        '0515',
        '1000',
        '1315',
        '1815',
        '2230',
        '0230',
        '0800',
        '1115',
        '1445',
        '1630',
      ]);
      expect(utmb.defaultDistances, [
        '',
        '22.8',
        '32.5',
        '41.1',
        '52.2',
        '69.5',
        '83.4',
        '101.7',
        '116.2',
        '130.5',
        '147',
        '158.4',
        '169.8',
        '176.8',
      ]);
    });

    test('return fresh mutable lists on every call', () {
      final first = PaceCatalog.defaults();
      final second = PaceCatalog.defaults();

      first.first.distances.add(PaceDistance('NEW', 3));

      expect(second.first.distances.map((distance) => distance.name), [
        'T100',
        'T80',
        'T50',
      ]);
    });
  });

  group('prepareDistanceDefaults', () {
    test('renames the legacy 100M distance and adds VR defaults', () {
      final events = [
        PaceEvent(PaceCatalog.madFoxEvent, [
          PaceDistance(PaceCatalog.legacyVrDistance, 9),
          PaceDistance('50M', 5),
        ]),
      ];

      PaceCatalog.prepareDistanceDefaults(events);

      expect(events.single.distances.map((distance) => distance.name), [
        PaceCatalog.vrDistance,
        '50M',
      ]);
      expect(events.single.distances.first.defaultTimes, isNotEmpty);
    });

    test('adds defaults to GRUT T100 when they are missing', () {
      final events = [
        PaceEvent('GRUT', [PaceDistance('T100', 6)]),
      ];

      PaceCatalog.prepareDistanceDefaults(events);

      expect(events.single.distances.first.defaultTimes.first, '0500');
      expect(events.single.distances.first.defaultDistances, isNotEmpty);
    });

    test('adds defaults to RWT MK180 when they are missing', () {
      final events = [
        PaceEvent(PaceCatalog.rwtEvent, [
          PaceDistance(PaceCatalog.rwtDistance, 8),
        ]),
      ];

      PaceCatalog.prepareDistanceDefaults(events);

      expect(events.single.distances.first.defaultTimes.first, '2200');
      expect(events.single.distances.first.defaultDistances, contains('180'));
    });

    test('adds defaults to UTMB 177 when they are missing', () {
      final events = [
        PaceEvent(PaceCatalog.utmbEvent, [
          PaceDistance(PaceCatalog.utmbDistance, 12),
        ]),
      ];

      PaceCatalog.prepareDistanceDefaults(events);

      expect(events.single.distances.first.defaultTimes.first, '1745');
      expect(events.single.distances.first.defaultDistances, contains('176.8'));
    });

    test('keeps already loaded defaults untouched', () {
      final events = [
        PaceEvent('GRUT', [
          PaceDistance(
            'T100',
            6,
            defaultTimes: ['0100'],
            defaultDistances: ['', '5'],
          ),
        ]),
      ];

      PaceCatalog.prepareDistanceDefaults(events);

      expect(events.single.distances.first.defaultTimes, ['0100']);
      expect(events.single.distances.first.defaultDistances, ['', '5']);
    });

    test('is idempotent', () {
      final events = PaceCatalog.defaults();

      PaceCatalog.prepareDistanceDefaults(events);
      PaceCatalog.prepareDistanceDefaults(events);

      expect(
        events.first.distances.first.defaultTimes,
        PaceCatalog.defaults().first.distances.first.defaultTimes,
      );
    });
  });

  test('findDistance returns a distance or null', () {
    final events = PaceCatalog.defaults();

    expect(
      PaceCatalog.findDistance(events, 'Mad Fox Ultra', 'VR')?.checkpoints,
      9,
    );
    expect(PaceCatalog.findDistance(events, 'GRUT', 'unknown'), isNull);
    expect(PaceCatalog.findDistance(events, 'unknown', 'T100'), isNull);
  });
}
