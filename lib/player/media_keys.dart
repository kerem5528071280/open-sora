import 'dart:async';

import 'package:flutter/services.dart';

import 'audio_handler.dart';

/// Handles hardware media keys (headphone buttons, keyboard media keys) that
/// are delivered directly to the Flutter view instead of through MPRIS.
void installMediaKeyHandler(AuraAudioHandler handler) {
  return HardwareKeyboard.instance.addHandler((event) {
    if (event is! KeyDownEvent) return false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.mediaPlayPause:
        unawaited(handler.togglePlayPause());
        return true;
      case LogicalKeyboardKey.mediaPlay:
        unawaited(handler.play());
        return true;
      case LogicalKeyboardKey.mediaPause:
        unawaited(handler.pause());
        return true;
      case LogicalKeyboardKey.mediaStop:
        unawaited(handler.stop());
        return true;
      case LogicalKeyboardKey.mediaTrackNext:
        unawaited(handler.next());
        return true;
      case LogicalKeyboardKey.mediaTrackPrevious:
        unawaited(handler.previous());
        return true;
      default:
        return false;
    }
  });
}
