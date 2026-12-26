/// Lyrics models and parsers: plain text, LRC, enhanced (word-timed) LRC and
/// TTML (Apple Music / Better Lyrics syllable-timed format).
library;

import 'dart:math' as math;

/// How precisely a lyrics document is timed, from worst to best.
enum LyricsSyncLevel { plain, line, word, syllable }

class LyricWord {
  const LyricWord({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.background = false,
  });

  /// Token text, usually including its trailing space.
  final String text;
  final int startMs;
  final int endMs;

  /// Background / backing vocal token.
  final bool background;

  bool get isSpace => text.trim().isEmpty;
}

class LyricLine {
  const LyricLine({
    this.time,
    this.endTime,
    required this.text,
    this.words = const [],
    this.instrumental = false,
  });

  /// Start time in milliseconds from the beginning of the song, or null for
  /// plain (unsynced) lyrics.
  final int? time;

  /// End time in milliseconds when the source provides one (TTML, richsync).
  final int? endTime;

  final String text;

  /// Word/syllable tokens with individual timings. Empty for line-synced or
  /// plain lyrics.
  final List<LyricWord> words;

  /// True for an instrumental break (timed line with no text).
  final bool instrumental;

  bool get hasWords => words.any((w) => !w.isSpace);
}

class LyricsResult {
  const LyricsResult({
    required this.lines,
    required this.source,
    this.instrumental = false,
  });

  final List<LyricLine> lines;
  final String source;
  final bool instrumental;

  bool get isSynced => lines.any((l) => l.time != null);

  bool get hasWordSync => lines.any((l) => l.hasWords);

  bool get isEmpty => lines.isEmpty;

  /// Best timing level actually present in [lines].
  LyricsSyncLevel get syncLevel => detectSyncLevel(lines);

  /// Higher is richer; useful for choosing between provider candidates.
  int get quality => syncLevel.index;
}

final RegExp _timeTag = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
final RegExp _wordTimeTag = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>');
final RegExp _metaTag = RegExp(
  r'^\[(ar|al|ti|au|by|offset|length|re|ve|tool|encoding|language):.*\]$',
  caseSensitive: false,
);

int _timeFromMatch(RegExpMatch m) {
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
  return minutes * 60000 + seconds * 1000 + millis;
}

/// Parses an LRC document. Supports plain LRC, multiple line tags per line and
/// enhanced LRC with `<mm:ss.xx>` word timestamps. Lines without a line time
/// tag become plain lines.
List<LyricLine> parseLrc(String raw) {
  final out = <LyricLine>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (_metaTag.hasMatch(line)) continue;
    final lineMatches = _timeTag.allMatches(line).toList();
    if (lineMatches.isEmpty) {
      out.add(LyricLine(text: line));
      continue;
    }
    final content = line.replaceAll(_timeTag, '').trim();
    final starts = [for (final m in lineMatches) _timeFromMatch(m)];
    final wordMatches = _wordTimeTag.allMatches(content).toList();
    if (wordMatches.isEmpty) {
      for (final start in starts) {
        out.add(LyricLine(time: start, text: content));
      }
      continue;
    }
    final words = _wordsFromLrc(content, wordMatches);
    if (words.isEmpty) {
      for (final start in starts) {
        out.add(LyricLine(time: start, text: _cleanLineText(content)));
      }
      continue;
    }
    final firstStart = starts.first;
    for (final start in starts) {
      final delta = start - firstStart;
      final shifted = delta == 0
          ? words
          : [
              for (final w in words)
                LyricWord(
                  text: w.text,
                  startMs: w.startMs + delta,
                  endMs: w.endMs + delta,
                  background: w.background,
                ),
            ];
      out.add(LyricLine(
        time: start,
        text: _cleanLineText(content.replaceAll(_wordTimeTag, '')),
        words: shifted,
      ));
    }
  }
  // Lines without time tags usually come from a mixed document; keep order stable.
  out.sort((a, b) => (a.time ?? -1).compareTo(b.time ?? -1));
  return _finalizeWordEnds(out);
}

List<LyricWord> _wordsFromLrc(String content, List<RegExpMatch> matches) {
  final words = <LyricWord>[];
  // Text before the first word tag (rare) belongs to a word starting at the tag.
  final leading = content.substring(0, matches.first.start).trim();
  for (var i = 0; i < matches.length; i++) {
    final m = matches[i];
    final start = _timeFromMatch(m);
    final textEnd = i + 1 < matches.length ? matches[i + 1].start : content.length;
    var text = content.substring(m.end, textEnd);
    if (i == 0 && leading.isNotEmpty) text = '$leading $text';
    if (text.trim().isEmpty) {
      if (words.isNotEmpty) {
        final prev = words.removeLast();
        words.add(LyricWord(
          text: '${prev.text}$text',
          startMs: prev.startMs,
          endMs: prev.endMs,
          background: prev.background,
        ));
      }
      continue;
    }
    words.add(LyricWord(text: text, startMs: start, endMs: 0));
  }
  return words;
}

/// Fills missing word end times using the next word (or a short natural
/// duration for the last word of a line).
List<LyricLine> finalizeLyricTimes(List<LyricLine> lines) => _finalizeWordEnds(lines);

List<LyricLine> _finalizeWordEnds(List<LyricLine> lines) {
  final out = <LyricLine>[];
  for (var li = 0; li < lines.length; li++) {
    final line = lines[li];
    if (line.words.isEmpty) {
      out.add(line);
      continue;
    }
    final nextLine = li + 1 < lines.length ? lines[li + 1].time : null;
    final aligned = _alignWordsToLine(line.words, line.text);
    final words = <LyricWord>[];
    for (var i = 0; i < aligned.length; i++) {
      final w = aligned[i];
      var end = w.endMs;
      if (end <= w.startMs) {
        if (i + 1 < aligned.length && aligned[i + 1].startMs > w.startMs) {
          end = aligned[i + 1].startMs;
        } else {
          final natural = math.max(350, w.text.trim().runes.length * 110);
          end = w.startMs + natural;
          if (i == aligned.length - 1 && nextLine != null && nextLine > w.startMs && nextLine < end) {
            end = nextLine;
          }
        }
      }
      words.add(LyricWord(text: w.text, startMs: w.startMs, endMs: end, background: w.background));
    }
    out.add(LyricLine(
      time: line.time,
      endTime: line.endTime,
      text: line.text,
      words: List.unmodifiable(words),
      instrumental: line.instrumental,
    ));
  }
  return out;
}

/// Restores spaces between tokens for providers that send word/syllable tokens
/// without trailing whitespace (e.g. LiriQo Apple Music: ["I", "can't", ...])
/// by matching each token against the line text in order.
List<LyricWord> _alignWordsToLine(List<LyricWord> words, String lineText) {
  if (words.isEmpty) return words;
  final target = lineText.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (target.isEmpty) return words;
  final lowerTarget = target.toLowerCase();
  final spaced = target.contains(' ');
  final out = <LyricWord>[];
  var cursor = 0;
  var failed = false;
  for (final w in words) {
    final core = w.text.trim();
    if (core.isEmpty) {
      if (out.isNotEmpty) {
        final prev = out.removeLast();
        out.add(LyricWord(text: '${prev.text}${w.text}', startMs: prev.startMs, endMs: prev.endMs, background: prev.background));
      }
      continue;
    }
    var text = w.text;
    final prevEndsWithSpace = out.isNotEmpty && RegExp(r'\s$').hasMatch(out.last.text);
    if (!failed) {
      var idx = target.indexOf(core, cursor);
      if (idx < 0) idx = lowerTarget.indexOf(core.toLowerCase(), cursor);
      if (idx >= 0) {
        final gap = target.substring(cursor, idx);
        if (gap.isNotEmpty && gap.trim().isEmpty && !prevEndsWithSpace && !RegExp(r'^\s').hasMatch(text)) {
          text = ' $text';
        }
        cursor = idx + core.length;
      } else {
        failed = true;
      }
    }
    if (failed && spaced && !prevEndsWithSpace && !RegExp(r'^\s').hasMatch(text)) {
      text = ' $text';
    }
    out.add(LyricWord(text: text, startMs: w.startMs, endMs: w.endMs, background: w.background));
  }
  return out;
}

String _cleanLineText(String input) => input.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Converts plain multiline lyrics into unsynced lines, dropping empty lines at ends.
List<LyricLine> plainToLines(String raw) => raw
    .split(RegExp(r'\r?\n'))
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => LyricLine(text: l))
    .toList();

// ---------------------------------------------------------------------------
// TTML (W3C timed text, Apple Music style; used by Better Lyrics and LiriQo)
// ---------------------------------------------------------------------------

final RegExp _ttmlFloat = RegExp(r'^(\d+(?:\.\d+)?)(ms|s|m)?$');

/// Parses a TTML clock time (`HH:MM:SS.mmm`, `M:SS.mmm`) or offset time
/// (`12.5s`, `1250ms`) into milliseconds.
int? parseTtmlTime(String? raw) {
  if (raw == null) return null;
  final text = raw.trim().replaceAll(',', '.');
  if (text.isEmpty) return null;
  if (text.contains(':')) {
    final parts = text.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    var seconds = 0.0;
    for (final p in parts) {
      final v = double.tryParse(p.trim());
      if (v == null) return null;
      seconds = seconds * 60 + v;
    }
    return (seconds * 1000).round();
  }
  final m = _ttmlFloat.firstMatch(text.toLowerCase());
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null) return null;
  switch (m.group(2)) {
    case 'ms':
      return v.round();
    case 'm':
      return (v * 60000).round();
    case 's':
    default:
      return (v * 1000).round();
  }
}

String _decodeXmlEntities(String text) {
  if (!text.contains('&')) return text;
  return text.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final entity = m.group(1)!;
    final lower = entity.toLowerCase();
    if (lower.startsWith('#x')) {
      final code = int.tryParse(entity.substring(2), radix: 16);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    }
    if (lower.startsWith('#')) {
      final code = int.tryParse(entity.substring(1));
      return code == null ? m.group(0)! : String.fromCharCode(code);
    }
    switch (lower) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
      case 'nbsp':
        return ' ';
      default:
        return m.group(0)!;
    }
  });
}

String? _xmlAttr(String attrs, String name) {
  final re = RegExp(
    '(?:^|\\s)${RegExp.escape(name)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
  );
  final m = re.firstMatch(attrs);
  if (m == null) return null;
  return m.group(1) ?? m.group(2);
}

class _TtmlFrame {
  _TtmlFrame({this.startMs, this.endMs, required this.background});

  final int? startMs;
  final int? endMs;
  final bool background;
  final StringBuffer buffer = StringBuffer();

  bool get timed => startMs != null;
}

/// Parses a TTML document into timed lines. Supports per-word `<span>` timings,
/// nested background-vocal spans (`ttm:role="x-bg"`), `<br/>`, XML entities and
/// both clock and offset time expressions.
List<LyricLine> parseTtmlLines(String xml) {
  final out = <LyricLine>[];
  final paragraphRe = RegExp(r'<p\b([^>]*)>([\s\S]*?)</p\s*>', caseSensitive: false);
  final tagRe = RegExp(r'<[^>]+>');
  for (final pm in paragraphRe.allMatches(xml)) {
    final attrs = pm.group(1) ?? '';
    final inner = pm.group(2) ?? '';
    final lineBegin = parseTtmlTime(_xmlAttr(attrs, 'begin'));
    final lineEnd = parseTtmlTime(_xmlAttr(attrs, 'end'));

    final frames = <_TtmlFrame>[];
    final words = <LyricWord>[];
    final loose = StringBuffer();
    final pendingLeading = StringBuffer();

    void appendToLastWord(String text) {
      if (words.isEmpty || text.isEmpty) return;
      final prev = words.removeLast();
      words.add(LyricWord(
        text: '${prev.text}$text',
        startMs: prev.startMs,
        endMs: prev.endMs,
        background: prev.background,
      ));
    }

    /// Text outside any timed span is spacing/punctuation between words (TTML
    /// usually puts word spaces between `</span> <span>` rather than inside).
    void addGapText(String text) {
      loose.write(text);
      if (text.isEmpty) return;
      final decoded = _decodeXmlEntities(text);
      if (text.trim().isEmpty) {
        if (words.isNotEmpty && !RegExp(r'\s$').hasMatch(words.last.text)) {
          appendToLastWord(' ');
        }
      } else {
        final normalized = decoded.replaceAll(RegExp(r'\s+'), ' ');
        if (words.isNotEmpty) {
          appendToLastWord(normalized);
        } else {
          pendingLeading.write(normalized.trim());
        }
      }
    }

    void addText(String text) {
      if (frames.isNotEmpty && frames.last.timed) {
        frames.last.buffer.write(text);
      } else if (frames.isNotEmpty) {
        // Inside an untimed wrapper (e.g. background vocals); keep order for
        // when the wrapper closes.
        frames.last.buffer.write(text);
      } else {
        addGapText(text);
      }
    }

    void closeFrame() {
      final frame = frames.removeLast();
      final raw = frame.buffer.toString();
      if (frame.timed) {
        if (raw.trim().isEmpty) {
          if (raw.isNotEmpty) {
            if (words.isNotEmpty) {
              appendToLastWord(_decodeXmlEntities(raw));
            } else {
              pendingLeading.write(raw);
            }
          }
        } else {
          var text = _decodeXmlEntities(raw);
          if (pendingLeading.isNotEmpty) {
            text = '${pendingLeading.toString()}$text';
            pendingLeading.clear();
          }
          words.add(LyricWord(
            text: text,
            startMs: frame.startMs!,
            endMs: frame.endMs ?? frame.startMs!,
            background: frame.background,
          ));
        }
      } else if (frames.isNotEmpty) {
        // Untimed span nested in a timed word: its text is part of that word.
        frames.last.buffer.write(raw);
      } else {
        // Untimed wrapper (e.g. ttm:role="x-bg"): nested timed spans already
        // produced words; its own raw text is the spacing/punctuation between
        // them (or untimed background text attached to the previous word).
        addGapText(raw);
      }
    }

    var cursor = 0;
    for (final m in tagRe.allMatches(inner)) {
      if (m.start > cursor) addText(inner.substring(cursor, m.start));
      cursor = m.end;
      final tag = m.group(0)!;
      final lower = tag.toLowerCase();
      if (lower.startsWith('</')) {
        if (lower.startsWith('</span') && frames.isNotEmpty) closeFrame();
        continue;
      }
      if (lower.startsWith('<br')) {
        addText(' ');
        continue;
      }
      if (lower.startsWith('<span')) {
        final spanAttrs = tag.length > 6 ? tag.substring(5, tag.length - 1) : '';
        final begin = parseTtmlTime(_xmlAttr(spanAttrs, 'begin'));
        final end = parseTtmlTime(_xmlAttr(spanAttrs, 'end'));
        final role = (_xmlAttr(spanAttrs, 'ttm:role') ?? _xmlAttr(spanAttrs, 'role') ?? '').toLowerCase();
        final parentBg = frames.isNotEmpty && frames.last.background;
        frames.add(_TtmlFrame(
          startMs: begin,
          endMs: end,
          background: parentBg || role == 'x-bg',
        ));
        continue;
      }
      // Other inline tags are transparent; their text is collected as usual.
    }
    if (cursor < inner.length) addText(inner.substring(cursor));
    while (frames.isNotEmpty) {
      closeFrame();
    }

    // Normalize word times.
    final fixedWords = <LyricWord>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      var end = w.endMs;
      if (end <= w.startMs) {
        if (i + 1 < words.length && words[i + 1].startMs > w.startMs) {
          end = words[i + 1].startMs;
        } else {
          end = w.startMs + 120;
        }
      }
      fixedWords.add(LyricWord(text: w.text, startMs: w.startMs, endMs: end, background: w.background));
    }

    var text = _decodeXmlEntities(loose.toString());
    if (fixedWords.isNotEmpty) {
      text = fixedWords.map((w) => w.text).join();
    }
    text = _cleanLineText(text);
    final begin = lineBegin ?? (fixedWords.isNotEmpty ? fixedWords.first.startMs : null);
    if (begin == null) continue;
    if (text.isEmpty) {
      final end = lineEnd ?? begin;
      if (end > begin) {
        out.add(LyricLine(time: begin, endTime: end, text: '', instrumental: true));
      }
      continue;
    }
    var end = lineEnd ?? (fixedWords.isNotEmpty ? fixedWords.last.endMs : null);
    if (end != null && end <= begin) end = null;
    out.add(LyricLine(
      time: begin,
      endTime: end,
      text: text,
      words: fixedWords.isEmpty ? const [] : List.unmodifiable(fixedWords),
    ));
  }
  out.sort((a, b) => (a.time ?? 0).compareTo(b.time ?? 0));
  return _finalizeWordEnds(out);
}

// ---------------------------------------------------------------------------
// Helpers used by the renderer
// ---------------------------------------------------------------------------

bool _endsWithSpace(String s) => s.isNotEmpty && RegExp(r'\s$').hasMatch(s);
bool _startsWithSpace(String s) => s.isNotEmpty && RegExp(r'^\s').hasMatch(s);

/// Detects the best sync level present in [lines].
///
/// English words normally carry a trailing or leading space between tokens;
/// consecutive tokens with no whitespace between them are syllables/characters
/// of the same word (Apple Music TTML, KRC etc.).
LyricsSyncLevel detectSyncLevel(List<LyricLine> lines) {
  if (!lines.any((l) => l.time != null)) return LyricsSyncLevel.plain;
  var hasWords = false;
  for (final line in lines) {
    if (!line.hasWords) continue;
    hasWords = true;
    final words = line.words.where((w) => !w.isSpace).toList();
    for (var i = 1; i < words.length; i++) {
      final prev = words[i - 1];
      final cur = words[i];
      if (!_endsWithSpace(prev.text) && !_startsWithSpace(cur.text)) {
        return LyricsSyncLevel.syllable;
      }
    }
  }
  return hasWords ? LyricsSyncLevel.word : LyricsSyncLevel.line;
}

/// End time for line [index] in milliseconds, derived from explicit end times,
/// the next line or [trackDurationMs].
int lineEndMs(List<LyricLine> lines, int index, {int? trackDurationMs}) {
  final line = lines[index];
  final start = line.time ?? 0;
  final next = index + 1 < lines.length ? lines[index + 1].time : null;
  int? end = line.endTime;
  if (end == null && line.words.isNotEmpty) {
    end = line.words.last.endMs;
  }
  if (end == null || end <= start) {
    if (next != null && next > start) {
      end = next;
    } else if (trackDurationMs != null && trackDurationMs > start) {
      end = trackDurationMs;
    } else {
      end = start + _naturalSingingMs(line.text);
    }
  }
  if (next != null && next > start && end > next) end = next;
  if (trackDurationMs != null && trackDurationMs > start && end > trackDurationMs) {
    end = trackDurationMs;
  }
  return end;
}

int _naturalSingingMs(String text) => (text.runes.length * 115).clamp(1800, 9000).toInt();

/// Returns timed tokens for [line]. Word/syllable-timed lines return their own
/// tokens; line-timed lines get per-word timings interpolated across the line
/// so karaoke highlighting flows word by word even with plain LRC data.
List<LyricWord> wordTimeline(
  LyricLine line, {
  required int lineStartMs,
  required int lineEndMs,
}) {
  if (line.words.isNotEmpty) return line.words;
  final text = line.text;
  if (text.trim().isEmpty) return const [];
  final tokens = RegExp(r'\S+\s*').allMatches(text).map((m) => m.group(0)!).toList();
  if (tokens.isEmpty) return const [];
  final span = lineEndMs > lineStartMs ? lineEndMs - lineStartMs : _naturalSingingMs(text);
  final natural = math.min(span, _naturalSingingMs(text));
  final totalWeight = tokens.fold<int>(0, (sum, t) => sum + math.max(1, t.trim().runes.length));
  final out = <LyricWord>[];
  var cursor = lineStartMs;
  var consumed = 0;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    final weight = math.max(1, token.trim().runes.length);
    final isLast = i == tokens.length - 1;
    int end;
    if (isLast) {
      end = lineStartMs + natural;
    } else {
      consumed += weight;
      end = lineStartMs + (natural * consumed / totalWeight).round();
    }
    if (end <= cursor) end = cursor + 80;
    out.add(LyricWord(text: token, startMs: cursor, endMs: end));
    cursor = end;
  }
  return out;
}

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

/// Drops leading credit lines ("Lyrics by: ...", "Composed by: ...") that some
/// providers (notably QQ Music) put at the top of timed lyrics.
List<LyricLine> filterCreditLines(List<LyricLine> lines) {
  final creditRe = RegExp(
    r'^\s*(lyrics|lyricist|composed|composer|arranged|arranger|written|writer|produced|producer|executive producer|mixed|mixing|mastered|mastering|recorded|recording|engineer(?:ed)?|vocals?|vocal director|background vocals?|guitar|bass|drums?|keyboards?|piano|strings|music|sound|studio|label|publisher|copyright|phonographic|op\b|作词|作曲|编曲|制作|混音|母带|和声|录音|监制|出品)\b.*?(by\b|[:：])',
    caseSensitive: false,
  );
  var cut = 0;
  while (cut < lines.length && cut < 10) {
    final line = lines[cut];
    if (!line.instrumental && creditRe.hasMatch(line.text)) {
      cut++;
      continue;
    }
    break;
  }
  if (cut == 0) return lines;
  return lines.sublist(cut);
}
