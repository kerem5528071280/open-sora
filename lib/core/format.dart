/// Small formatting / parsing helpers.
library;

/// "4:22", "1:02:03" or "--:--" for null.
String formatDuration(Duration? d) {
  if (d == null) return '--:--';
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

/// "1 sa 12 dk" / "42 dk" / "35 sn".
String formatLongDuration(Duration d) {
  if (d.inSeconds <= 0) return '0 dk';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) return '$h sa $m dk';
  if (m > 0) return '$m dk';
  return '${d.inSeconds} sn';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  final gb = mb / 1024;
  return '${gb.toStringAsFixed(2)} GB';
}

final RegExp _clockRe = RegExp(r'^(\d{1,3}):(\d{2})(?::(\d{2}))?$');

/// Parses "4:22" or "1:02:03" into a [Duration]; returns null when invalid.
Duration? parseClock(String? raw) {
  if (raw == null) return null;
  final m = _clockRe.firstMatch(raw.trim());
  if (m == null) return null;
  if (m.group(3) != null) {
    return Duration(
      hours: int.parse(m.group(1)!),
      minutes: int.parse(m.group(2)!),
      seconds: int.parse(m.group(3)!),
    );
  }
  return Duration(
    minutes: int.parse(m.group(1)!),
    seconds: int.parse(m.group(2)!),
  );
}

/// Removes zero-width / non-breaking characters that YouTube sprinkles into texts.
String cleanText(String input) => input
    .replaceAll('\u00a0', ' ')
    .replaceAll('\u200b', '')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .trim();
