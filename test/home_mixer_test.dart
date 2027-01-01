import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/core/home_mixer.dart';
import 'package:opensora/core/models.dart';

Track _track(String id, String title, String artist) => Track(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      duration: const Duration(minutes: 3),
    );

void main() {
  test('builds My Wave and daily mixes from recent and liked artists', () {
    final recent = [
      _track('r1', 'Son Şarkı', 'Sezen Aksu'),
      _track('r2', 'Başka Şarkı', 'Tarkan'),
      _track('r3', 'Üçüncü', 'Sezen Aksu'),
    ];
    final liked = [
      _track('l1', 'Beğenilen', 'Sezen Aksu'),
      _track('l2', 'Beğenilen 2', 'Mabel Matiz'),
    ];
    final mixes = buildHomeMixes(
      recent: recent,
      liked: liked,
      playlists: [
        LocalPlaylist(id: 'p1', name: 'Listem', tracks: [_track('p1t', 'Liste Şarkısı', 'Tarkan')]),
      ],
    );
    expect(mixes, isNotEmpty);
    expect(mixes.first.isMain, isTrue);
    expect(mixes.first.title, 'My Wave');
    expect(mixes.first.seed.videoId, 'r1');
    expect(mixes.first.tracks.first.videoId, 'r1');
    expect(mixes.first.subtitle, contains('Dinlediklerine göre'));
    final daily = mixes.where((m) => !m.isMain).toList();
    expect(daily, isNotEmpty);
    expect(daily.first.title, 'Mix 1');
    // Sezen Aksu has the strongest recent+liked signal and becomes Mix 1.
    expect(daily.first.subtitle.toLowerCase(), contains('sezen aksu'));
    expect(daily.map((m) => m.seed.videoId).toSet().length, daily.length);
    expect(mixes.any((m) => m.artStyle != 0), isTrue);
  });

  test('falls back to discovery mixes from feed tracks when history is empty', () {
    final mixes = buildHomeMixes(
      recent: const [],
      liked: const [],
      playlists: const [],
      fallback: [
        _track('f1', 'Keşif 1', 'Sanatçı A'),
        _track('f2', 'Keşif 2', 'Sanatçı B'),
        _track('f3', 'Keşif 3', 'Sanatçı A'),
      ],
    );
    expect(mixes.first.title, 'My Wave');
    expect(mixes.first.seed.videoId, 'f1');
    expect(mixes.any((m) => !m.isMain), isTrue);
    expect(mixes.first.subtitle, contains('Senin için'));
  });

  test('returns no mixes when there is no history or fallback', () {
    expect(buildHomeMixes(recent: const [], liked: const [], playlists: const []), isEmpty);
  });
}
