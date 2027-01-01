import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/player/linux_mpris.dart';

void main() {
  test('builds MPRIS metadata with a valid track id, title, artists, cover and length', () {
    const track = Track(
      videoId: 'abc-123_xyz',
      title: 'Test Şarkı',
      artists: [ArtistRef(name: 'Sanatçı Bir'), ArtistRef(name: 'Sanatçı İki')],
      album: 'Test Albüm',
      duration: Duration(minutes: 3),
      thumbnail: 'https://example.test/cover.jpg',
    );

    final metadata = buildMprisMetadata(track, const Duration(seconds: 185));

    expect(metadata['mpris:trackid'], DBusObjectPath('/com/opensora/track/abc_123_xyz'));
    expect(metadata['xesam:title'], const DBusString('Test Şarkı'));
    expect(
      metadata['xesam:artist'],
      DBusArray(DBusSignature('s'), [
        const DBusString('Sanatçı Bir'),
        const DBusString('Sanatçı İki'),
      ]),
    );
    expect(metadata['xesam:album'], const DBusString('Test Albüm'));
    expect(metadata['mpris:artUrl'], const DBusString('https://example.test/cover.jpg'));
    expect(metadata['mpris:length'], const DBusInt64(185000000));
  });

  test('uses NoTrack metadata when nothing is selected', () {
    final metadata = buildMprisMetadata(null, null);
    expect(metadata, {'mpris:trackid': DBusObjectPath('/org/mpris/MediaPlayer2/TrackList/NoTrack')});
  });
}
