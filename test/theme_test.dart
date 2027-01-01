import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/ui/theme.dart';

void main() {
  test('desktop build uses the Adwaita palette and system theme default', () {
    if (!isAdwaitaDesktop) return;
    final light = buildAppTheme(Brightness.light);
    final dark = buildAppTheme(Brightness.dark);
    expect(light.colorScheme.primary, kAdwaitaBlue);
    expect(light.scaffoldBackgroundColor, const Color(0xFFFAFAFA));
    expect(light.appBarTheme.backgroundColor, const Color(0xFFEBEBEB));
    expect(dark.colorScheme.primary, kAdwaitaBlue);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF222226));
    expect(dark.appBarTheme.backgroundColor, const Color(0xFF2D2D31));
    expect(light.filledButtonTheme.style?.shape?.resolve({}), RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)));
  });
}
