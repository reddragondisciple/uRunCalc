import 'dart:typed_data';

import 'core/app_strings.dart';
import 'core/note_fit.dart';
import 'core/office_docx.dart';
import 'core/office_xlsx.dart';
import 'print_table.dart';

class _OfficeRow {
  const _OfficeRow({
    required this.label,
    required this.values,
    this.autoValues = const [],
    this.left = false,
  });

  final String label;
  final List<String> values;
  final List<String> autoValues;
  final bool left;
}

String? _at(List<String> values, int index) =>
    index < values.length ? values[index] : null;

List<_OfficeRow> _tableRows(PrintTableData data) {
  return [
    _OfficeRow(label: AppStrings.printTimeLimit, values: data.times),
    _OfficeRow(label: AppStrings.paceRowDistance, values: data.distances),
    _OfficeRow(label: AppStrings.paceRowSegmentPace, values: data.segmentPaces),
    if (data.elevationPairs.isNotEmpty)
      _OfficeRow(
        label: AppStrings.printElevationRow,
        values: data.elevationPairs,
      ),
    _OfficeRow(label: AppStrings.paceRowPlan, values: data.planTimes),
    _OfficeRow(label: AppStrings.paceRowPlanPace, values: data.planPaces),
    _OfficeRow(
      label: AppStrings.paceRowWater,
      values: data.water,
      autoValues: data.waterAuto,
      left: true,
    ),
    _OfficeRow(
      label: AppStrings.paceRowFood,
      values: data.food,
      autoValues: data.foodAuto,
      left: true,
    ),
  ];
}

String _cellText(PrintTableData data, _OfficeRow row, int column) {
  final auto = (_at(row.autoValues, column) ?? '').trim();
  final user = (_at(row.values, column) ?? '').trim();
  return [if (auto.isNotEmpty) auto, if (user.isNotEmpty) user].join('\n');
}

String? _dayFill(PrintTableData data, int column) {
  if (column >= data.dayIndexes.length) return null;
  return data.dayIndexes[column].isOdd ? 'F2F2F2' : null;
}

String _headerText(PrintTableData data, int column) {
  final header = data.headerAt(column);
  if (header.note.isEmpty) return header.label;
  return '${header.label}\n${bindNoteSeparator(header.note)}';
}

List<String> _summaryLines(PrintTableData data) {
  return [
    if (data.activeTrack.isNotEmpty)
      AppStrings.printTrackSummary(data.activeTrack),
    AppStrings.printLimitSummary(data.limitTime, data.limitPace),
    AppStrings.printPlanSummary(data.plannedPace, data.plannedTime),
    if (data.totalAscent.isNotEmpty || data.totalDescent.isNotEmpty)
      AppStrings.printElevationSummary(data.totalAscent, data.totalDescent),
  ];
}

String _documentTitle(PrintTableData data) =>
    data.event.isEmpty ? AppStrings.appName : data.event;

/// Собирает таблицу Ultra в документ Word (.docx).
Uint8List buildTableDocx(PrintTableData data, {required bool landscape}) {
  const headerFill = 'D9D9D9';
  final rows = <List<DocxCell>>[];

  final header = <DocxCell>[
    const DocxCell('', bold: true, align: OfficeAlign.center, fill: headerFill),
    for (var column = 0; column < data.columnCount; column++)
      DocxCell(
        _headerText(data, column),
        bold: true,
        align: OfficeAlign.center,
        fill: headerFill,
        thickBorder: data.boldColumns.contains(column),
      ),
  ];
  rows.add(header);

  for (final row in _tableRows(data)) {
    final cells = <DocxCell>[
      DocxCell(row.label, bold: true, align: OfficeAlign.center),
    ];
    for (var column = 0; column < data.columnCount; column++) {
      cells.add(
        DocxCell(
          _cellText(data, row, column),
          align: row.left ? OfficeAlign.left : OfficeAlign.center,
          fill: _dayFill(data, column),
          thickBorder: data.boldColumns.contains(column),
        ),
      );
    }
    rows.add(cells);
  }

  final weights = <double>[1.4, for (var i = 0; i < data.columnCount; i++) 1];
  return buildDocx(
    DocxDocumentSpec(
      title: _documentTitle(data),
      subtitle: AppStrings.printPlanTitle,
      lines: _summaryLines(data),
      landscape: landscape,
      table: DocxTableSpec(columnWidths: weights, rows: rows),
    ),
  );
}

/// Собирает таблицу Ultra в лист Excel (.xlsx).
Uint8List buildTableXlsx(PrintTableData data, {required bool landscape}) {
  const headerFill = 'D9D9D9';
  final grid = <List<XlsxCell?>>[];
  grid.add([
    const XlsxCell(
      '',
      bold: true,
      align: XlsxAlign.center,
      wrap: true,
      fill: headerFill,
      border: XlsxBorder.thin,
    ),
    for (var column = 0; column < data.columnCount; column++)
      XlsxCell(
        _headerText(data, column),
        bold: true,
        align: XlsxAlign.center,
        wrap: true,
        fill: headerFill,
        border: data.boldColumns.contains(column)
            ? XlsxBorder.thick
            : XlsxBorder.thin,
      ),
  ]);
  final headerIndex = grid.length - 1;

  for (final row in _tableRows(data)) {
    grid.add([
      XlsxCell(
        row.label,
        bold: true,
        align: XlsxAlign.center,
        wrap: true,
        border: XlsxBorder.thin,
      ),
      for (var column = 0; column < data.columnCount; column++)
        XlsxCell(
          _cellText(data, row, column),
          align: row.left ? XlsxAlign.left : XlsxAlign.center,
          wrap: true,
          fill: _dayFill(data, column),
          border: data.boldColumns.contains(column)
              ? XlsxBorder.thick
              : XlsxBorder.thin,
        ),
    ]);
  }

  final sheetRows = <List<XlsxCell?>>[
    [XlsxCell(_documentTitle(data), bold: true, fontSize: 14)],
    [XlsxCell(AppStrings.printPlanTitle, fontSize: 9)],
    for (final line in _summaryLines(data)) [XlsxCell(line, fontSize: 9)],
    const <XlsxCell?>[],
    ...grid,
  ];
  final headerRow = 2 + _summaryLines(data).length + 1 + headerIndex;

  return buildXlsx(
    XlsxSheetSpec(
      name: _documentTitle(data),
      rows: sheetRows,
      columnWidths: _gridColumnWidths(grid),
      freezeRows: headerRow + 1,
      landscape: landscape,
    ),
  );
}

List<double> _gridColumnWidths(List<List<XlsxCell?>> grid) {
  final columnCount = grid.fold<int>(
    0,
    (maxColumns, row) => row.length > maxColumns ? row.length : maxColumns,
  );
  if (columnCount == 0) return const [];
  return [
    for (var column = 0; column < columnCount; column++)
      (() {
        var longest = 0;
        for (final row in grid) {
          if (column >= row.length) continue;
          final cell = row[column];
          if (cell == null) continue;
          for (final line in cell.text.split('\n')) {
            if (line.length > longest) longest = line.length;
          }
        }
        final width = longest + 2;
        if (width < 8) return 8.0;
        if (width > 30) return 30.0;
        return width.toDouble();
      })(),
  ];
}
