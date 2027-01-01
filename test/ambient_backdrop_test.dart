import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/ui/widgets/ambient_backdrop.dart';

void main() {
  testWidgets('AmbientBackdrop runs effects and stops cleanly when disabled', (tester) async {
    Widget build(bool effects) => MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: AmbientBackdrop(
              trackId: 'test-track',
              thumbnail: '',
              fallbackGradient: const LinearGradient(
                colors: [Color(0xFF2B1B5A), Color(0xFF6D2E6B), Color(0xFF120E1C)],
              ),
              playing: true,
              effectsEnabled: effects,
            ),
          ),
        );

    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);

    // Toggling effects off removes the animated painter and stops the ticker.
    await tester.pumpWidget(build(false));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('AmbientBackdrop reacts to desktop pointer hover', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: AmbientBackdrop(
            trackId: 'pointer-track',
            thumbnail: '',
            fallbackGradient: const LinearGradient(
              colors: [Color(0xFF2B1B5A), Color(0xFF6D2E6B), Color(0xFF120E1C)],
            ),
            playing: true,
            effectsEnabled: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(20, 20));
    addTearDown(gesture.removePointer);
    await gesture.moveTo(const Offset(320, 180));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.takeException(), isNull);

    await gesture.moveTo(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
