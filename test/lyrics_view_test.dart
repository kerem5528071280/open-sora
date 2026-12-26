import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/core/lyrics.dart';
import 'package:opensora/ui/widgets/lyrics_view.dart';

LyricsResult _sample() => const LyricsResult(
      source: 'Test Kaynağı',
      lines: [
        LyricLine(
          time: 1000,
          endTime: 3000,
          text: 'Hello world',
          words: [
            LyricWord(text: 'Hello ', startMs: 1000, endMs: 2000),
            LyricWord(text: 'world', startMs: 2000, endMs: 3000),
          ],
        ),
        LyricLine(
          time: 4000,
          endTime: 6200,
          text: 'Second line here',
          words: [
            LyricWord(text: 'Second ', startMs: 4000, endMs: 4800),
            LyricWord(text: 'line ', startMs: 4800, endMs: 5500),
            LyricWord(text: 'here', startMs: 5500, endMs: 6200),
          ],
        ),
        LyricLine(time: 8000, text: 'Line level flow'),
      ],
    );

void main() {
  testWidgets('LyricsView shows live toolbar, offset control and seek at phone width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final lyrics = _sample();
    var position = const Duration(milliseconds: 1500);
    var offset = Duration.zero;
    int? seeked;
    late StateSetter rebuild;

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return LyricsView(
              lyrics: lyrics,
              position: position,
              duration: const Duration(seconds: 30),
              offset: offset,
              onOffsetChanged: (value) => setState(() => offset = value),
              onSeek: (ms) => setState(() => seeked = ms),
              onDark: true,
            );
          },
        ),
      ),
    ));
    await tester.pump();

    // Toolbar: real sync level, source, offset.
    expect(find.text('Kelime kelime'), findsOneWidget);
    expect(find.text('Test Kaynağı'), findsOneWidget);
    expect(find.text('0.0 sn'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Offset +0.2s then reset by tapping the value.
    await tester.tap(find.byTooltip('Sözleri geriye al (+0.2 sn)'));
    await tester.pump();
    expect(offset, const Duration(milliseconds: 200));
    expect(find.text('+0.2 sn'), findsOneWidget);
    await tester.tap(find.byTooltip('Söz kayması — sıfırlamak için dokun'));
    await tester.pump();
    expect(offset, Duration.zero);
    expect(find.text('0.0 sn'), findsOneWidget);

    // Tapping an inactive line seeks to its start.
    await tester.tap(find.text('Line level flow'));
    await tester.pump();
    expect(seeked, 8000);

    // Advancing the position promotes the next line to the painted karaoke
    // view and auto-scrolls without throwing.
    rebuild(() => position = const Duration(milliseconds: 4650));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('Second line here'), findsNothing); // active => CustomPaint
    expect(find.text('Line level flow'), findsOneWidget);

    // Line-level lyrics still flow word by word through synthetic timings.
    rebuild(() => position = const Duration(milliseconds: 8300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('Line level flow'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('LyricsView handles plain lyrics and the follow-live button', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var position = const Duration(milliseconds: 1000);
    late StateSetter rebuild;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return LyricsView(
              lyrics: LyricsResult(source: 'Düz', lines: plainToLines('Birinci satır\nİkinci satır\nÜçüncü satır')),
              position: position,
              onDark: true,
            );
          },
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Düz metin'), findsOneWidget);
    expect(find.text('0.0 sn'), findsNothing); // offset hidden for unsynced lyrics
    expect(find.text('İkinci satır'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Synced lyrics: dragging the list shows the "follow live" pill, and tapping
    // it resumes following.
    rebuild(() => position = const Duration(milliseconds: 8300));
    await tester.pump();
    // Rebuild with synced content.
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SizedBox(
          height: 780,
          child: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return LyricsView(
                lyrics: _sample(),
                position: position,
                duration: const Duration(seconds: 30),
                onSeek: (_) {},
                onDark: true,
              );
            },
          ),
        ),
      ),
    ));
    await tester.pump();
    final scrollable = find.byType(SingleChildScrollView);
    expect(scrollable, findsOneWidget);
    await tester.drag(scrollable, const Offset(0, 160));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Canlı akışa dön'), findsOneWidget);
    await tester.tap(find.text('Canlı akışa dön'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Canlı akışa dön'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('playing clock interpolates between position updates at frame rate', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final lyrics = _sample();

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: LyricsView(
          lyrics: lyrics,
          position: const Duration(milliseconds: 1500),
          duration: const Duration(seconds: 30),
          playing: true,
          onSeek: (_) {},
          onDark: true,
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Second line here'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // No new `position` prop is supplied; the ticker advances the clock inside
    // the widget. After ~2.6 s the active line must move from line 0 to line 1.
    for (var i = 0; i < 170; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Second line here'), findsNothing); // active => painted
    expect(find.text('Line level flow'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
