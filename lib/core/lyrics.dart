/// Lyrics models + LRC parser.
library;

class LyricLine {
  const LyricLine({this.time, required this.text});

  /// Milliseconds from the start of the song, or null for plain (unsynced) lyrics.
  final int? time;
  final String text;
}

class LyricsResult {
  const LyricsResult({required this.lines, required this.source, this.instrumental = false});

  final List<LyricLine> lines;
  final String source;
  final bool instrumental;

  bool get isSynced => lines.any((l) => l.time != null);

  bool get isEmpty => lines.isEmpty;
}

final RegExp _timeTag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
final RegExp _metaTag = RegExp(r'^\[(ar|al|ti|au|by|offset|length|re|ve):.*\]$', caseSensitive: false);

/// Parses an LRC document. Supports multiple time tags per line, `[mm:ss.xx]`
/// and `[mm:ss:xxx]` variants. Lines without a time tag become plain lines.
List<LyricLine> parseLrc(String raw) {
  final out = <LyricLine>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (_metaTag.hasMatch(line)) continue;
    final matches = _timeTag.allMatches(line).toList();
    if (matches.isEmpty) {
      out.add(LyricLine(text: line));
      continue;
    }
    final text = line.replaceAll(_timeTag, '').trim();
    for (final m in matches) {
      final minutes = int.parse(m.group(1)!);
      final seconds = int.parse(m.group(2)!);
      final fraction = m.group(3);
      var millis = 0;
      if (fraction != null) {
        if (fraction.length == 1) {
          millis = int.parse(fraction) * 100;
        } else if (fraction.length == 2) {
          millis = int.parse(fraction) * 10;
        } else {
          millis = int.parse(fraction);
        }
      }
      out.add(LyricLine(time: minutes * 60000 + seconds * 1000 + millis, text: text));
    }
  }
  out.sort((a, b) => (a.time ?? -1).compareTo(b.time ?? -1));
  return out;
}

/// Converts plain multiline lyrics into unsynced lines, dropping empty lines at ends.
List<LyricLine> plainToLines(String raw) => raw
    .split(RegExp(r'\r?\n'))
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => LyricLine(text: l))
    .toList();

/// Index of the line active at [positionMs], or -1 when none.
int activeLyricIndex(List<LyricLine> lines, int positionMs) {
  var result = -1;
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].time;
    if (t == null) continue;
    if (t <= positionMs) {
      result = i;
    } else {
      break;
    }
  }
  return result;
}
