import 'package:material_ui/material_ui.dart';

/// Цвета треков мероприятия зависят от длины: самый длинный — красный, дальше
/// оранжевый, жёлтый, зелёный, циановый, синий и фиолетовый.
///
/// Оттенки заданы в градусах HSV. Если треков меньше семи, опорные точки
/// берутся равномерно по всей шкале (при двух треках — красный и фиолетовый),
/// чтобы цвета максимально различались. Если больше семи — шкала растягивается
/// по спектру, и промежуточные оттенки получаются интерполяцией.
const List<double> _trackHues = <double>[0, 32, 58, 120, 180, 220, 275];

/// Насыщенность и яркость подобраны так, чтобы линии читались на растровой
/// подложке и не сливались с ней.
const double _saturation = 0.92;
const double _value = 1.0;

/// Оттенок для места [rank] из [total] треков.
double trackHueForRank(int rank, int total) {
  if (total <= 1) return _trackHues.first;
  final maxIndex = _trackHues.length - 1;
  if (total <= _trackHues.length) {
    final position = rank * maxIndex / (total - 1);
    final left = position.floor().clamp(0, maxIndex);
    final right = position.ceil().clamp(0, maxIndex);
    final t = position - left;
    return _trackHues[left] + (_trackHues[right] - _trackHues[left]) * t;
  }
  final first = _trackHues.first;
  final last = _trackHues.last;
  return first + (last - first) * rank / (total - 1);
}

/// Цвет трека, который занимает [rank]-е место по длине (0 — самый длинный).
Color trackColorForRank(int rank, int total) {
  return HSVColor.fromAHSV(
    1,
    trackHueForRank(rank, total),
    _saturation,
    _value,
  ).toColor();
}

/// Цвета треков в порядке входного списка длин.
///
/// Самый длинный трек получает красный. При равной длине порядок сохраняется:
/// стабильность важнее, чем «честный» ранг.
List<int> trackColorsByLength(List<double> lengthsM) {
  if (lengthsM.isEmpty) return const <int>[];
  final order = List<int>.generate(lengthsM.length, (index) => index)
    ..sort((a, b) {
      final byLength = lengthsM[b].compareTo(lengthsM[a]);
      return byLength != 0 ? byLength : a.compareTo(b);
    });
  final colors = List<int>.filled(lengthsM.length, 0);
  for (var rank = 0; rank < order.length; rank++) {
    colors[order[rank]] = trackColorForRank(rank, order.length).toARGB32();
  }
  return colors;
}
