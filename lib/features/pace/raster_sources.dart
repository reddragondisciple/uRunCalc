/// Реестр растровых источников покрытия.
///
/// Идентификатор источника хранится в настройках дистанции и входит в ключ
/// кэша окружения. Версия нужна, чтобы обновление данных или порогов
/// инвалидировало старый расчёт, даже если id остался прежним.
library;

/// Растровые источники, которые могут дать тип покрытия.
enum SurfaceRasterSource {
  worldCover2021,
  ioLulc2021,

  /// Подключается только по явному выбору: 100 м, эпоха 2019.
  copernicusLc1002019,
}

/// Источники, сравниваемые по умолчанию. Copernicus попадает в сравнение,
/// только когда пользователь выбрал его в настройках дистанции.
const List<SurfaceRasterSource> defaultComparisonSources = [
  SurfaceRasterSource.worldCover2021,
  SurfaceRasterSource.ioLulc2021,
];

/// Источник по умолчанию: сохраняем прежнее поведение для старых таблиц.
const SurfaceRasterSource defaultSurfaceRasterSource =
    SurfaceRasterSource.worldCover2021;

extension SurfaceRasterSourceSpec on SurfaceRasterSource {
  /// Стабильный id для JSON и ключей кэша.
  String get id => switch (this) {
    SurfaceRasterSource.worldCover2021 => 'worldcover-2021',
    SurfaceRasterSource.ioLulc2021 => 'io-lulc-2021',
    SurfaceRasterSource.copernicusLc1002019 => 'copernicus-lc100-2019',
  };

  /// Версия данных/правил маппинга. Меняется при обновлении источника.
  int get version => 1;

  String get label => switch (this) {
    SurfaceRasterSource.worldCover2021 => 'ESA WorldCover 2021',
    SurfaceRasterSource.ioLulc2021 => 'IO LULC 2021',
    SurfaceRasterSource.copernicusLc1002019 => 'Copernicus LC100 2019',
  };

  String get shortLabel => switch (this) {
    SurfaceRasterSource.worldCover2021 => 'WorldCover',
    SurfaceRasterSource.ioLulc2021 => 'IO LULC',
    SurfaceRasterSource.copernicusLc1002019 => 'LC100',
  };

  /// Вес растрового кандидата из §6.6: 100 м грубее 10-метровых слоёв.
  double get weight => switch (this) {
    SurfaceRasterSource.copernicusLc1002019 => 0.30,
    _ => 0.40,
  };

  /// Целевое разрешение сэмплирования. Исходные данные 10 м, но для точек
  /// трека через 30 м достаточно обзорного уровня — так меньше Range-запросов.
  double get targetGroundM => switch (this) {
    SurfaceRasterSource.worldCover2021 => 74,
    SurfaceRasterSource.ioLulc2021 => 80,
    SurfaceRasterSource.copernicusLc1002019 => 100,
  };

  String get license => 'CC BY 4.0';

  String get attribution => switch (this) {
    SurfaceRasterSource.worldCover2021 => '© ESA WorldCover project 2021',
    SurfaceRasterSource.ioLulc2021 => '© Impact Observatory / Esri 2021',
    SurfaceRasterSource.copernicusLc1002019 =>
      '© Copernicus Land Monitoring Service (VITO), 2019',
  };

  /// Короткое описание классов для диалога выбора.
  String get classesHint => switch (this) {
    SurfaceRasterSource.worldCover2021 =>
      'трава, кустарник, голая земля, wetland',
    SurfaceRasterSource.ioLulc2021 =>
      'вода, деревья, затопленная растительность, пашня, застройка, '
          'голая земля',
    SurfaceRasterSource.copernicusLc1002019 =>
      'леса, трава, пашня, застройка, водно-болотные травы (только по выбору)',
  };
}

/// Разбирает id источника. Неизвестное значение — источник по умолчанию.
SurfaceRasterSource surfaceRasterSourceFromId(String? id) {
  for (final source in SurfaceRasterSource.values) {
    if (source.id == id) return source;
  }
  return defaultSurfaceRasterSource;
}

/// Короткий отпечаток источника для ключа кэша.
String surfaceRasterFingerprint(SurfaceRasterSource source) =>
    '${source.id}@${source.version}';
