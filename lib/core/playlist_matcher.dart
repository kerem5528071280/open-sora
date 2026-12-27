import 'dart:math' as math;

import 'models.dart';

/// Matches below this score are treated as not found when importing playlists.
const double kPlaylistMinMatchScore = 58;

/// One track read from Spotify (needs matching against YouTube Music).
class ImportedTrackCandidate {
  const ImportedTrackCandidate({required this.title, required this.artists, this.durationMs});

  final String title;
  final String artists;
  final int? durationMs;
}

// -----------------------------------------------------------------------------
// Matching Spotify tracks to YouTube Music search results
// -----------------------------------------------------------------------------

const Map<String, String> _foldMap = {
  'ç': 'c', 'Ç': 'c', 'ğ': 'g', 'Ğ': 'g', 'ı': 'i', 'İ': 'i', 'ö': 'o', 'Ö': 'o',
  'ş': 's', 'Ş': 's', 'ü': 'u', 'Ü': 'u', 'â': 'a', 'Â': 'a', 'î': 'i', 'Î': 'i',
  'û': 'u', 'Û': 'u', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'á': 'a', 'à': 'a',
  'ä': 'a', 'å': 'a', 'ñ': 'n', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ú': 'u',
  'ù': 'u', 'ý': 'y', 'ÿ': 'y', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', 'ø': 'o', 'đ': 'd',
  'ł': 'l', 'ž': 'z', 'š': 's', 'č': 'c', 'ć': 'c', 'ś': 's', 'ź': 'z', 'ż': 'z',
  'ń': 'n', 'ř': 'r', 'ě': 'e', 'ů': 'u', 'ā': 'a', 'ē': 'e', 'ī': 'i', 'ū': 'u',
  'ō': 'o', 'ț': 't',
};

String _fold(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_foldMap[ch] ?? ch);
  }
  return buffer.toString().toLowerCase();
}

/// Lowercase, diacritic-folded, punctuation-free text for matching.
String normalizeForMatch(String input) {
  final folded = _fold(input);
  return folded.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');
}

const List<String> _benignBrackets = [
  'official', 'video', 'audio', 'lyrics', 'lyric', 'visualizer', 'visualiser',
  'remaster', 'remastered', 'hq', 'hd', '4k', 'explicit', 'clean', 'single',
  'album', 'music video', 'full song', 'mv',
];

final RegExp _benignBracketRe = RegExp(_benignBrackets.map(RegExp.escape).join('|'));

/// Title without "(Official Video)", "- Remastered" and similar benign noise.
String titleCore(String title) {
  var s = _fold(title);
  s = s.replaceAllMapped(RegExp(r'[\(\[\{]([^\)\]\}]*)[\)\]\}]'), (m) {
    final inner = m.group(1) ?? '';
    final noisy = _benignBracketRe.hasMatch(inner) || RegExp(r'^\s*(?:feat|ft|with)\.?\s').hasMatch(inner);
    return noisy ? ' ' : m.group(0)!;
  });
  s = s.replaceAll(RegExp(r'\s[-–—]\s*(?:official|lyric|audio|video|visuali[sz]er|music video|hd|hq|4k)\b.*$'), ' ');
  return normalizeForMatch(s);
}

String titleForQuery(String title) {
  // Keep search queries clean of "(Official Video)"-style noise but preserve
  // real version markers such as remix/live/acoustic.
  return title.replaceAll(RegExp(r'\s*[\(\[\{][^\)\]\}]*(?:official|video|audio|lyrics?|visuali[sz]er|remaster)[^\)\]\}]*[\)\]\}]', caseSensitive: false), ' ').trim();
}

List<String> _artistNames(String raw) {
  final folded = _fold(raw);
  return folded
      .split(RegExp(r'\s*(?:,|;|&|/|\bfeat\.?\b|\bft\.?\b|\bwith\b|\bx\b)\s*'))
      .map(normalizeForMatch)
      .where((s) => s.isNotEmpty)
      .toList();
}

String? firstArtistName(String raw) {
  final names = _artistNames(raw);
  return names.isEmpty ? null : names.first;
}

Set<String> _tokens(String text) => text.split(' ').where((t) => t.isNotEmpty).toSet();

double _jaccard(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final inter = a.intersection(b).length;
  final union = a.union(b).length;
  return union == 0 ? 0 : inter / union;
}

const List<String> _penalizedVersions = [
  'cover', 'karaoke', 'instrumental', 'remix', 'slowed', 'reverb', '8d',
  'nightcore', 'sped up', 'speed up', 'mashup', 'live', 'acoustic', 'demo',
  'parody', 'tribute', 'piano version', 'guitar version', '8 bit', 'lofi',
  'lo fi', 'loop', 'extended', 'bass boosted', 'fan made', 'remake', 'edit',
];

/// Heuristic match score between a Spotify track and a YouTube Music result.
/// Higher is better; see [PlaylistImporter.minMatchScore].
double scoreTrackMatch(ImportedTrackCandidate candidate, Track track) {
  final candCore = titleCore(candidate.title);
  final resCore = titleCore(track.title);
  if (candCore.isEmpty || resCore.isEmpty) return -100;

  double score;
  if (candCore == resCore) {
    score = 52;
  } else if (resCore.contains(candCore) || candCore.contains(resCore)) {
    score = 38;
  } else {
    score = 34 * _jaccard(_tokens(candCore), _tokens(resCore));
  }

  final candArtists = _artistNames(candidate.artists);
  final resArtistsRaw = track.artists.isNotEmpty ? track.artists.map((a) => a.name).join(', ') : track.artistLine;
  final resArtists = _artistNames(resArtistsRaw);
  if (candArtists.isNotEmpty && resArtists.isNotEmpty) {
    var hits = 0.0;
    for (final ca in candArtists) {
      var best = 0.0;
      for (final ra in resArtists) {
        if (ca == ra) {
          best = 1.0;
        } else if (ra.contains(ca) || ca.contains(ra)) {
          best = math.max(best, 0.85);
        } else {
          best = math.max(best, 0.7 * _jaccard(_tokens(ca), _tokens(ra)));
        }
      }
      hits += best;
    }
    final artistScore = 30 * hits / candArtists.length;
    score += artistScore;
    if (artistScore >= 24) score += 6;
    if (artistScore < 8) score -= 22;
  } else if (candArtists.isNotEmpty) {
    score -= 12;
  }

  final candMs = candidate.durationMs;
  final resMs = track.duration?.inMilliseconds;
  if (candMs != null && candMs > 0 && resMs != null && resMs > 0) {
    final diffSec = (candMs - resMs).abs() / 1000;
    if (diffSec <= 2.5) {
      score += 24;
    } else if (diffSec <= 5) {
      score += 16;
    } else if (diffSec <= 9) {
      score += 6;
    } else if (diffSec > 15) {
      score -= 18;
    } else {
      score -= 4;
    }
  }

  // Penalise covers / remixes / live versions unless the Spotify track itself
  // is labelled that way.
  final candPadded = ' ${normalizeForMatch('${candidate.title} ${candidate.artists}')} ';
  final resPadded = ' ${normalizeForMatch('${track.title} ${resArtistsRaw}')} ';
  var penalty = 0;
  for (final keyword in _penalizedVersions) {
    if (resPadded.contains(' $keyword ') && !candPadded.contains(' $keyword ')) {
      penalty += 18;
      if (penalty >= 36) {
        penalty = 36;
        break;
      }
    }
  }
  score -= penalty;
  return score;
}

/// Returns the best matching YouTube Music track above [minScore], or null.
Track? bestTrackMatch(
  ImportedTrackCandidate candidate,
  Iterable<Track> tracks, {
  double minScore = kPlaylistMinMatchScore,
}) {
  Track? best;
  var bestScore = double.negativeInfinity;
  for (final track in tracks) {
    final score = scoreTrackMatch(candidate, track);
    if (score > bestScore) {
      bestScore = score;
      best = track;
    }
  }
  return best != null && bestScore >= minScore ? best : null;
}

