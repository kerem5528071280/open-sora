import 'package:flutter_test/flutter_test.dart';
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
  });
}
