import 'dart:typed_data';

import 'package:tiff/tiff.dart';

/// Одна страница classic TIFF для тестов COG-ридеров.
class GrayTiffPage {
  const GrayTiffPage({
    required this.width,
    required this.height,
    required this.pixels,
    this.pixelScale,
    this.tiepoint,
    this.geoKeyDirectory,
    this.planarConfiguration = 1,
  });

  final int width;
  final int height;
  final List<int> pixels;
  final List<double>? pixelScale;
  final List<double>? tiepoint;
  final List<int>? geoKeyDirectory;
  final int planarConfiguration;
}

/// Собирает uncompressed grayscale TIFF с одной или несколькими страницами.
///
/// Многостраничный вариант нужен для проверки выбора обзорного уровня
/// (`_pickPage` в `CogTileReader`). Значения пикселей известны заранее.
Uint8List buildGrayTiff({
  required int width,
  required int height,
  required List<int> pixels,
  List<double>? pixelScale,
  List<double>? tiepoint,
  List<int>? geoKeyDirectory,
  int planarConfiguration = 1,
}) {
  return buildGrayTiffPages(<GrayTiffPage>[
    GrayTiffPage(
      width: width,
      height: height,
      pixels: pixels,
      pixelScale: pixelScale,
      tiepoint: tiepoint,
      geoKeyDirectory: geoKeyDirectory,
      planarConfiguration: planarConfiguration,
    ),
  ]);
}

Uint8List buildGrayTiffPages(List<GrayTiffPage> pages) {
  assert(pages.isNotEmpty);
  for (final page in pages) {
    assert(page.pixels.length == page.width * page.height);
  }

  const headerSize = 8;
  const entrySize = 12;
  const countSize = 2;
  const nextIfdSize = 4;

  final pageTags = <List<_Tag>>[for (final page in pages) _tagsFor(page)];
  final ifdOffsets = <int>[];
  final overflowOffsets = <List<int?>>[];
  final pixelOffsets = <int>[];
  var cursor = headerSize;

  for (var index = 0; index < pages.length; index++) {
    final tags = pageTags[index];
    final ifdOffset = cursor;
    ifdOffsets.add(ifdOffset);
    final ifdEnd =
        ifdOffset + countSize + tags.length * entrySize + nextIfdSize;
    var valueCursor = ifdEnd;
    final overflows = <int?>[];
    for (final tag in tags) {
      final bytes = tag.encode();
      if (bytes.length > 4) {
        overflows.add(valueCursor);
        valueCursor += bytes.length;
        if (valueCursor.isOdd) valueCursor++;
      } else {
        overflows.add(null);
      }
    }
    pixelOffsets.add(valueCursor);
    overflowOffsets.add(overflows);
    cursor = valueCursor + pages[index].pixels.length;
    if (cursor.isOdd) cursor++;
  }

  // Подставляем реальные смещения пиксельных данных и заново кодируем тег.
  for (var index = 0; index < pages.length; index++) {
    final tags = pageTags[index];
    final stripIndex = tags.indexWhere(
      (tag) => tag.id == TiffTagId.stripOffsets,
    );
    tags[stripIndex] = _Tag.long(TiffTagId.stripOffsets, <int>[
      pixelOffsets[index],
    ]);
  }

  final bytes = Uint8List(cursor);
  final data = ByteData.sublistView(bytes);
  bytes[0] = 0x49;
  bytes[1] = 0x49; // little-endian
  data.setUint16(2, 42, Endian.little);
  data.setUint32(4, ifdOffsets.first, Endian.little);

  for (var index = 0; index < pages.length; index++) {
    final tags = pageTags[index];
    final encoded = <Uint8List>[for (final tag in tags) tag.encode()];
    var at = ifdOffsets[index];
    data.setUint16(at, tags.length, Endian.little);
    at += countSize;
    for (var i = 0; i < tags.length; i++) {
      final tag = tags[i];
      data.setUint16(at, tag.id, Endian.little);
      data.setUint16(at + 2, tag.type.code, Endian.little);
      data.setUint32(at + 4, tag.count, Endian.little);
      final valueField = at + 8;
      final overflow = overflowOffsets[index][i];
      if (overflow == null) {
        for (var b = 0; b < encoded[i].length; b++) {
          bytes[valueField + b] = encoded[i][b];
        }
      } else {
        data.setUint32(valueField, overflow, Endian.little);
        for (var b = 0; b < encoded[i].length; b++) {
          bytes[overflow + b] = encoded[i][b];
        }
      }
      at += entrySize;
    }
    data.setUint32(
      at,
      index + 1 < pages.length ? ifdOffsets[index + 1] : 0,
      Endian.little,
    );
    bytes.setRange(
      pixelOffsets[index],
      pixelOffsets[index] + pages[index].pixels.length,
      pages[index].pixels,
    );
  }

  return bytes;
}

List<_Tag> _tagsFor(GrayTiffPage page) {
  return <_Tag>[
    _Tag.short(TiffTagId.imageWidth, <int>[page.width]),
    _Tag.short(TiffTagId.imageLength, <int>[page.height]),
    _Tag.short(TiffTagId.bitsPerSample, <int>[8]),
    _Tag.short(TiffTagId.compression, <int>[1]),
    _Tag.short(TiffTagId.photometricInterpretation, <int>[1]),
    _Tag.long(TiffTagId.stripOffsets, <int>[0]),
    _Tag.short(TiffTagId.samplesPerPixel, <int>[1]),
    _Tag.long(TiffTagId.rowsPerStrip, <int>[page.height]),
    _Tag.long(TiffTagId.stripByteCounts, <int>[page.pixels.length]),
    _Tag.short(TiffTagId.planarConfiguration, <int>[page.planarConfiguration]),
    _Tag.short(TiffTagId.sampleFormat, <int>[1]),
    if (page.pixelScale != null)
      _Tag.double(TiffTagId.modelPixelScale, page.pixelScale!),
    if (page.tiepoint != null)
      _Tag.double(TiffTagId.modelTiepoint, page.tiepoint!),
    if (page.geoKeyDirectory != null)
      _Tag.short(TiffTagId.geoKeyDirectory, page.geoKeyDirectory!),
  ]..sort((a, b) => a.id.compareTo(b.id));
}

class _Tag {
  _Tag(this.id, this.type, this.values, {this.doubleValues});

  factory _Tag.short(int id, List<int> values) =>
      _Tag(id, TiffTagType.tShort, values);

  factory _Tag.long(int id, List<int> values) =>
      _Tag(id, TiffTagType.tLong, values);

  factory _Tag.double(int id, List<double> values) => _Tag(
    id,
    TiffTagType.tDouble,
    List<int>.filled(values.length, 0),
    doubleValues: values,
  );

  final int id;
  final TiffTagType type;
  final List<int> values;
  final List<double>? doubleValues;

  int get count => doubleValues?.length ?? values.length;

  Uint8List encode() {
    if (type == TiffTagType.tDouble) {
      final doubles = doubleValues!;
      final bytes = Uint8List(doubles.length * 8);
      final data = ByteData.sublistView(bytes);
      for (var i = 0; i < doubles.length; i++) {
        data.setFloat64(i * 8, doubles[i], Endian.little);
      }
      return bytes;
    }
    final bytes = Uint8List(values.length * type.byteSize);
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < values.length; i++) {
      final offset = i * type.byteSize;
      if (type == TiffTagType.tShort) {
        data.setUint16(offset, values[i], Endian.little);
      } else {
        data.setUint32(offset, values[i], Endian.little);
      }
    }
    return bytes;
  }
}
