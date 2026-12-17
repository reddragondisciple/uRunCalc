import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/print_table.dart';
import 'package:ultra_run_calc/print_table_office.dart';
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

PrintTableData _data() {
  return const PrintTableData(
    event: 'GRUT & T100',
    columns: ['Start', '1', '2', 'Finish'],
    notes: ['', 'Вода', 'Гель · Вода', ''],
    times: ['05:00', '07:00', '08:00', '23:00'],
    distances: ['0', '11', '18.8', '109.5'],
    segmentPaces: ['PACE', '10:54', '12:48', '15:30'],
    planTimes: ['05:00', '07:00', '08:00', '23:00'],
    planPaces: ['PACE', '10:54', '12:48', '15:30'],
    water: ['', '500 мл', '1 л', ''],
    food: ['', 'гель', 'батончик', ''],
    waterAuto: ['', '250 мл', '', ''],
    foodAuto: ['', '', '45 г', ''],
    limitTime: '18:00',
    limitPace: '9:51',
    plannedPace: '9:51',
    plannedTime: '18:00',
    boldColumns: [2],
    dayIndexes: [0, 1, 2, 3],
    activeTrack: 'Основной',
    elevationPairs: ['', '120-80', '340-210', '1800-1600'],
    totalAscent: '2260',
    totalDescent: '1890',
  );
}

void main() {
  test('buildTableDocx создаёт Word-документ с таблицей и заметками', () {
    final files = _unzip(buildTableDocx(_data(), landscape: true));
    _expectXmlParses(files);

    expect(files.keys, contains('word/document.xml'));
    expect(files.keys, contains('word/styles.xml'));
    final document = files['word/document.xml']!;
    expect(document, contains('GRUT &amp; T100'));
    expect(document, contains('uRunCalc — таблица плана'));
    expect(document, contains('Вода'));
    expect(document, contains('Гель\u00A0· Вода'));
    expect(document, contains('500 мл'));
    expect(document, contains('45 г'));
    expect(document, contains('w:orient="landscape"'));
    expect(document, contains('<w:tblHeader/>'));
    expect(document, contains('w:fill="D9D9D9"'));
    expect(document, contains('w:fill="F2F2F2"'));
    expect(document, contains('w:sz="18" w:space="0" w:color="000000"'));
  });

  test('buildTableXlsx создаёт Excel-лист с таблицей и заметками', () {
    final files = _unzip(buildTableXlsx(_data(), landscape: true));
    _expectXmlParses(files);

    expect(files.keys, contains('xl/workbook.xml'));
    expect(files.keys, contains('xl/styles.xml'));
    expect(files.keys, contains('xl/worksheets/sheet1.xml'));
    final workbook = files['xl/workbook.xml']!;
    expect(workbook, contains('GRUT &amp; T100'));
    final sheet = files['xl/worksheets/sheet1.xml']!;
    expect(sheet, contains('GRUT &amp; T100'));
    expect(sheet, contains('Вода'));
    expect(sheet, contains('Гель\u00A0· Вода'));
    expect(sheet, contains('500 мл'));
    expect(sheet, contains('45 г'));
    expect(sheet, contains('state="frozen"'));
    expect(sheet, contains('orientation="landscape"'));
    final styles = files['xl/styles.xml']!;
    expect(styles, contains('patternType="solid"'));
    expect(styles, contains('style="medium"'));
  });

  test('старый формат колонок с заметкой во второй строке поддержан', () {
    const data = PrintTableData(
      event: 'Event',
      columns: ['Start', '1\nЗаправка', 'Finish'],
      times: ['05:00', '07:00', '08:00'],
      distances: ['0', '10', '20'],
      segmentPaces: ['PACE', '10:00', '10:00'],
      planTimes: ['05:00', '07:00', '08:00'],
      planPaces: ['PACE', '10:00', '10:00'],
      water: ['', '', ''],
      food: ['', '', ''],
      limitTime: '18:00',
      limitPace: '9:51',
      plannedPace: '9:51',
      plannedTime: '18:00',
    );
    final docx = _unzip(buildTableDocx(data, landscape: false));
    expect(docx['word/document.xml'], contains('Заправка'));
    final xlsx = _unzip(buildTableXlsx(data, landscape: false));
    expect(xlsx['xl/worksheets/sheet1.xml'], contains('Заправка'));
  });
}
