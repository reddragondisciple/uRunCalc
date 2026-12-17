import 'dart:typed_data';

import 'office_package.dart';

/// Выравнивание текста в ячейке Word.
enum OfficeAlign { left, center }

/// Ячейка таблицы Word.
class DocxCell {
  const DocxCell(
    this.text, {
    this.bold = false,
    this.fontSize = 9,
    this.align = OfficeAlign.left,
    this.fill,
    this.thickBorder = false,
  });

  final String text;
  final bool bold;
  final double fontSize;
  final OfficeAlign align;

  /// Цвет заливки в формате RRGGBB.
  final String? fill;

  /// Толстая чёрная рамка вокруг ячейки.
  final bool thickBorder;
}

/// Таблица Word с относительными ширинами колонок.
class DocxTableSpec {
  const DocxTableSpec({
    required this.columnWidths,
    required this.rows,
    this.headerRows = 1,
  });

  final List<double> columnWidths;
  final List<List<DocxCell>> rows;
  final int headerRows;
}

/// Документ Word: заголовок, пояснение, строки сводки и таблица.
class DocxDocumentSpec {
  const DocxDocumentSpec({
    required this.title,
    this.subtitle = '',
    this.lines = const [],
    required this.table,
    this.landscape = false,
  });

  final String title;
  final String subtitle;
  final List<String> lines;
  final DocxTableSpec table;
  final bool landscape;
}

const int _pageShortSide = 11906;
const int _pageLongSide = 16838;
const int _pageMargin = 720;
const String _borderColor = '808080';

/// Собирает минимальный валидный DOCX без внешних шаблонов.
Uint8List buildDocx(DocxDocumentSpec spec) {
  final document = _buildDocumentXml(spec);
  final parts = <String, String>{
    '[Content_Types].xml': _contentTypes,
    '_rels/.rels': _rootRels,
    'word/document.xml': document,
    'word/styles.xml': _styles,
    'word/_rels/document.xml.rels': _documentRels,
  };
  return encodeOfficePackage(parts);
}

String _buildDocumentXml(DocxDocumentSpec spec) {
  final pageWidth = spec.landscape ? _pageLongSide : _pageShortSide;
  final pageHeight = spec.landscape ? _pageShortSide : _pageLongSide;
  final contentWidth = pageWidth - _pageMargin * 2;

  final body = StringBuffer();
  body.write(
    _paragraph(
      spec.title,
      fontSize: 15,
      bold: true,
      align: OfficeAlign.left,
      after: 80,
    ),
  );
  if (spec.subtitle.isNotEmpty) {
    body.write(
      _paragraph(
        spec.subtitle,
        fontSize: 9,
        color: '666666',
        align: OfficeAlign.left,
        after: 160,
      ),
    );
  }
  for (final line in spec.lines) {
    body.write(
      _paragraph(line, fontSize: 9, align: OfficeAlign.left, after: 60),
    );
  }
  body.write(_buildTableXml(spec.table, contentWidth));
  body.write(
    '<w:sectPr>'
    '<w:pgSz w:w="$pageWidth" w:h="$pageHeight"'
    '${spec.landscape ? ' w:orient="landscape"' : ''}/>'
    '<w:pgMar w:top="$_pageMargin" w:right="$_pageMargin" '
    'w:bottom="$_pageMargin" w:left="$_pageMargin" '
    'w:header="360" w:footer="360" w:gutter="0"/>'
    '</w:sectPr>',
  );

  return '$xmlDeclaration'
      '<w:document '
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>${body.toString()}</w:body>'
      '</w:document>';
}

String _paragraph(
  String text, {
  double fontSize = 9,
  bool bold = false,
  String? color,
  OfficeAlign align = OfficeAlign.left,
  int after = 0,
}) {
  return text
      .split('\n')
      .map(
        (line) =>
            '<w:p>${_paragraphProps(align: align, after: after)}'
            '${_run(line, fontSize: fontSize, bold: bold, color: color)}'
            '</w:p>',
      )
      .join();
}

String _paragraphProps({required OfficeAlign align, required int after}) {
  final jc = align == OfficeAlign.center ? '<w:jc w:val="center"/>' : '';
  return '<w:pPr><w:spacing w:before="0" w:after="$after"/>$jc</w:pPr>';
}

String _run(
  String text, {
  required double fontSize,
  required bool bold,
  String? color,
}) {
  final halfPoints = (fontSize * 2).round();
  final props = StringBuffer();
  if (bold) props.write('<w:b/><w:bCs/>');
  if (color != null) props.write('<w:color w:val="$color"/>');
  props.write('<w:sz w:val="$halfPoints"/><w:szCs w:val="$halfPoints"/>');
  return '<w:r><w:rPr>${props.toString()}</w:rPr>'
      '<w:t xml:space="preserve">${escapeXml(text)}</w:t></w:r>';
}

String _buildTableXml(DocxTableSpec table, int contentWidth) {
  final widths = _columnWidths(table.columnWidths, contentWidth);
  final grid = widths.map((width) => '<w:gridCol w:w="$width"/>').join();
  final rows = StringBuffer();
  for (var rowIndex = 0; rowIndex < table.rows.length; rowIndex++) {
    final row = table.rows[rowIndex];
    final repeat = rowIndex < table.headerRows
        ? '<w:trPr><w:tblHeader/></w:trPr>'
        : '';
    final cells = StringBuffer();
    for (var column = 0; column < row.length; column++) {
      final width = column < widths.length ? widths[column] : widths.last;
      cells.write(_cellXml(row[column], width));
    }
    rows.write('<w:tr>$repeat$cells</w:tr>');
  }
  return '<w:tbl>'
      '<w:tblPr>'
      '<w:tblW w:w="$contentWidth" w:type="dxa"/>'
      '<w:tblBorders>'
      '${_tableBorder('top')}${_tableBorder('left')}'
      '${_tableBorder('bottom')}${_tableBorder('right')}'
      '${_tableBorder('insideH')}${_tableBorder('insideV')}'
      '</w:tblBorders>'
      '<w:tblLayout w:type="fixed"/>'
      '<w:tblCellMar>'
      '<w:top w:w="40" w:type="dxa"/><w:left w:w="60" w:type="dxa"/>'
      '<w:bottom w:w="40" w:type="dxa"/><w:right w:w="60" w:type="dxa"/>'
      '</w:tblCellMar>'
      '</w:tblPr>'
      '<w:tblGrid>$grid</w:tblGrid>'
      '${rows.toString()}'
      '</w:tbl>';
}

String _tableBorder(String side) =>
    '<w:$side w:val="single" w:sz="4" w:space="0" w:color="$_borderColor"/>';

List<int> _columnWidths(List<double> weights, int contentWidth) {
  if (weights.isEmpty) return [contentWidth];
  final total = weights.fold<double>(0, (sum, weight) => sum + weight);
  if (total <= 0) {
    final each = (contentWidth / weights.length).round();
    return List<int>.filled(weights.length, each);
  }
  final widths = <int>[];
  var remaining = contentWidth;
  for (var index = 0; index < weights.length; index++) {
    final last = index == weights.length - 1;
    final width = last
        ? remaining
        : (contentWidth * weights[index] / total).round();
    widths.add(width);
    remaining -= width;
  }
  return widths;
}

String _cellXml(DocxCell cell, int width) {
  final shading = cell.fill == null
      ? ''
      : '<w:shd w:val="clear" w:color="auto" w:fill="${cell.fill}"/>';
  final borders = cell.thickBorder
      ? '<w:tcBorders>'
            '${_thickBorder('top')}${_thickBorder('left')}'
            '${_thickBorder('bottom')}${_thickBorder('right')}'
            '</w:tcBorders>'
      : '';
  final paragraphs = cell.text
      .split('\n')
      .map(
        (line) =>
            '<w:p>${_paragraphProps(align: cell.align, after: 0)}'
            '${line.isEmpty ? '' : _run(line, fontSize: cell.fontSize, bold: cell.bold)}'
            '</w:p>',
      )
      .join();
  return '<w:tc>'
      '<w:tcPr>'
      '<w:tcW w:w="$width" w:type="dxa"/>'
      '$borders'
      '$shading'
      '<w:vAlign w:val="center"/>'
      '</w:tcPr>'
      '$paragraphs'
      '</w:tc>';
}

String _thickBorder(String side) =>
    '<w:$side w:val="single" w:sz="18" w:space="0" w:color="000000"/>';

const String _contentTypes =
    '$xmlDeclaration'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" '
    'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/word/document.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    '<Override PartName="/word/styles.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '</Types>';

const String _rootRels =
    '$xmlDeclaration'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
    'Target="word/document.xml"/>'
    '</Relationships>';

const String _documentRels =
    '$xmlDeclaration'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
    'Target="styles.xml"/>'
    '</Relationships>';

const String _styles =
    '$xmlDeclaration'
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:docDefaults>'
    '<w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>'
    '<w:sz w:val="18"/><w:szCs w:val="18"/>'
    '<w:lang w:val="ru-RU"/>'
    '</w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="0"/></w:pPr></w:pPrDefault>'
    '</w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
    '<w:name w:val="Normal"/><w:qFormat/>'
    '</w:style>'
    '</w:styles>';
