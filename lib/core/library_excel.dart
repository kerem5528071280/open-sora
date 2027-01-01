import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../data/library_controller.dart';

/// Builds the human-readable Excel workbook mirrored to Google Drive:
///   - Beğenilenler
///   - Çalma Listeleri
///   - Son Çalınanlar
///
/// The workbook is only an export/readable copy; the versioned JSON snapshot
/// remains the source of truth for conflict-free merging between devices.
Uint8List buildLibraryWorkbook(LibraryController library) {
  final excel = Excel.createExcel();

  // Remove the default sheet after creating our own named sheets.
  final defaultName = excel.getDefaultSheet();

  void writeSheet(String name, List<String> headers, List<List<String>> rows) {
    final sheet = excel[name];
    sheet.appendRow(headers.map<CellValue?>((value) => TextCellValue(value)).toList());
    for (final row in rows) {
      sheet.appendRow(row.map<CellValue?>((value) => TextCellValue(value)).toList());
    }
    for (var c = 0; c < headers.length; c++) {
      sheet.setColumnWidth(c, headers[c].length > 16 ? 28 : (headers[c].length + 4).toDouble());
    }
  }

  String fmtDuration(Duration? d) {
    if (d == null) return '';
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  writeSheet(
    'Beğenilenler',
    ['Şarkı', 'Sanatçı', 'Albüm', 'Süre', 'Video ID'],
    [
      for (final t in library.liked)
        [t.title, t.artistLine, t.album ?? '', fmtDuration(t.duration), t.videoId],
    ],
  );

  final playlistRows = <List<String>>[];
  for (final p in library.playlists) {
    for (var i = 0; i < p.tracks.length; i++) {
      final t = p.tracks[i];
      playlistRows.add([
        p.name,
        '${i + 1}',
        t.title,
        t.artistLine,
        t.album ?? '',
        fmtDuration(t.duration),
        t.videoId,
      ]);
    }
  }
  writeSheet('Çalma Listeleri', ['Liste', 'Sıra', 'Şarkı', 'Sanatçı', 'Albüm', 'Süre', 'Video ID'], playlistRows);

  writeSheet(
    'Son Çalınanlar',
    ['Şarkı', 'Sanatçı', 'Albüm', 'Süre', 'Video ID'],
    [
      for (final t in library.recent)
        [t.title, t.artistLine, t.album ?? '', fmtDuration(t.duration), t.videoId],
    ],
  );

  if (defaultName != null && defaultName != 'Beğenilenler' && defaultName != 'Çalma Listeleri' && defaultName != 'Son Çalınanlar') {
    if (excel.tables.containsKey(defaultName)) excel.delete(defaultName);
  }

  final bytes = excel.save();
  if (bytes == null) {
    // Should never happen, but keep the method total.
    return Uint8List(0);
  }
  return Uint8List.fromList(bytes);
}
