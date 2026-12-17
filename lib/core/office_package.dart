import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Собирает OOXML-пакет (DOCX/XLSX) из XML-частей.
Uint8List encodeOfficePackage(Map<String, String> parts) {
  final archive = Archive();
  for (final entry in parts.entries) {
    archive.add(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Экранирует текст для текстового узла или атрибута XML.
String escapeXml(String value) {
  return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// Стандартный заголовок XML-части OOXML.
const String xmlDeclaration =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

/// MIME-тип документа Word (.docx).
const String docxMimeType =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

/// MIME-тип таблицы Excel (.xlsx).
const String xlsxMimeType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
