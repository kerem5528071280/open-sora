import 'models.dart';
import 'playlist_matcher.dart';

/// A generated home mix: either the main "My Wave" mix or a daily mix built
/// from the user's listening history (recent plays, likes and playlists).
class HomeMix {
  const HomeMix({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.seed,
    required this.tracks,
    required this.artStyle,
    required this.paletteIndex,
    this.isMain = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final Track seed;
  final List<Track> tracks;
  final int artStyle;
  final int paletteIndex;
  final bool isMain;

  HomeMix withTracks(List<Track> nextTracks) => HomeMix(
        id: id,
        title: title,
        subtitle: subtitle,
        seed: seed,
        tracks: nextTracks,
        artStyle: artStyle,
        paletteIndex: paletteIndex,
        isMain: isMain,
      );
}

String _artistKey(Track track) {
  final raw = track.primaryArtist?.name ?? track.artistLine;
  final normalized = normalizeForMatch(raw);
  return normalized.isEmpty ? '_unknown' : normalized;
}

String _artistName(Track track) {
  final raw = (track.primaryArtist?.name ?? track.artistLine).trim();
  return raw.isEmpty ? 'Bilinmeyen sanatçı' : raw;
}

List<Track> _dedupe(Iterable<Track> tracks) {
  final seen = <String>{};
  final out = <Track>[];
  for (final track in tracks) {
    if (track.videoId.isEmpty) continue;
    if (seen.add(track.videoId)) out.add(track);
  }
  return out;
}

/// Builds the desktop/mobile home mixes from local listening history.
///
/// `recent` and `liked` carry the strongest weight; playlist tracks add a
/// smaller signal. When the user has no history yet, [fallback] tracks (for
/// example the top songs from the home feed) seed discovery mixes.
List<HomeMix> buildHomeMixes({
  required List<Track> recent,
  required List<Track> liked,
  required List<LocalPlaylist> playlists,
  List<Track> fallback = const [],
}) {
  final history = _dedupe([
    ...recent,
    ...liked,
    for (final playlist in playlists) ...playlist.tracks,
  ]);
  final allKnown = _dedupe([...history, ...fallback]);
  if (allKnown.isEmpty) return const [];

  final scores = <String, double>{};
  final names = <String, String>{};
  final artistTracks = <String, List<Track>>{};

  void addSignal(Track track, double weight) {
    final key = _artistKey(track);
    if (key == '_unknown') return;
    scores[key] = (scores[key] ?? 0) + weight;
    names.putIfAbsent(key, () => _artistName(track));
    final list = artistTracks.putIfAbsent(key, () => []);
    if (!list.any((t) => t.videoId == track.videoId)) list.add(track);
  }

  for (var i = 0; i < recent.length && i < 40; i++) {
    addSignal(recent[i], 4.0 - 3.0 * i / 39);
  }
  for (final track in liked) {
    addSignal(track, 3.0);
  }
  for (final playlist in playlists) {
    for (final track in playlist.tracks) {
      addSignal(track, 0.7);
    }
  }

  final topArtists = scores.keys.toList()
    ..sort((a, b) {
      final byScore = (scores[b] ?? 0).compareTo(scores[a] ?? 0);
      return byScore != 0 ? byScore : a.compareTo(b);
    });

  final historySuffix = history.isNotEmpty ? 'Dinlediklerine göre' : 'Keşfetmen için';
  final mainSeed = history.isNotEmpty ? history.first : allKnown.first;
  final mainTopNames = topArtists.take(3).map((k) => names[k]).whereType<String>().join(', ');
  final mainSubtitle = history.isNotEmpty
      ? 'Dinlediklerine göre • ${mainTopNames.isEmpty ? _artistName(mainSeed) : mainTopNames}'
      : 'Senin için seçilenler • ${_artistName(mainSeed)}';
  final mixes = <HomeMix>[
    HomeMix(
      id: 'my_wave',
      title: 'My Wave',
      subtitle: mainSubtitle,
      seed: mainSeed,
      tracks: _dedupe([mainSeed, ...history, ...allKnown]).take(30).toList(),
      artStyle: 0,
      paletteIndex: 0,
      isMain: true,
    ),
  ];

  final usedSeeds = <String>{mainSeed.videoId};
  var mixNumber = 0;

  for (final key in topArtists) {
    if (mixNumber >= 4) break;
    final tracks = _dedupe([
      ...?artistTracks[key],
      ...allKnown.where((t) => _artistKey(t) == key),
    ]);
    if (tracks.isEmpty) continue;
    Track seed = tracks.first;
    for (final candidate in tracks) {
      if (usedSeeds.add(candidate.videoId)) {
        seed = candidate;
        break;
      }
    }
    usedSeeds.add(seed.videoId);
    mixNumber++;
    mixes.add(HomeMix(
      id: 'mix_$mixNumber',
      title: 'Mix $mixNumber',
      subtitle: '${names[key] ?? _artistName(seed)} • $historySuffix',
      seed: seed,
      tracks: _dedupe([...tracks, ...history.take(10), ...allKnown.take(10)]).take(25).toList(),
      artStyle: mixNumber,
      paletteIndex: mixNumber,
    ));
  }

  // If the history only contains a couple of artists, fill the row with more
  // mixes seeded by other known/fallback tracks.
  for (final track in allKnown) {
    if (mixNumber >= 4) break;
    if (!usedSeeds.add(track.videoId)) continue;
    final key = _artistKey(track);
    final related = allKnown.where((t) => _artistKey(t) == key).toList();
    mixNumber++;
    mixes.add(HomeMix(
      id: 'mix_$mixNumber',
      title: 'Mix $mixNumber',
      subtitle: '${_artistName(track)} • $historySuffix',
      seed: track,
      tracks: _dedupe([track, ...related, ...history.take(8), ...allKnown.take(8)]).take(25).toList(),
      artStyle: mixNumber,
      paletteIndex: mixNumber,
    ));
  }

  return mixes;
}
