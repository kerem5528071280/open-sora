import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/ui/widgets/desktop_motion.dart';

void main() {
  test('DesktopMotion follows the host desktop platform', () {
    expect(DesktopMotion.isEnabled, Platform.isLinux || Platform.isWindows);
  });

  testWidgets('DesktopTilt handles pointer hover and exit without errors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 180,
            height: 180,
            child: DesktopTilt(
              child: SizedBox(key: Key('tilt-child'), width: 180, height: 180),
            ),
          ),
        ),
      ),
    );
    if (!DesktopMotion.isEnabled) return;
    expect(find.byType(AnimatedContainer), findsOneWidget);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    final center = tester.getCenter(find.byKey(const Key('tilt-child')));
    await gesture.moveTo(center + const Offset(55, -35));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);

    await gesture.moveTo(const Offset(2, 2));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.takeException(), isNull);
  });

  testWidgets('DesktopTilt is a plain pass-through when disabled', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: DesktopTilt(
          enabled: false,
          child: SizedBox(key: Key('plain-child'), width: 80, height: 80),
        ),
      ),
    );
    expect(find.byKey(const Key('plain-child')), findsOneWidget);
    expect(find.byType(AnimatedContainer), findsNothing);
  });
}
