/// Имена тайлов JRC Global Surface Water.
///
/// Тайлы по 10°: `40E_60Nv1_3_2020`. Долгота округляется вниз до десятка
/// (западный край), широта — вверх (северный край): тайл `60N` покрывает
/// широты 50…60°. 0 записывается как `0E`/`0N`, отрицательные — как
/// `10W`/`10S`.
library;

String? jrcWaterTileName(double lat, double lon) {
  if (lat <= -90 || lat >= 90) return null;
  if (lon < -180 || lon > 180) return null;
  final safeLon = lon == 180 ? 179.999999 : lon;

  final lonOrigin = (safeLon / 10).floor() * 10;
  final latOrigin = (lat / 10).ceil() * 10;
  final lonPart = lonOrigin >= 0 ? '${lonOrigin}E' : '${-lonOrigin}W';
  final latPart = latOrigin >= 0 ? '${latOrigin}N' : '${-latOrigin}S';
  return '${lonPart}_${latPart}v1_3_2020';
}
