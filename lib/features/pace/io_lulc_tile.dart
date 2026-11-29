/// Имена тайлов IO LULC.
///
/// IO LULC нарезан по UTM-зоне и широтному поясу MGRS: `37V_2021.tif`
/// покрывает зону 37 и пояс V. Пояса идут по 8°, буквы I и O пропущены,
/// пояс X (72…84°) — 12°.
library;

const String _mgrsBands = 'CDEFGHJKLMNPQRSTUVWX';

/// Имя COG-файла IO LULC для координаты или `null` за пределами покрытия.
String? ioLulcTileName(double lat, double lon, {int year = 2021}) {
  if (lat < -80 || lat > 84) return null;
  if (lon < -180 || lon > 180) return null;

  final zone = _utmZone(lat, lon);
  final band = _mgrsBand(lat);
  if (band == null) return null;
  return '${zone.toString().padLeft(2, '0')}${band}_$year.tif';
}

int _utmZone(double lat, double lon) {
  var zone = ((lon + 180) / 6).floor() + 1;

  // Норвегия: зона 31V расширена, 32V сдвинута.
  if (lat >= 56 && lat < 64 && lon >= 3 && lon < 12) {
    zone = 32;
  }

  // Свальбард: зоны 31X, 33X, 35X, 37X.
  if (lat >= 72 && lat < 84) {
    if (lon >= 0 && lon < 9) {
      zone = 31;
    } else if (lon >= 9 && lon < 21) {
      zone = 33;
    } else if (lon >= 21 && lon < 33) {
      zone = 35;
    } else if (lon >= 33 && lon < 42) {
      zone = 37;
    }
  }

  return zone.clamp(1, 60);
}

String? _mgrsBand(double lat) {
  if (lat >= 72) return 'X';
  final index = ((lat + 80) / 8).floor();
  if (index < 0 || index >= _mgrsBands.length) return null;
  return _mgrsBands[index];
}
