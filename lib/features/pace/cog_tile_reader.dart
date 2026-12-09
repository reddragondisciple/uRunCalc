/// Общее чтение COG-тайлов по HTTP Range.
///
/// WorldCover остаётся на своём старом ридере, а новые источники (IO LULC,
/// JRC Global Surface Water) используют этот класс. Он умеет:
/// - выбирать обзорный уровень под целевое разрешение;
/// - пересчитывать WGS84 в UTM по GeoKey 3072 (IO LULC — BigTIFF в UTM);
/// - читать только нужный прямоугольник, а не весь тайл.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:proj4dart/proj4dart.dart';
import 'package:tiff/tiff.dart';

import 'environment_sampling.dart';
import 'raster_coverage.dart';

/// Географические границы тайла для источников без ModelTiepoint.
class CogGeoBounds {
  const CogGeoBounds({
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  final double west;
  final double south;
  final double east;
  final double north;
}

/// Описание источника: как построить URL тайла и какая детализация нужна.
class CogTileSpec {
  const CogTileSpec({
    required this.uriForTile,
    required this.targetGroundM,
    this.targetPageWidth,
    this.patchPlanarConfiguration = true,
    this.fallbackBounds,
  });

  final Uri Function(String tile) uriForTile;

  /// Целевой размер пикселя в метрах. Выбирается ближайший обзорный уровень
  /// не мельче этого значения, чтобы Range-запросы оставались небольшими.
  final double targetGroundM;

  /// Явная ширина страницы для источников с фиксированной сеткой обзоров,
  /// например WorldCover. Имеет приоритет над [targetGroundM].
  final int? targetPageWidth;

  /// Искать и патчить PlanarConfiguration=2. Нужно LC100; остальным
  /// источникам это лишние Range-запросы.
  final bool patchPlanarConfiguration;

  /// Нужен только если в файле нет ModelPixelScale/ModelTiepoint.
  final CogGeoBounds? fallbackBounds;
}

/// Читает значения первого канала из COG для набора точек.
class CogTileReader {
  CogTileReader({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  Future<List<int?>> readTile({
    required CogTileSpec spec,
    required String tile,
    required List<TrackSamplePoint> points,
  }) async {
    if (points.isEmpty) return const [];
    final uri = spec.uriForTile(tile);
    final source = await _openSource(
      uri,
      tile,
      patchPlanar: spec.patchPlanarConfiguration,
    );
    final document = await TiffDecoder.decodeAsync(source);
    try {
      final images = document.images;
      if (images.isEmpty) return List<int?>.filled(points.length, null);
      final full = images.first;
      final geo = full.metadata.geoTiff;
      final page = _pickPage(images, full, geo, spec, points);
      final pageWidth = page.metadata.width;
      final pageHeight = page.metadata.height;

      final scale = geo?.modelPixelScale;
      final tiepoint = geo != null && geo.modelTiepoints.isNotEmpty
          ? geo.modelTiepoints.first
          : null;
      final utm = _utmProjection(geo);
      final wgs84 = Projection.get('EPSG:4326')!;

      final xs = <int>[];
      final ys = <int>[];
      for (final point in points) {
        final double modelX;
        final double modelY;
        if (utm != null) {
          final projected = wgs84.transform(
            utm.projection,
            Point(x: point.lon, y: point.lat),
          );
          modelX = projected.x;
          modelY = projected.y;
        } else {
          modelX = point.lon;
          modelY = point.lat;
        }

        final double fullX;
        final double fullY;
        if (scale != null && tiepoint != null) {
          fullX = tiepoint.rasterX + (modelX - tiepoint.modelX) / scale[0];
          fullY = tiepoint.rasterY - (modelY - tiepoint.modelY) / scale[1];
        } else {
          final bounds = spec.fallbackBounds;
          if (bounds == null) {
            throw const RasterCoverageException(
              'COG: нет привязки к координатам',
            );
          }
          fullX =
              (point.lon - bounds.west) /
              (bounds.east - bounds.west) *
              full.metadata.width;
          fullY =
              (bounds.north - point.lat) /
              (bounds.north - bounds.south) *
              full.metadata.height;
        }

        final x = (fullX * pageWidth / full.metadata.width).floor();
        final y = (fullY * pageHeight / full.metadata.height).floor();
        xs.add(x.clamp(0, pageWidth - 1).toInt());
        ys.add(y.clamp(0, pageHeight - 1).toInt());
      }

      final minX = xs.reduce((a, b) => a < b ? a : b);
      final maxX = xs.reduce((a, b) => a > b ? a : b);
      final minY = ys.reduce((a, b) => a < b ? a : b);
      final maxY = ys.reduce((a, b) => a > b ? a : b);
      final region = TiffRegion(
        x: minX,
        y: minY,
        width: maxX - minX + 1,
        height: maxY - minY + 1,
      );
      final raster = await page.decodeRegionAsync(region);

      return [
        for (var i = 0; i < points.length; i++)
          raster.sampleAt(xs[i] - minX, ys[i] - minY, 0).toInt(),
      ];
    } finally {
      document.close();
    }
  }

  TiffImage _pickPage(
    List<TiffImage> images,
    TiffImage full,
    GeoTiffMetadata? geo,
    CogTileSpec spec,
    List<TrackSamplePoint> points,
  ) {
    if (images.length == 1) return images.first;
    final int targetWidth;
    final explicitWidth = spec.targetPageWidth;
    if (explicitWidth != null) {
      targetWidth = explicitWidth;
    } else {
      final nativeM = _nativeGroundM(full, geo, spec, points);
      if (nativeM == null || nativeM <= 0) return images.last;
      targetWidth = (full.metadata.width * nativeM / spec.targetGroundM)
          .round();
    }
    if (targetWidth >= full.metadata.width) return full;

    TiffImage? best;
    for (final image in images.skip(1)) {
      final width = image.metadata.width;
      if (width <= targetWidth &&
          (best == null || width > best.metadata.width)) {
        best = image;
      }
    }
    if (best != null) return best;

    // Все обзоры грубее цели — берём самый мелкий из доступных.
    TiffImage? smallest;
    for (final image in images.skip(1)) {
      if (smallest == null || image.metadata.width < smallest.metadata.width) {
        smallest = image;
      }
    }
    return smallest ?? images.last;
  }

  double? _nativeGroundM(
    TiffImage full,
    GeoTiffMetadata? geo,
    CogTileSpec spec,
    List<TrackSamplePoint> points,
  ) {
    final scale = geo?.modelPixelScale;
    if (scale != null && scale.isNotEmpty) {
      if (_utmProjection(geo) != null) return scale[0];
      final lat = points.isEmpty ? 0.0 : points.first.lat;
      return scale[0] * 111320 * math.cos(lat * math.pi / 180);
    }
    final bounds = spec.fallbackBounds;
    if (bounds == null) return null;
    final lat = (bounds.south + bounds.north) / 2;
    final widthM =
        (bounds.east - bounds.west) * 111320 * math.cos(lat * math.pi / 180);
    return widthM / full.metadata.width;
  }

  /// EPSG 326xx/327xx — UTM север/юг. Остальные проекции пока не поддержаны.
  _UtmProjection? _utmProjection(GeoTiffMetadata? geo) {
    if (geo == null) return null;
    final raw = geo.geoKeys[GeoTiffKeyId.projectedCsType];
    if (raw is! int) return null;
    final int zone;
    final bool south;
    if (raw >= 32601 && raw <= 32660) {
      zone = raw - 32600;
      south = false;
    } else if (raw >= 32701 && raw <= 32760) {
      zone = raw - 32700;
      south = true;
    } else {
      throw RasterCoverageException('COG: проекция EPSG:$raw не поддержана');
    }
    return _UtmProjection(
      Projection.parse(
        '+proj=utm +zone=$zone +datum=WGS84 +units=m +no_defs'
        '${south ? ' +south' : ''}',
      ),
    );
  }

  Future<TiffAsyncByteSource> _openSource(
    Uri uri,
    String tile, {
    required bool patchPlanar,
  }) async {
    int? length;
    try {
      final head = await _client.head(uri).timeout(timeout);
      if (head.statusCode == 404) {
        throw RasterTileMissingException(tile);
      }
      if (head.statusCode >= 200 && head.statusCode < 300) {
        length = int.tryParse(head.headers['content-length'] ?? '');
      }
    } on RasterTileMissingException {
      rethrow;
    } catch (_) {
      // Некоторые серверы не любят HEAD — ниже пробуем Range.
    }
    if (length == null || length <= 0) {
      final probe = await _client
          .get(uri, headers: const {'Range': 'bytes=0-0'})
          .timeout(timeout);
      if (probe.statusCode == 404) {
        throw RasterTileMissingException(tile);
      }
      final range = probe.headers['content-range'];
      length = int.tryParse(range?.split('/').last ?? '');
    }
    if (length == null || length <= 0) {
      throw const RasterCoverageException(
        'COG: не удалось узнать размер тайла',
      );
    }

    Future<Uint8List> fetch(int offset, int count) async {
      if (count <= 0) return Uint8List(0);
      final response = await _client
          .get(uri, headers: {'Range': 'bytes=$offset-${offset + count - 1}'})
          .timeout(timeout);
      if (response.statusCode != 206) {
        throw RasterCoverageException(
          'COG: Range вернул ${response.statusCode}',
        );
      }
      return response.bodyBytes;
    }

    // Некоторые одноканальные COG (например, LC100) помечают данные как
    // planar=2. package:tiff такой файл не декодирует, хотя для одного
    // канала это равносильно chunky. Подменяем тег на лету, не трогая файл.
    final patches = patchPlanar
        ? await _planarPatches(fetch, length)
        : const <_TagPatch>[];

    return TiffAsyncByteSource.fromCallback(length, (offset, count) async {
      final bytes = await fetch(offset, count);
      for (final patch in patches) {
        if (patch.offset < offset || patch.offset + 2 > offset + count) {
          continue;
        }
        final local = patch.offset - offset;
        if (patch.littleEndian) {
          bytes[local] = 1;
          bytes[local + 1] = 0;
        } else {
          bytes[local] = 0;
          bytes[local + 1] = 1;
        }
      }
      return bytes;
    });
  }

  /// Находит тег `PlanarConfiguration` (284) со значением 2 в IFD и запоминает
  /// абсолютные смещения его двух байтов. Поддерживает classic TIFF и
  /// BigTIFF (у LC100 IFD лежит в конце 1,7 ГБ файла).
  Future<List<_TagPatch>> _planarPatches(
    Future<Uint8List> Function(int offset, int count) fetch,
    int length,
  ) async {
    final patches = <_TagPatch>[];
    final header = await fetch(0, 16);
    if (header.length < 8) return patches;

    final little = header[0] == 0x49 && header[1] == 0x49;
    if (!little && !(header[0] == 0x4d && header[1] == 0x4d)) return patches;
    int u16(Uint8List bytes, int offset) => little
        ? bytes[offset] | (bytes[offset + 1] << 8)
        : (bytes[offset] << 8) | bytes[offset + 1];
    int u32(Uint8List bytes, int offset) => little
        ? bytes[offset] |
              (bytes[offset + 1] << 8) |
              (bytes[offset + 2] << 16) |
              (bytes[offset + 3] << 24)
        : (bytes[offset] << 24) |
              (bytes[offset + 1] << 16) |
              (bytes[offset + 2] << 8) |
              bytes[offset + 3];
    int u64(Uint8List bytes, int offset) => little
        ? u32(bytes, offset) | (u32(bytes, offset + 4) << 32)
        : (u32(bytes, offset) << 32) | u32(bytes, offset + 4);

    final magic = u16(header, 2);
    if (magic != 42 && magic != 43) return patches;
    final big = magic == 43;
    final entrySize = big ? 20 : 12;
    final countSize = big ? 8 : 2;
    final nextSize = big ? 8 : 4;
    var ifd = big ? u64(header, 8) : u32(header, 4);

    for (
      var page = 0;
      page < 32 && ifd > 0 && ifd + countSize <= length;
      page++
    ) {
      final countBytes = await fetch(ifd, countSize);
      final count = big ? u64(countBytes, 0) : u16(countBytes, 0);
      if (count <= 0 || count > 10000) break;
      final blockLength = countSize + count * entrySize + nextSize;
      if (ifd + blockLength > length) break;
      final block = await fetch(ifd, blockLength);
      for (var i = 0; i < count; i++) {
        final entry = countSize + i * entrySize;
        if (u16(block, entry) != 284 || u16(block, entry + 2) != 3) {
          continue;
        }
        // У SHORT-count=1 значение лежит прямо в поле value.
        final valueField = big ? entry + 12 : entry + 8;
        if (u16(block, valueField) == 2) {
          patches.add(_TagPatch(ifd + valueField, little));
        }
      }
      final nextAt = countSize + count * entrySize;
      ifd = big ? u64(block, nextAt) : u32(block, nextAt);
    }
    return patches;
  }
}

class _TagPatch {
  const _TagPatch(this.offset, this.littleEndian);

  /// Абсолютное смещение двух байтов значения тега в файле.
  final int offset;
  final bool littleEndian;
}

class _UtmProjection {
  const _UtmProjection(this.projection);

  final Projection projection;
}
