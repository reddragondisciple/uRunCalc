import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/map/track_color_scale.dart';

void main() {
  test('один трек получает красный', () {
    expect(trackColorsByLength([1000]), [trackColorForRank(0, 1).toARGB32()]);
  });

  test('самый длинный трек красный, остальные идут по длине', () {
    final colors = trackColorsByLength([1000, 3000, 2000]);
    expect(colors[1], trackColorForRank(0, 3).toARGB32());
    expect(colors[2], trackColorForRank(1, 3).toARGB32());
    expect(colors[0], trackColorForRank(2, 3).toARGB32());
  });

  test('два трека — красный и фиолетовый', () {
    final colors = trackColorsByLength([500, 900]);
    expect(colors[1], trackColorForRank(0, 2).toARGB32());
    expect(colors[0], trackColorForRank(1, 2).toARGB32());
  });

  test('при равной длине порядок стабилен', () {
    final colors = trackColorsByLength([1000, 1000, 1000]);
    expect(colors[0], trackColorForRank(0, 3).toARGB32());
    expect(colors[1], trackColorForRank(1, 3).toARGB32());
    expect(colors[2], trackColorForRank(2, 3).toARGB32());
  });

  test('семь треков идут по опорным цветам спектра', () {
    final hues = [
      for (var rank = 0; rank < 7; rank++) trackHueForRank(rank, 7),
    ];
    expect(hues.first, 0);
    expect(hues.last, 275);
    for (var index = 1; index < hues.length; index++) {
      expect(hues[index], greaterThan(hues[index - 1]));
    }
  });

  test('больше семи треков — оттенки интерполируются', () {
    final hues = [
      for (var rank = 0; rank < 10; rank++) trackHueForRank(rank, 10),
    ];
    expect(hues.first, 0);
    expect(hues.last, 275);
    expect(hues.toSet().length, 10);
    // Самый длинный — красный, следующий за ним — уже смещён к оранжевому.
    expect(hues[1], greaterThan(0));
    expect(hues[1], lessThan(60));
    expect(
      trackColorForRank(0, 10).toARGB32(),
      isNot(trackColorForRank(1, 10).toARGB32()),
    );
  });
}
