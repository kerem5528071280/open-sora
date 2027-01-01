import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/core/oauth_loopback.dart';
import 'package:opensora/data/playlist_exporter.dart';

Track _track(String id, String title, String artist, {int seconds = 200}) => Track(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      duration: Duration(seconds: seconds),
    );

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  test('PKCE S256 matches the RFC 7636 example', () {
    const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
    expect(pkceChallenge(verifier), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    final generated = generatePkceVerifier();
    expect(generated.length, 64);
    expect(RegExp(r'^[A-Za-z0-9\-._~]+$').hasMatch(generated), isTrue);
    expect(pkceChallenge(generated).contains('='), isFalse);
  });

  test('loopback OAuth returns code after validating state', () async {
    final port = await _freePort();
    final state = generateOAuthState();
    final authUri = Uri.parse('https://example.test/auth');
    final code = await runOAuthLoopback(
      authUri: authUri,
      port: port,
      expectedState: state,
      launcher: (uri) async {
        expect(uri, authUri);
        // Simulate the browser redirect arriving after permission was granted.
        Future<void>.delayed(const Duration(milliseconds: 30), () async {
          final client = http.Client();
          try {
            await client.get(Uri.parse('http://127.0.0.1:$port/callback?code=auth-code&state=$state'));
          } finally {
            client.close();
          }
        });
        return true;
      },
    );
    expect(code, 'auth-code');
  });

  test('loopback OAuth rejects mismatched state', () async {
    final port = await _freePort();
    final authUri = Uri.parse('https://example.test/auth');
    await expectLater(
      runOAuthLoopback(
        authUri: authUri,
        port: port,
        expectedState: 'expected',
        launcher: (uri) async {
          Future<void>.delayed(const Duration(milliseconds: 30), () async {
            final client = http.Client();
            try {
              await client.get(Uri.parse('http://127.0.0.1:$port/callback?code=abc&state=wrong'));
            } catch (_) {
            } finally {
              client.close();
            }
          });
          return true;
        },
      ),
      throwsA(isA<OAuthException>()),
    );
  });

  test('Spotify export creates a private playlist, matches songs and reports unmatched', () async {
    final temp = await Directory.systemTemp.createTemp('opensora_spotify_test_');
    addTearDown(() => temp.delete(recursive: true));
    final store = OAuthTokenStore(directory: temp);
    await store.init();
    await store.save(
      'spotify',
      OAuthToken(accessToken: 'spotify-token', expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );

    final createdBodies = <Map<String, dynamic>>[];
    final addedUris = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer spotify-token');
      if (request.method == 'GET' && request.url.path == '/v1/me') {
        return http.Response(jsonEncode({'id': 'user1'}), 200);
      }
      if (request.method == 'POST' && request.url.path == '/v1/users/user1/playlists') {
        createdBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'id': 'playlist1'}), 201);
      }
      if (request.method == 'GET' && request.url.path == '/v1/search') {
        final q = request.url.queryParameters['q'] ?? '';
        final items = q.toLowerCase().contains('blinding lights')
            ? [
                {
                  'id': 'sp1',
                  'uri': 'spotify:track:sp1',
                  'name': 'Blinding Lights',
                  'artists': [
                    {'name': 'The Weeknd'},
                  ],
                  'duration_ms': 200000,
                },
              ]
            : <Map<String, dynamic>>[];
        return http.Response(jsonEncode({'tracks': {'items': items}}), 200);
      }
      if (request.method == 'POST' && request.url.path == '/v1/playlists/playlist1/tracks') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        addedUris.addAll((body['uris'] as List).cast<String>());
        return http.Response(jsonEncode({'snapshot_id': 's'}), 201);
      }
      return http.Response(jsonEncode({'error': {'message': 'not found'}}), 404);
    });

    final exporter = PlaylistExporter(httpClient: client, tokenStore: store, spotifyClientId: 'client');
    await exporter.init();
    final playlist = LocalPlaylist(id: 'p1', name: 'Test Liste', tracks: [
      _track('yt1', 'Blinding Lights', 'The Weeknd', seconds: 200),
      _track('yt2', 'Tamamen Bilinmeyen Şarkı', 'Hiç Kimse'),
    ]);
    final progress = <String>[];
    final outcome = await exporter.exportToSpotify(playlist, onProgress: (p) => progress.add(p.message));
    expect(outcome.platformLabel, 'Spotify');
    expect(outcome.playlistId, 'playlist1');
    expect(outcome.total, 2);
    expect(outcome.added, 1);
    expect(outcome.unmatched, hasLength(1));
    expect(outcome.unmatched.first, contains('Tamamen Bilinmeyen'));
    expect(createdBodies.single['name'], 'Test Liste');
    expect(createdBodies.single['public'], false);
    expect(addedUris, ['spotify:track:sp1']);
    expect(progress, isNotEmpty);
    expect(await exporter.isSpotifyConnected(), isTrue);
    exporter.dispose();
  });

  test('YouTube Music export uses videoId directly and reports quota failures', () async {
    final temp = await Directory.systemTemp.createTemp('opensora_youtube_test_');
    addTearDown(() => temp.delete(recursive: true));
    final store = OAuthTokenStore(directory: temp);
    await store.init();
    await store.save(
      'youtube',
      OAuthToken(accessToken: 'google-token', expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );

    var playlistCalls = 0;
    var itemCalls = 0;
    final sentVideoIds = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer google-token');
      if (request.method == 'POST' && request.url.path == '/youtube/v3/playlists') {
        playlistCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect((body['snippet'] as Map)['title'], 'YT Liste');
        expect((body['status'] as Map)['privacyStatus'], 'private');
        return http.Response(jsonEncode({'id': 'ytplaylist'}), 200);
      }
      if (request.method == 'POST' && request.url.path == '/youtube/v3/playlistItems') {
        itemCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final snippet = body['snippet'] as Map<String, dynamic>;
        expect(snippet['playlistId'], 'ytplaylist');
        sentVideoIds.add((snippet['resourceId'] as Map)['videoId'] as String);
        if (itemCalls == 2) {
          return http.Response(
            jsonEncode({
              'error': {
                'errors': [
                  {'reason': 'quotaExceeded'},
                ],
              },
            }),
            403,
          );
        }
        return http.Response(jsonEncode({'id': 'item$itemCalls'}), 200);
      }
      return http.Response(jsonEncode({'error': {'message': 'not found'}}), 404);
    });

    final exporter = PlaylistExporter(httpClient: client, tokenStore: store, googleClientId: 'google');
    await exporter.init();
    final playlist = LocalPlaylist(id: 'p1', name: 'YT Liste', tracks: [
      _track('v1', 'Bir', 'A'),
      _track('v2', 'İki', 'B'),
      _track('v3', 'Üç', 'C'),
    ]);
    final outcome = await exporter.exportToYouTubeMusic(playlist);
    expect(playlistCalls, 1);
    expect(outcome.platformLabel, 'YouTube Music');
    expect(outcome.playlistId, 'ytplaylist');
    expect(outcome.added, 1);
    expect(outcome.total, 3);
    expect(outcome.warning, contains('kota'));
    expect(outcome.unmatched.length, 2);
    expect(sentVideoIds, ['v1', 'v2']);
    exporter.dispose();
  });

  test('export fails clearly when OAuth client id is missing', () async {
    final temp = await Directory.systemTemp.createTemp('opensora_noclient_test_');
    addTearDown(() => temp.delete(recursive: true));
    final store = OAuthTokenStore(directory: temp);
    await store.init();
    final exporter = PlaylistExporter(
      httpClient: MockClient((_) async => http.Response('{}', 500)),
      tokenStore: store,
      spotifyClientId: '',
    );
    await exporter.init();
    expect(exporter.spotifyConfigured, isFalse);
    final playlist = LocalPlaylist(id: 'p', name: 'X', tracks: [_track('a', 'A', 'B')]);
    await expectLater(exporter.exportToSpotify(playlist), throwsA(isA<PlaylistExportException>()));
    exporter.dispose();
  });
}
