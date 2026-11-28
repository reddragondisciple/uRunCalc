import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_matching.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_names.dart';
import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';

void main() {
  group('normalizeCheckpointName', () {
    test('CP и СР дают одну метку', () {
      expect(normalizeCheckpointName('CP3').labels, ['CP3']);
      expect(normalizeCheckpointName('СР9').labels, ['CP9']);
    });

    test('CP2/5 — две метки', () {
      expect(normalizeCheckpointName('CP2/5').labels, ['CP2', 'CP5']);
    });

    test('Start/Finish — два ярлыка', () {
      expect(normalizeCheckpointName('Start/Finish').labels, [
        'START',
        'FINISH',
      ]);
    });

    test('CC start — старт, CC end — не ПП', () {
      expect(normalizeCheckpointName('CC start').labels, ['START']);
      expect(normalizeCheckpointName('CC end').labels, isEmpty);
    });

    test('суффикс в скобках и через дефис идёт в заметку, метка остаётся', () {
      final a = normalizeCheckpointName('CP3 (Заброска)');
      expect(a.labels, ['CP3']);
      expect(a.suffixNote, '(Заброска)');

      final b = normalizeCheckpointName('CP3-Вода');
      expect(b.labels, ['CP3']);
      expect(b.suffixNote, 'Вода');
    });

    test('не-ПП (MP, Брод, ToD) — kind other, без заметки', () {
      for (final name in ['MP1', 'Брод', 'ToD end', 'Понтон', 'MFU K40']) {
        final n = normalizeCheckpointName(name);
        expect(n.kind, CheckpointKind.other, reason: name);
        expect(n.labels, isEmpty, reason: name);
        expect(n.suffixNote, isEmpty, reason: name);
      }
    });
  });

  group('mergeNote', () {
    test('пустая заметка получает суффикс', () {
      expect(mergeNote('', 'Вода'), 'Вода');
    });

    test('непустая заметка дополняется через точку', () {
      expect(mergeNote('Гель', 'Вода'), 'Гель · Вода');
    });

    test('дубликат не дописывается повторно', () {
      expect(mergeNote('Гель · Вода', 'Вода'), 'Гель · Вода');
    });

    test('пустой суффикс не меняет заметку', () {
      expect(mergeNote('Гель', ''), 'Гель');
    });
  });

  group('matching на фикстуре', () {
    late GpxTrack track;
    late TrackMetrics metrics;

    setUp(() {
      track = parseGpx(File('test/fixtures/hill.gpx').readAsStringSync());
      metrics = computeTrackMetrics(track);
    });

    test('точка на треке даёт проходку, далёкая точка — нет', () {
      final cands = buildCandidates(track, metrics);
      final cp1 = cands.firstWhere((c) => c.rawName == 'CP1 (Заброска)');
      expect(cp1.onTrack, isTrue);
      expect(cp1.passes, isNotEmpty);
    });

    test('колонка получает ближайшую проходку по имени', () {
      final cands = buildCandidates(track, metrics);
      final sug = suggestColumns(
        columnLabels: const ['START', 'CP1', 'FINISH'],
        columnDistancesM: [
          0,
          metrics.totalDistance2d / 2,
          metrics.totalDistance2d,
        ],
        candidates: cands,
        trackLengthM: metrics.totalDistance2d,
      );
      expect(sug[1].candidate!.rawName, 'CP1 (Заброска)');
    });
  });

  group('matching на реальном GRUT T100', () {
    test('колонки совпадают с таблицей сравнения из переписки', () {
      final file = File('test/fixtures/GRUT100 - T100.gpx');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'фикстура должна лежать в test/fixtures',
      );
      final track = parseGpx(file.readAsStringSync());
      final metrics = computeTrackMetrics(track);
      final cands = buildCandidates(track, metrics);

      const labels = [
        'START',
        'CP1',
        'CP2',
        'CP3',
        'CP4',
        'CP5',
        'CP6',
        'FINISH',
      ];
      const cols = [
        0.0,
        11000.0,
        18800.0,
        30000.0,
        70200.0,
        94000.0,
        102200.0,
        109500.0,
      ];
      final sug = suggestColumns(
        columnLabels: labels,
        columnDistancesM: cols,
        candidates: cands,
        trackLengthM: metrics.totalDistance2d,
      );

      double km(int i) => sug[i].pass!.distanceM / 1000;
      expect(km(0), closeTo(0.00, 0.01));
      expect(km(1), closeTo(10.84, 0.02));
      expect(km(2), closeTo(18.76, 0.02));
      expect(km(3), closeTo(30.09, 0.02));
      expect(km(4), closeTo(70.17, 0.02));
      expect(km(5), closeTo(94.00, 0.02));
      expect(km(6), closeTo(102.14, 0.02));
      expect(km(7), closeTo(109.31, 0.02));
      expect(sug.every((s) => s.checked), isTrue);
    });

    test('ToD end вне трека в радиусе 100 м — не автоподсказка', () {
      final track = parseGpx(
        File('test/fixtures/GRUT100 - T100.gpx').readAsStringSync(),
      );
      final metrics = computeTrackMetrics(track);
      final tod = buildCandidates(
        track,
        metrics,
      ).firstWhere((c) => c.rawName == 'ToD end');
      expect(tod.passes.single.offsetFromTrackM, greaterThan(100));
    });
  });

  group('кандидаты из отдельного файла точек', () {
    late GpxTrack track;
    late TrackMetrics metrics;
    late List<GpxWaypoint> waypoints;

    setUp(() {
      track = parseGpx(File('test/fixtures/malidak-50.gpx').readAsStringSync());
      metrics = computeTrackMetrics(track);
      waypoints = parseWaypointsGpx(
        File('test/fixtures/malidak-checkpoints.gpx').readAsStringSync(),
      ).waypoints;
    });

    test('точки файла проецируются на трек, осиротевшие остаются вне', () {
      final candidates = buildCandidatesFromWaypoints(
        track,
        metrics,
        waypoints,
      );
      expect(candidates, hasLength(19));
      expect(candidates.every((c) => c.name.labels.isEmpty), isTrue);
      final onTrack = candidates.where((c) => c.onTrack).toList();
      expect(onTrack.length, greaterThan(5));
      expect(onTrack.length, lessThan(19));
      final shir = candidates.firstWhere((c) => c.rawName.contains('Ширдау'));
      expect(shir.passes.single.distanceM / 1000, closeTo(43.73, 0.05));
    });

    test('подводка до старта прибавляется к километражу точек', () {
      final plain = buildCandidatesFromWaypoints(track, metrics, waypoints);
      final shifted = buildCandidatesFromWaypoints(
        track,
        metrics,
        waypoints,
        startOffsetM: 500,
      );
      final a = plain.firstWhere((c) => c.onTrack).passes.single.distanceM;
      final b = shifted.firstWhere((c) => c.onTrack).passes.single.distanceM;
      expect(b - a, closeTo(500, 1e-9));
    });

    test('безымянная точка подсказывается по км, но не включается сама', () {
      final candidates = buildCandidatesFromWaypoints(
        track,
        metrics,
        waypoints,
      );
      final current = [0.0, 44000.0, 47400.0];
      final suggestions = suggestColumns(
        columnLabels: const ['START', 'CP1', 'FINISH'],
        columnDistancesM: current,
        candidates: candidates,
        trackLengthM: metrics.totalDistance2d,
      );
      expect(suggestions[1].candidate!.rawName, contains('Ширдау'));
      expect(suggestions[1].pass!.distanceM / 1000, closeTo(43.73, 0.05));
      expect(suggestions[1].checked, isTrue);
    });
  });

  group('WildTrail MK: точки внутри трека', () {
    ParsedTrack parsed(String file) => parseTrackContent(
      content: File('test/fixtures/$file').readAsStringSync(),
    ).parsed!;

    test('основной трек: все 11 точек проецируются, есть двойные проходки', () {
      final track = parsed('wildtrail-main.gpx');
      expect(track.track.waypoints, hasLength(11));
      expect(track.track.hasElevation, isTrue);
      expect(track.track.hasTime, isTrue);
      expect(track.lengthKm, closeTo(174.10, 0.02));

      final candidates = buildCandidates(track.track, track.metrics);
      expect(candidates, hasLength(11));
      expect(candidates.every((c) => c.onTrack), isTrue);
      expect(candidates.every((c) => c.name.labels.isEmpty), isTrue);

      final psukh = candidates.firstWhere((c) => c.rawName.contains('Пслух'));
      expect(psukh.passes.single.distanceM / 1000, closeTo(83.27, 0.02));
      final yuriev = candidates.firstWhere((c) => c.rawName.contains('Юрьев'));
      expect(yuriev.passes, hasLength(2));
      final yurievKm = yuriev.passes.map((p) => p.distanceM / 1000).toList();
      expect(yurievKm[0], closeTo(7.62, 0.02));
      expect(yurievKm[1], closeTo(165.44, 0.02));
      final nahazo = candidates.firstWhere((c) => c.rawName.contains('Нахазо'));
      expect(nahazo.passes.single.distanceM / 1000, closeTo(13.38, 0.02));
    });

    test('резервный трек: кратные проходки не сливаются в одну', () {
      final track = parsed('wildtrail-reserve.gpx');
      expect(track.track.waypoints, hasLength(10));
      expect(track.lengthKm, closeTo(161.53, 0.02));

      final candidates = buildCandidates(track.track, track.metrics);
      expect(candidates.every((c) => c.name.labels.isEmpty), isTrue);
      final god = candidates.firstWhere((c) => c.rawName.contains('ГОД'));
      expect(god.passes, hasLength(4));
      final godKm = god.passes.map((p) => p.distanceM / 1000).toList();
      expect(godKm[0], closeTo(0.03, 0.02));
      expect(godKm[1], closeTo(1.03, 0.02));
      expect(godKm[2], closeTo(12.69, 0.02));
      expect(godKm[3], closeTo(161.51, 0.02));
      final daphne = candidates.firstWhere((c) => c.rawName.contains('Дафна'));
      expect(daphne.passes, hasLength(3));
    });

    test('две колонки получают разные проходки одной точки', () {
      final track = parsed('wildtrail-main.gpx');
      final candidates = buildCandidates(track.track, track.metrics);
      final suggestions = suggestColumns(
        columnLabels: const ['START', 'CP1', 'CP2', 'FINISH'],
        columnDistancesM: const [0, 7620, 165440, 174100],
        candidates: candidates,
        trackLengthM: track.metrics.totalDistance2d,
      );

      expect(suggestions[1].candidate!.rawName, contains('Юрьев'));
      expect(suggestions[2].candidate!.rawName, contains('Юрьев'));
      expect(
        suggestions[1].pass!.distanceM,
        isNot(suggestions[2].pass!.distanceM),
      );
      expect(suggestions[1].checked, isTrue);
      expect(suggestions[2].checked, isTrue);
    });

    test('километраж из регламента сопоставляется всем восьми ПП', () {
      final track = parsed('wildtrail-main.gpx');
      final candidates = buildCandidates(track.track, track.metrics);
      final kms = const <double>[
        0.0,
        36000,
        52000,
        59000,
        83000,
        105000,
        139000,
        152000,
        166000,
        174100,
      ];
      final suggestions = suggestColumns(
        columnLabels: [
          'START',
          'CP1',
          'CP2',
          'CP3',
          'CP4',
          'CP5',
          'CP6',
          'CP7',
          'CP8',
          'FINISH',
        ],
        columnDistancesM: kms,
        candidates: candidates,
        trackLengthM: track.metrics.totalDistance2d,
      );

      final names = [
        'Поляны Энгельманова',
        'Кардывач',
        'Лабинский',
        'Пслух',
        'Эстосадок',
        'Монашка',
        'Приют ветров',
        'Юрьев Хутор',
      ];
      for (var i = 0; i < names.length; i++) {
        expect(
          suggestions[i + 1].candidate,
          isNotNull,
          reason: 'колонка ${i + 1}: ${names[i]}',
        );
        expect(
          suggestions[i + 1].candidate!.rawName,
          contains(names[i]),
          reason: 'колонка ${i + 1}',
        );
        expect(suggestions[i + 1].checked, isTrue);
      }
    });

    test('несовпавшие точки остаются для дополнительных отметок', () {
      final track = parsed('wildtrail-main.gpx');
      final candidates = buildCandidates(track.track, track.metrics);
      final kms = const <double>[
        0.0,
        36000,
        52000,
        59000,
        83000,
        105000,
        139000,
        152000,
        166000,
        174100,
      ];
      final extra = unmatchedWaypoints(candidates, kms);

      expect(extra, hasLength(3));
      expect(
        extra.map((c) => c.rawName),
        containsAll(['ПП Пихтовая поляна', 'ПП Хмелёвские озёра', 'ПО Нахазо']),
      );
    });

    test('дальняя подсказка показывается, но не включается сама', () {
      final track = parsed('wildtrail-main.gpx');
      final candidates = buildCandidates(track.track, track.metrics);
      final suggestions = suggestColumns(
        columnLabels: const ['START', 'CP1', 'FINISH'],
        columnDistancesM: const <double>[0, 79000, 174100],
        candidates: candidates,
        trackLengthM: track.metrics.totalDistance2d,
      );

      expect(suggestions[1].candidate!.rawName, contains('Пслух'));
      expect(suggestions[1].pass!.distanceM / 1000, closeTo(83.27, 0.02));
      expect(suggestions[1].checked, isFalse);
    });
  });

  group('GRUT T100: отметки между ПП', () {
    test('CC start/end и броды между CP1 и CP2 не считаются ПП', () {
      final track = parseGpx(
        File('test/fixtures/GRUT100 - T100.gpx').readAsStringSync(),
      );
      final metrics = computeTrackMetrics(track);
      final candidates = buildCandidates(track, metrics);
      const tableKm = <double>[
        11000,
        18800,
        30000,
        70200,
        94000,
        102200,
        109500,
      ];
      final extra = unmatchedWaypoints(candidates, tableKm);
      final names = extra.map((c) => c.rawName).toList();

      expect(names, contains('CC start'));
      expect(names, contains('CC end'));
      expect(names.where((name) => name == 'Брод'), hasLength(5));
      expect(names, contains('Понтон'));
      expect(names, isNot(contains('CP1')));
      expect(names, isNot(contains('Start/Finish')));

      // Брод на 16.58 км стоит в 2.2 км от CP2 (18.8), но всё равно отметка.
      final ford = extra
          .where((c) => c.rawName == 'Брод')
          .map((c) => c.passes.single.distanceM / 1000)
          .toList();
      expect(ford.any((km) => (km - 16.58).abs() < 0.02), isTrue);
    });
  });
}
