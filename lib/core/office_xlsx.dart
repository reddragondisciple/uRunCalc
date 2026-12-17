import 'dart:math' as math;
import 'dart:typed_data';

import 'office_package.dart';

/// Выравнивание текста в ячейке Excel.
enum XlsxAlign { left, center }

/// Граница ячейки Excel.
enum XlsxBorder { none, thin, thick }

/// Ячейка листа Excel.
class XlsxCell {
  const XlsxCell(
    this.text, {
    this.bold = false,
    this.fontSize = 10,
    this.align = XlsxAlign.left,
    this.wrap = false,
    this.fill,
    this.border = XlsxBorder.none,
  });

  final String text;
  final bool bold;
  final double fontSize;
  final XlsxAlign align;
  final bool wrap;

  /// Цвет заливки в формате RRGGBB.
  final String? fill;
  final XlsxBorder border;
}

/// Лист Excel с сеткой строк и настройками печати.
class XlsxSheetSpec {
  const XlsxSheetSpec({
    required this.name,
    required this.rows,
    this.columnWidths = const [],
    this.freezeRows = 0,
    this.landscape = false,
  });

  final String name;
  final List<List<XlsxCell?>> rows;

  /// Ширина колонок в символах; пустой список — рассчитать по содержимому.
  final List<double> columnWidths;
  final int freezeRows;
  final bool landscape;
}

/// Собирает минимальный валидный XLSX с одним листом.
Uint8List buildXlsx(XlsxSheetSpec spec) {
  final registry = _StyleRegistry();
  final sheetXml = _buildSheetXml(spec, registry);
  final parts = <String, String>{
    '[Content_Types].xml': _contentTypes,
    '_rels/.rels': _rootRels,
    'xl/workbook.xml': _workbookXml(_sheetName(spec.name)),
    'xl/_rels/workbook.xml.rels': _workbookRels,
    'xl/styles.xml': registry.buildStylesXml(),
    'xl/worksheets/sheet1.xml': sheetXml,
  };
  return encodeOfficePackage(parts);
}

String _sheetName(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ')
      .replaceAll(RegExp(r"^'+|'+$"), '')
      .trim();
  if (cleaned.isEmpty) return 'Лист1';
  return String.fromCharCodes(cleaned.runes.take(31));
}

String _buildSheetXml(XlsxSheetSpec spec, _StyleRegistry registry) {
  final columnCount = spec.rows.fold<int>(
    0,
    (maxColumns, row) => math.max(maxColumns, row.length),
  );
  final widths = _columnWidths(spec, columnCount);

  final sheetData = StringBuffer();
  for (var rowIndex = 0; rowIndex < spec.rows.length; rowIndex++) {
    final row = spec.rows[rowIndex];
    if (row.every((cell) => cell == null)) {
      sheetData.write('<row r="${rowIndex + 1}"/>');
      continue;
    }
    final cells = StringBuffer();
    for (var columnIndex = 0; columnIndex < row.length; columnIndex++) {
      final cell = row[columnIndex];
      if (cell == null) continue;
      final ref = '${excelColumnName(columnIndex)}${rowIndex + 1}';
      final style = registry.indexOf(cell);
      final text = cell.text;
      if (text.isEmpty) {
        cells.write('<c r="$ref" s="$style"/>');
      } else {
        final safeText = text.length > 32767 ? text.substring(0, 32767) : text;
        cells.write(
          '<c r="$ref" s="$style" t="inlineStr">'
          '<is><t xml:space="preserve">${escapeXml(safeText)}</t></is>'
          '</c>',
        );
      }
    }
    sheetData.write('<row r="${rowIndex + 1}">$cells</row>');
  }

  final cols = widths.isEmpty
      ? ''
      : '<cols>${[for (var index = 0; index < widths.length; index++) '<col min="${index + 1}" max="${index + 1}" '
              'width="${widths[index].toStringAsFixed(2)}" '
              'customWidth="1"/>'].join()}</cols>';

  final freeze = spec.freezeRows > 0
      ? '<pane ySplit="${spec.freezeRows}" '
            'topLeftCell="A${spec.freezeRows + 1}" '
            'activePane="bottomLeft" state="frozen"/>'
            '<selection pane="bottomLeft" '
            'activeCell="A${spec.freezeRows + 1}" '
            'sqref="A${spec.freezeRows + 1}"/>'
      : '';

  return '$xmlDeclaration'
      '<worksheet '
      'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<sheetViews><sheetView workbookViewId="0">$freeze</sheetView></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/>'
      '$cols'
      '<sheetData>${sheetData.toString()}</sheetData>'
      '<pageMargins left="0.5" right="0.5" top="0.5" bottom="0.5" '
      'header="0.3" footer="0.3"/>'
      '<pageSetup orientation="${spec.landscape ? 'landscape' : 'portrait'}" '
      'paperSize="9" fitToWidth="1" fitToHeight="0"/>'
      '</worksheet>';
}

List<double> _columnWidths(XlsxSheetSpec spec, int columnCount) {
  if (columnCount == 0) return const [];
  final result = <double>[];
  for (var column = 0; column < columnCount; column++) {
    if (column < spec.columnWidths.length) {
      result.add(spec.columnWidths[column]);
      continue;
    }
    var longest = 0;
    for (final row in spec.rows) {
      if (column >= row.length) continue;
      final cell = row[column];
      if (cell == null) continue;
      for (final line in cell.text.split('\n')) {
        longest = math.max(longest, line.length);
      }
    }
    result.add((longest + 2).clamp(8, 40).toDouble());
  }
  return result;
}

/// Имя колонки Excel по её индексу: 0 → A, 26 → AA.
String excelColumnName(int index) {
  var value = index + 1;
  var name = '';
  while (value > 0) {
    final rem = (value - 1) % 26;
    name = String.fromCharCode(65 + rem) + name;
    value = (value - 1) ~/ 26;
  }
  return name;
}

class _CellStyle {
  const _CellStyle({
    required this.bold,
    required this.fontSize,
    required this.align,
    required this.wrap,
    required this.fill,
    required this.border,
  });

  factory _CellStyle.fromCell(XlsxCell? cell) {
    if (cell == null) {
      return const _CellStyle(
        bold: false,
        fontSize: 10,
        align: XlsxAlign.left,
        wrap: false,
        fill: null,
        border: XlsxBorder.none,
      );
    }
    return _CellStyle(
      bold: cell.bold,
      fontSize: cell.fontSize,
      align: cell.align,
      wrap: cell.wrap,
      fill: cell.fill,
      border: cell.border,
    );
  }

  final bool bold;
  final double fontSize;
  final XlsxAlign align;
  final bool wrap;
  final String? fill;
  final XlsxBorder border;

  String get key =>
      '${bold ? 1 : 0}|$fontSize|${align.name}|${wrap ? 1 : 0}|'
      '${fill ?? ''}|${border.name}';
}

class _XlsxFont {
  const _XlsxFont({required this.bold, required this.fontSize});

  final bool bold;
  final double fontSize;

  String xml() {
    final boldTag = bold ? '<b/>' : '';
    return '<font>$boldTag<sz val="${fontSize.toStringAsFixed(1)}"/>'
        '<name val="Calibri"/><family val="2"/></font>';
  }
}

class _StyleRegistry {
  final List<_CellStyle> _styles = [];
  final Map<String, int> _styleIndexes = {};
  final List<_XlsxFont> _fonts = [];
  final Map<String, int> _fontIndexes = {};
  final List<String> _fills = ['#none', '#gray125'];
  final Map<String, int> _fillIndexes = {};

  _StyleRegistry() {
    indexOf(null);
  }

  int indexOf(XlsxCell? cell) {
    final style = _CellStyle.fromCell(cell);
    final key = style.key;
    final existing = _styleIndexes[key];
    if (existing != null) return existing;
    final index = _styles.length;
    _styles.add(style);
    _styleIndexes[key] = index;
    _fontId(style);
    _fillId(style.fill);
    return index;
  }

  int _fontId(_CellStyle style) {
    final key = '${style.bold ? 1 : 0}|${style.fontSize}';
    final existing = _fontIndexes[key];
    if (existing != null) return existing;
    final index = _fonts.length;
    _fonts.add(_XlsxFont(bold: style.bold, fontSize: style.fontSize));
    _fontIndexes[key] = index;
    return index;
  }

  int _fillId(String? fill) {
    if (fill == null) return 0;
    final existing = _fillIndexes[fill];
    if (existing != null) return existing;
    final index = _fills.length;
    _fills.add(fill);
    _fillIndexes[fill] = index;
    return index;
  }

  String buildStylesXml() {
    final fonts = _fonts.map((font) => font.xml()).join();
    final fills = _fills.map((fill) {
      if (fill == '#none') {
        return '<fill><patternFill patternType="none"/></fill>';
      }
      if (fill == '#gray125') {
        return '<fill><patternFill patternType="gray125"/></fill>';
      }
      return '<fill><patternFill patternType="solid">'
          '<fgColor rgb="FF$fill"/><bgColor indexed="64"/>'
          '</patternFill></fill>';
    }).join();
    final xfs = _styles.map((style) {
      final fontId = _fontId(style);
      final fillId = _fillId(style.fill);
      final borderId = switch (style.border) {
        XlsxBorder.none => 0,
        XlsxBorder.thin => 1,
        XlsxBorder.thick => 2,
      };
      final horizontal = style.align == XlsxAlign.center ? 'center' : 'left';
      return '<xf numFmtId="0" fontId="$fontId" fillId="$fillId" '
          'borderId="$borderId" xfId="0" applyFont="1" applyFill="1" '
          'applyBorder="1" applyAlignment="1">'
          '<alignment horizontal="$horizontal" vertical="center" '
          'wrapText="${style.wrap ? 1 : 0}"/>'
          '</xf>';
    }).join();
    return '$xmlDeclaration'
        '<styleSheet '
        'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="${_fonts.length}">$fonts</fonts>'
        '<fills count="${_fills.length}">$fills</fills>'
        '<borders count="3">'
        '<border><left/><right/><top/><bottom/><diagonal/></border>'
        '${_borderXml('thin', 'FF808080')}'
        '${_borderXml('medium', 'FF000000')}'
        '</borders>'
        '<cellStyleXfs count="1">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>'
        '</cellStyleXfs>'
        '<cellXfs count="${_styles.length}">$xfs</cellXfs>'
        '<cellStyles count="1">'
        '<cellStyle name="Normal" xfId="0" builtinId="0"/>'
        '</cellStyles>'
        '</styleSheet>';
  }
}

String _borderXml(String style, String color) {
  String side(String name) =>
      '<$name style="$style"><color rgb="$color"/></$name>';
  return '<border>'
      '${side('left')}${side('right')}${side('top')}${side('bottom')}'
      '<diagonal/>'
      '</border>';
}

String _workbookXml(String sheetName) =>
    '$xmlDeclaration'
    '<workbook '
    'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
    '<sheets>'
    '<sheet name="${escapeXml(sheetName)}" sheetId="1" r:id="rId1"/>'
    '</sheets>'
    '</workbook>';

const String _contentTypes =
    '$xmlDeclaration'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" '
    'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/worksheets/sheet1.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    '<Override PartName="/xl/styles.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '</Types>';

const String _rootRels =
    '$xmlDeclaration'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
    'Target="xl/workbook.xml"/>'
    '</Relationships>';

const String _workbookRels =
    '$xmlDeclaration'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
    'Target="worksheets/sheet1.xml"/>'
    '<Relationship Id="rId2" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
    'Target="styles.xml"/>'
    '</Relationships>';
