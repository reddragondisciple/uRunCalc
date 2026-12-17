import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/pace_split_office.dart';
import 'package:ultra_run_calc/features/pace/pace_split_print.dart';
import 'package:xml/xml.dart';

Map<String, String> _unzip(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final files = <String, String>{};
  for (final file in archive) {
    if (!file.isFile) continue;
    files[file.name] = utf8.decode(file.content as List<int>);
  }
  return files;
}

void _expectXmlParses(Map<String, String> files) {
  for (final entry in files.entries) {
    if (!entry.key.endsWith('.xml') && !entry.key.endsWith('.rels')) continue;
    expect(
      () => XmlDocument.parse(entry.value),
      returnsNormally,
      reason: entry.key,
    );
  }
}

PaceSplitPrintData _data() {
  return const PaceSplitPrintData(
    title: 'Раскладка по контрольным точкам',
    summary: ['Расстояние: 21.1 км', 'Время: 1:45:00'],
    points: [
      PaceSplitPrintPoint(
        distance: '5 км',
        time: '00:25:00',
        left: 'ПП',
        right: 'гель, вода',
      ),
      PaceSplitPrintPoint(
        distance: 'Финиш',
        time: '01:45:00',
        left: 'био',
        right: 'вода',
      ),
    ],
  );
}

void main() {
  test('buildPaceSplitDocx сохраняет сводку и строки раскладки', () {
    final files = _unzip(buildPaceSplitDocx(_data()));
    _expectXmlParses(files);

    final document = files['word/document.xml']!;
    expect(document, contains('Раскладка по контрольным точкам'));
    expect(document, contains('Расстояние: 21.1 км'));
    expect(document, contains('Метки'));
    expect(document, contains('Питание'));
    expect(document, contains('гель, вода'));
    expect(document, contains('01:45:00'));
    expect(document, contains('био'));
  });

  test('buildPaceSplitXlsx сохраняет сводку и строки раскладки', () {
    final files = _unzip(buildPaceSplitXlsx(_data()));
    _expectXmlParses(files);

    final sheet = files['xl/worksheets/sheet1.xml']!;
    expect(sheet, contains('Раскладка по контрольным точкам'));
    expect(sheet, contains('Расстояние: 21.1 км'));
    expect(sheet, contains('Метки'));
    expect(sheet, contains('Питание'));
    expect(sheet, contains('гель, вода'));
    expect(sheet, contains('01:45:00'));
  });
}
