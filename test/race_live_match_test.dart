import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/race_live/race_live_match.dart';

void main() {
  test('normalizes Cyrillic homoglyphs and distance units', () {
    expect(normalizeRaceLiveText('К40'), 'k40');
    expect(normalizeRaceLiveText('50 miles'), '50 miles');
    expect(normalizeRaceLiveText('50М'), '50m');
    expect(
      normalizeRaceLiveText('Snowman Fun Trail 2К'),
      'snowman fun trail 2k',
    );
    expect(extractRaceLiveDistanceKm('k70'), 70);
    expect(extractRaceLiveDistanceKm('50 miles'), closeTo(80.4672, 1e-4));
    expect(extractRaceLiveDistanceKm('50m'), closeTo(80.4672, 1e-4));
    expect(extractRaceLiveDistanceKm('2k'), 2);
    expect(extractRaceLiveDistanceKm('177'), 177);
    expect(extractRaceLiveDistanceKm('fun run'), isNull);
  });

  test('matches K40 with Cyrillic contest name', () {
    final match = matchRaceLiveDistance(
      distanceName: 'K40',
      contests: {3: 'K70', 4: 'К40'},
    );
    expect(match.autoContestId, 4);
    expect(match.candidates.first.contestId, 4);
    expect(match.candidates.first.score, 100);
  });

  test('matches 50M with 50 miles and VR with Valhalla alias', () {
    final miles = matchRaceLiveDistance(
      distanceName: '50M',
      contests: {2: '50 miles', 3: 'K70'},
    );
    expect(miles.autoContestId, 2);

    final vr = matchRaceLiveDistance(
      distanceName: 'VR',
      contests: {1: 'Valhalla Race 100 miles', 2: '50 miles'},
    );
    expect(vr.autoContestId, 1);
  });

  test('does not confuse different distances', () {
    final match = matchRaceLiveDistance(
      distanceName: 'K40',
      contests: {3: 'K70', 4: 'К20'},
    );
    expect(match.autoContestId, isNull);
    expect(match.candidates, isEmpty);
  });

  test('leaves ambiguous or unrelated names for manual choice', () {
    final ambiguous = matchRaceLiveDistance(
      distanceName: 'K40',
      contests: {1: 'К40', 2: 'K40'},
    );
    expect(ambiguous.autoContestId, isNull);
    expect(ambiguous.candidates, hasLength(2));

    final unrelated = matchRaceLiveDistance(
      distanceName: 'Моя дистанция',
      contests: {1: 'Valhalla Race 100 miles', 2: '50 miles'},
    );
    expect(unrelated.autoContestId, isNull);
    expect(unrelated.candidates, isEmpty);
  });
}
