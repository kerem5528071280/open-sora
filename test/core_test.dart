import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/core/cover_palette.dart';
import 'package:opensora/core/format.dart';
import 'package:opensora/core/lyrics.dart';

void main() {
  group('format helpers', () {
    test('formatDuration', () {
      expect(formatDuration(null), '--:--');
      expect(formatDuration(const Duration(seconds: 0)), '0:00');
      expect(formatDuration(const Duration(minutes: 4, seconds: 7)), '4:07');
      expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    });

    test('parseClock', () {
      expect(parseClock('4:22'), const Duration(minutes: 4, seconds: 22));
      expect(parseClock('1:02:03'), const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(parseClock('nope'), isNull);
      expect(parseClock(null), isNull);
    });

    test('cleanText', () {
      expect(cleanText('  a\u00a0b \t c  '), 'a b c');
      expect(cleanText('a\u200bb'), 'ab');
    });
  });

  group('lyrics', () {
    test('parseLrc expands multi-tag lines and sorts', () {
      final lines = parseLrc('[ar:Someone]\n[00:10.00][00:30.5]Chorus\n[00:05]Intro\n');
      expect(lines.map((l) => l.text), ['Intro', 'Chorus', 'Chorus']);
      expect(lines.map((l) => l.time), [5000, 10000, 30500]);
    });

    test('activeLyricIndex picks latest synced line', () {
      final lines = parseLrc('[00:05]a\n[00:10]b\n[00:20]c');
      expect(activeLyricIndex(lines, 0), -1);
      expect(activeLyricIndex(lines, 5000), 0);
      expect(activeLyricIndex(lines, 19999), 1);
      expect(activeLyricIndex(lines, 20000), 2);
    });

    test('parseLrc reads enhanced word timings', () {
      final lines = parseLrc(
        '[ar:Someone]\n'
        '[00:10.00]<00:10.00>Hello <00:10.50>world <00:11.20>again\n'
        '[00:14.00]Next line',
      );
      expect(lines.length, 2);
      expect(lines[0].text, 'Hello world again');
      expect(lines[0].time, 10000);
      expect(lines[0].words.length, 3);
      expect(lines[0].words.map((w) => w.text), ['Hello ', 'world ', 'again']);
      expect(lines[0].words.map((w) => w.startMs), [10000, 10500, 11200]);
      expect(lines[0].words[0].endMs, 10500);
      expect(lines[0].words[1].endMs, 11200);
      // Last word gets a natural duration instead of stretching to the next line.
      expect(lines[0].words[2].endMs, 11750);
      expect(detectSyncLevel(lines), LyricsSyncLevel.word);
      expect(lines[1].words, isEmpty);
    });

    test('detectSyncLevel distinguishes plain, line, word and syllable', () {
      expect(detectSyncLevel(plainToLines('a\nb')), LyricsSyncLevel.plain);
      expect(detectSyncLevel(parseLrc('[00:01]a\n[00:02]b')), LyricsSyncLevel.line);
      expect(
        detectSyncLevel(parseLrc('[00:01]<00:01>a <00:02>b')),
        LyricsSyncLevel.word,
      );
      expect(
        detectSyncLevel(parseLrc('[00:01]<00:01>Hel<00:01.4>lo <00:02>world')),
        LyricsSyncLevel.syllable,
      );
    });

    test('parseTtmlLines handles word spans, entities, background vocals and instrumental breaks', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml"><body><div>
<p begin="00:00:18.234" end="00:00:21.891">
  <span begin="00:00:18.234" end="00:00:18.567">The </span>
  <span begin="00:00:18.567" end="00:00:18.901">club &amp; </span>
  <span begin="00:00:18.901" end="00:00:19.234">isn&apos;t</span>
  <span ttm:role="x-bg"><span begin="00:00:19.500" end="00:00:20.000">(echo)</span></span>
</p>
<p begin="0:22.000" end="0:24.500"><span begin="0:22.000" end="0:22.500">Hel</span><span begin="0:22.500" end="0:23.000">lo </span><span begin="0:23.000" end="0:24.000">world</span></p>
<p begin="0:25.000" end="0:28.000"></p>
</div></body></tt>''';
      final lines = parseTtmlLines(xml);
      expect(lines.length, 3);
      expect(lines[0].time, 18234);
      expect(lines[0].endTime, 21891);
      expect(lines[0].text, "The club & isn't (echo)");
      expect(lines[0].words.length, 4);
      expect(lines[0].words[1].text, 'club & ');
      expect(lines[0].words[3].background, isTrue);
      expect(lines[1].time, 22000);
      expect(lines[1].text, 'Hello world');
      expect(lines[1].words.length, 3);
      expect(lines[1].words[0].endMs, 22500);
      expect(lines[2].instrumental, isTrue);
      expect(lines[2].time, 25000);
      expect(detectSyncLevel(lines), LyricsSyncLevel.syllable);
    });

    test('parseTtmlTime accepts clock and offset formats', () {
      expect(parseTtmlTime('00:01:30.500'), 90500);
      expect(parseTtmlTime('1:16.656'), 76656);
      expect(parseTtmlTime('12.5s'), 12500);
      expect(parseTtmlTime('1250ms'), 1250);
      expect(parseTtmlTime('oops'), isNull);
    });

    test('wordTimeline interpolates line-synced lyrics word by word', () {
      const line = LyricLine(time: 1000, text: 'one two three');
      final words = wordTimeline(line, lineStartMs: 1000, lineEndMs: 8000);
      expect(words.length, 3);
      expect(words.map((w) => w.text), ['one ', 'two ', 'three']);
      expect(words.first.startMs, 1000);
      expect(words.first.endMs, words[1].startMs);
      expect(words[1].endMs, words[2].startMs);
      // Natural singing duration (1800 ms) is shorter than the 7 s gap.
      expect(words.last.endMs, 2800);
    });

    test('wordTimeline keeps provided word timings', () {
      final line = parseLrc('[00:01.00]<00:01.00>a <00:01.40>b').first;
      final words = wordTimeline(line, lineStartMs: 1000, lineEndMs: 9000);
      expect(words.map((w) => w.startMs), [1000, 1400]);
      expect(words[0].endMs, 1400);
    });

    test('lineEndMs derives the end from the next line or track duration', () {
      final lines = parseLrc('[00:01]a\n[00:05]b');
      expect(lineEndMs(lines, 0), 5000);
      expect(lineEndMs(lines, 1, trackDurationMs: 9000), 9000);
      expect(lineEndMs(lines, 1), greaterThan(5000));
      final closed = parseTtmlLines('<p begin="1:00.000" end="1:04.000"><span begin="1:00.000" end="1:02.000">x</span></p>');
      expect(lineEndMs(closed, 0), 64000);
    });

    test('filterCreditLines drops leading provider credits only', () {
      final lines = parseLrc(
        '[00:00.90]Lyrics by：Hakan Aydın\n'
        '[00:01.59]Composed by：Hakan Aydın\n'
        '[00:02.34]Arranged by：Narco\n'
        '[00:03.50]Dalıyo\' gözlerim\n'
        '[00:05.00]Lyrics by me (actual verse)\n',
      );
      final filtered = filterCreditLines(lines);
      expect(filtered.map((l) => l.text), ['Dalıyo\' gözlerim', 'Lyrics by me (actual verse)']);
    });

    test('CoverPalette extracts distinct accents and dark/glow palettes', () {
      // 3x3 RGBA image: mostly deep red with some blue and amber pixels.
      final bytes = <int>[];
      void add(int r, int g, int b) => bytes.addAll([r, g, b, 255]);
      for (var i = 0; i < 6; i++) {
        add(180, 20, 30);
      }
      add(20, 60, 210);
      add(20, 60, 210);
      add(240, 170, 30);
      final palette = CoverPalette.colorsFromRgba(Uint8List.fromList(bytes));
      expect(palette, isNotNull);
      expect(palette!.background.length, 3);
      expect(palette.glows.length, 4);
      // Background stops are dark, glows are brighter.
      for (final c in palette.background) {
        expect(c.computeLuminance(), lessThan(0.35));
      }
      expect(palette.glows.first.computeLuminance(), greaterThan(palette.background.first.computeLuminance()));
    });

    test('CoverPalette falls back to brand hues for grayscale art', () {
      final bytes = <int>[];
      for (var i = 0; i < 16; i++) {
        bytes.addAll([120, 120, 120, 255]);
      }
      final palette = CoverPalette.colorsFromRgba(Uint8List.fromList(bytes));
      expect(palette, isNotNull);
      final bg = palette!.background;
      expect(bg.first, isNot(bg[1]));
      expect(CoverPalette.colorsFromRgba(Uint8List(0)), isNull);
    });
  });
}
