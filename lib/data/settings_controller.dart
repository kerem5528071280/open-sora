import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs) {
    _quality = AudioQuality.values[(_prefs.getInt('quality') ?? AudioQuality.high.index).clamp(0, AudioQuality.values.length - 1)];
    _hl = _prefs.getString('hl') ?? 'tr';
    _gl = _prefs.getString('gl') ?? 'TR';
    _autoplayRadio = _prefs.getBool('autoplayRadio') ?? true;
    _useYtDlp = _prefs.getBool('useYtDlp') ?? true;
    // GNOME desktop builds follow the system Adwaita light/dark preference by
    // default; mobile keeps the dark-first look.
    final defaultTheme =
        (Platform.isLinux || Platform.isWindows) ? ThemeMode.system : ThemeMode.dark;
    _themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == _prefs.getString('themeMode'),
      orElse: () => defaultTheme,
    );
    _lyricsOffsetMs = (_prefs.getInt('lyricsOffsetMs') ?? 0).clamp(-10000, 10000);
    _visualEffects = _prefs.getBool('visualEffects') ?? true;
  }

  final SharedPreferences _prefs;

  late AudioQuality _quality;
  late String _hl;
  late String _gl;
  late bool _autoplayRadio;
  late bool _useYtDlp;
  late ThemeMode _themeMode;
  late int _lyricsOffsetMs;
  late bool _visualEffects;

  AudioQuality get quality => _quality;
  String get hl => _hl;
  String get gl => _gl;
  bool get autoplayRadio => _autoplayRadio;
  bool get useYtDlp => _useYtDlp;
  ThemeMode get themeMode => _themeMode;

  /// Positive values delay lyric highlighting (lyrics show later), negative
  /// values show them earlier. Persisted across sessions.
  int get lyricsOffsetMs => _lyricsOffsetMs;

  /// Whether ambient now-playing visuals (aurora, glow, particles, motion)
  /// are enabled. Can be toggled from the player top bar and Settings.
  bool get visualEffects => _visualEffects;

  bool get isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// Linux/Windows builds include extra pointer-reactive desktop motion
  /// (parallax aurora, 3D hover cards, richer page transitions).
  bool get hasDesktopMotion => Platform.isLinux || Platform.isWindows;

  static const Map<String, String> languages = {
    'tr': 'Türkçe',
    'en': 'English',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
  };

  static const Map<String, String> regions = {
    'TR': 'Türkiye',
    'US': 'ABD',
    'DE': 'Almanya',
    'GB': 'İngiltere',
    'ES': 'İspanya',
    'FR': 'Fransa',
  };

  Future<void> setQuality(AudioQuality value) async {
    if (_quality == value) return;
    _quality = value;
    notifyListeners();
    await _prefs.setInt('quality', value.index);
  }

  Future<void> setHl(String value) async {
    if (_hl == value) return;
    _hl = value;
    notifyListeners();
    await _prefs.setString('hl', value);
  }

  Future<void> setGl(String value) async {
    if (_gl == value) return;
    _gl = value;
    notifyListeners();
    await _prefs.setString('gl', value);
  }

  Future<void> setAutoplayRadio(bool value) async {
    if (_autoplayRadio == value) return;
    _autoplayRadio = value;
    notifyListeners();
    await _prefs.setBool('autoplayRadio', value);
  }

  Future<void> setUseYtDlp(bool value) async {
    if (_useYtDlp == value) return;
    _useYtDlp = value;
    notifyListeners();
    await _prefs.setBool('useYtDlp', value);
  }

  Future<void> setLyricsOffsetMs(int value) async {
    final clamped = value.clamp(-10000, 10000);
    if (_lyricsOffsetMs == clamped) return;
    _lyricsOffsetMs = clamped;
    notifyListeners();
    await _prefs.setInt('lyricsOffsetMs', clamped);
  }

  Future<void> setVisualEffects(bool value) async {
    if (_visualEffects == value) return;
    _visualEffects = value;
    notifyListeners();
    await _prefs.setBool('visualEffects', value);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    if (_themeMode == value) return;
    _themeMode = value;
    notifyListeners();
    await _prefs.setString('themeMode', value.name);
  }
}
