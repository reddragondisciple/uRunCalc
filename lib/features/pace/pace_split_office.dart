import 'dart:typed_data';

import '../../core/app_strings.dart';
import '../../core/office_docx.dart';
import '../../core/office_xlsx.dart';
import 'pace_split_print.dart';

const _splitHeaders = [
  AppStrings.paceSplitTableDistance,
  AppStrings.paceGelLeftHeader,
  AppStrings.paceGelRightHeader,
  AppStrings.paceSplitTableTime,
];

/// Собирает раскладку Pace в документ Word (.docx).
Uint8List buildPaceSplitDocx(PaceSplitPrintData data) {
  final rows = <List<DocxCell>>[
    [
      for (final header in _splitHeaders)
        DocxCell(header, bold: true, align: OfficeAlign.center, fill: 'D9D9D9'),
    ],
    for (final point in data.points)
      [
        DocxCell(point.distance, align: OfficeAlign.center),
        DocxCell(point.left),
        DocxCell(point.right),
        DocxCell(point.time, align: OfficeAlign.center),
      ],
  ];
  return buildDocx(
    DocxDocumentSpec(
      title: data.title,
      lines: data.summary,
      table: DocxTableSpec(
        columnWidths: const [1.2, 2.2, 3.0, 1.2],
        rows: rows,
      ),
    ),
  );
}

/// Собирает раскладку Pace в лист Excel (.xlsx).
Uint8List buildPaceSplitXlsx(PaceSplitPrintData data) {
  final grid = <List<XlsxCell?>>[
    [
      for (final header in _splitHeaders)
        XlsxCell(
          header,
          bold: true,
          align: XlsxAlign.center,
          wrap: true,
          fill: 'D9D9D9',
          border: XlsxBorder.thin,
        ),
    ],
    for (final point in data.points)
      [
        XlsxCell(
          point.distance,
          align: XlsxAlign.center,
          wrap: true,
          border: XlsxBorder.thin,
        ),
        XlsxCell(point.left, wrap: true, border: XlsxBorder.thin),
        XlsxCell(point.right, wrap: true, border: XlsxBorder.thin),
        XlsxCell(
          point.time,
          align: XlsxAlign.center,
          wrap: true,
          border: XlsxBorder.thin,
        ),
      ],
  ];
  final sheetRows = <List<XlsxCell?>>[
    [XlsxCell(data.title, bold: true, fontSize: 14)],
    for (final line in data.summary) [XlsxCell(line, fontSize: 9)],
    const <XlsxCell?>[],
    ...grid,
  ];
  final headerRow = 1 + data.summary.length + 1;

  return buildXlsx(
    XlsxSheetSpec(
      name: data.title,
      rows: sheetRows,
      columnWidths: const [16, 32, 40, 12],
      freezeRows: headerRow + 1,
    ),
  );
}
