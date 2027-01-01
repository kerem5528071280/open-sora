import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/library_excel.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/core/sync_merge.dart';
import 'package:opensora/data/drive_sync_controller.dart';
import 'package:opensora/data/library_controller.dart';
import 'package:opensora/data/playlist_exporter.dart';

Track _track(String id, String title, [String artist = 'Sanatçı']) => Track(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      duration: const Duration(seconds: 200),
    );

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  group('LibraryController sync metadata', () {
    test('exports likes/playlists with tombstones and applies remote snapshots', () {
      final library = LibraryController();
      final a = _track('a', 'A');
      final b = _track('b', 'B');
      library.toggleLike(a);
      library.createPlaylist('Liste', initialTracks: [a]);
      final playlistId = library.playlists.first.id;
      library.addRecent(a);

      var state = library.exportSyncState();
      expect((state['liked'] as List).length, 1);
      expect((state['liked'] as List).first['deleted'], false);
      expect((state['liked'] as List).first['updatedAt'], greaterThan(1));
      expect((state['playlists'] as List).length, 1);
      expect((state['recent'] as List).length, 1);

      final likeTs = (state['liked'] as List).first['updatedAt'] as int;
      final remote = <String, dynamic>{
        'liked': [
          {'videoId': 'a', 'updatedAt': likeTs + 100, 'deleted': true},
          {
            'videoId': 'b',
            'track': b.toJson(),
            'updatedAt': likeTs + 50,
            'deleted': false,
          },
        ],
        'playlists': [
          {
            'id': playlistId,
            'updatedAt': likeTs + 100,
            'deleted': true,
            'playlist': null,
          },
          {
            'id': 'remote_playlist',
            'playlist': {
              'id': 'remote_playlist',
              'name': 'Uzaktan',
              'tracks': [b.toJson()],
              'createdAt': DateTime.now().toIso8601String(),
            },
            'updatedAt': likeTs + 60,
            'deleted': false,
          },
        ],
        'recent': [],
        'recentClearedAt': likeTs + 200,
      };

      expect(library.applySyncState(remote), isTrue);
      expect(library.isLiked('a'), isFalse);
      expect(library.isLiked('b'), isTrue);
      expect(library.playlistById(playlistId), isNull);
      expect(library.playlistById('remote_playlist')?.name, 'Uzaktan');
      expect(library.recent, isEmpty);

      state = library.exportSyncState();
      final liked = {
        for (final r in (state['liked'] as List).whereType<Map>()) r['videoId']: r,
      };
      expect((liked['a'] as Map)['deleted'], true);
      expect((liked['b'] as Map)['deleted'], false);
      final deletedPlaylists = (state['playlists'] as List)
          .whereType<Map>()
          .where((r) => r['id'] == playlistId)
          .toList();
      expect(deletedPlaylists, hasLength(1));
      expect(deletedPlaylists.first['deleted'], true);
      expect(state['recentClearedAt'], likeTs + 200);

      // Applying the same snapshot again must not report changes (no sync loop).
      expect(library.applySyncState(remote), isFalse);
      library.dispose();
    });

    test('newer local playlist edit wins over older remote edit', () {
      final library = LibraryController();
      final playlist = library.createPlaylist('Yerel ad', initialTracks: [_track('x', 'X')]);
      final before = library.exportSyncState();
      final ts = (before['playlists'] as List).first['updatedAt'] as int;
      // Locally rename, which bumps the clock beyond the old snapshot.
      library.renamePlaylist(playlist.id, 'Yeni ad');
      final remote = <String, dynamic>{
        'liked': [],
        'playlists': [
          {
            'id': playlist.id,
            'playlist': {
              'id': playlist.id,
              'name': 'Eski uzak ad',
              'tracks': <Map<String, dynamic>>[],
              'createdAt': DateTime.now().toIso8601String(),
            },
            'updatedAt': ts + 1,
            'deleted': false,
          },
        ],
        'recent': [],
        'recentClearedAt': 0,
      };
      library.applySyncState(remote);
      expect(library.playlistById(playlist.id)?.name, 'Yeni ad');
      library.dispose();
    });
  });

  group('mergeSyncStates', () {
    test('merges lists by updatedAt, prefers tombstones on tie and honors recentClearedAt', () {
      final merged = mergeSyncStates(
        {
          'liked': [
            {'videoId': 'a', 'track': {'videoId': 'a', 'title': 'A'}, 'updatedAt': 10, 'deleted': false},
          ],
          'playlists': [],
          'recent': [
            {'videoId': 'r1', 'track': {'videoId': 'r1', 'title': 'R1'}, 'updatedAt': 5, 'deleted': false},
          ],
          'recentClearedAt': 0,
        },
        {
          'liked': [
            {'videoId': 'a', 'updatedAt': 10, 'deleted': true},
            {'videoId': 'b', 'track': {'videoId': 'b', 'title': 'B'}, 'updatedAt': 11, 'deleted': false},
          ],
          'playlists': [],
          'recent': [],
          'recentClearedAt': 20,
        },
      );
      final liked = {
        for (final r in (merged['liked'] as List).whereType<Map>()) r['videoId']: r,
      };
      expect((liked['a'] as Map)['deleted'], true);
      expect((liked['b'] as Map)['deleted'], false);
      expect(merged['recent'], isEmpty);
      expect(merged['recentClearedAt'], 20);
    });
  });

  group('Excel export', () {
    test('builds a readable workbook with three sheets', () {
      final library = LibraryController();
      library.toggleLike(_track('a', 'Bir Şarkı', 'Sanatçı'));
      library.createPlaylist('Liste', initialTracks: [_track('b', 'İki Şarkı', 'Başka')]);
      library.addRecent(_track('c', 'Üç Şarkı', 'Biri'));
      final bytes = buildLibraryWorkbook(library);
      expect(bytes.length, greaterThan(100));
      // XLSX files are ZIP archives.
      expect(bytes.sublist(0, 2), [0x50, 0x4B]);
      final decoded = Excel.decodeBytes(bytes);
      expect(decoded.tables.keys, containsAll(['Beğenilenler', 'Çalma Listeleri', 'Son Çalınanlar']));
      final playlistSheet = decoded.tables['Çalma Listeleri']!;
      final rows = playlistSheet.rows;
      expect(rows.length, 2); // header + one track
      expect(rows[1].map((c) => c?.value.toString()).toList(), contains('İki Şarkı'));
      library.dispose();
    });
  });

  group('DriveSyncController', () {
    test('downloads remote snapshot, merges, uploads JSON and Excel', () async {
      final temp = await Directory.systemTemp.createTemp('opensora_drive_test_');
      addTearDown(() => temp.delete(recursive: true));
      final store = OAuthTokenStore(directory: temp);
      await store.init();
      await store.save(
        'google_drive',
        OAuthToken(accessToken: 'drive-token', expiresAt: DateTime.now().add(const Duration(hours: 1))),
      );

      final library = LibraryController();
      library.toggleLike(_track('local', 'Yerel'));
      final remote = LibraryController();
      remote.toggleLike(_track('remote', 'Uzak'));
      final remoteState = remote.exportSyncState();
      remote.dispose();

      final uploads = <String>[];
      final client = MockClient((request) async {
        expect(request.headers['authorization'], startsWith('Bearer '));
        if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
          final q = request.url.queryParameters['q'] ?? '';
          if (q.contains("application/vnd.google-apps.folder")) {
            return http.Response(jsonEncode({'files': [{'id': 'folder1', 'name': 'OpenSora'}]}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }
          if (q.contains('.opensora-sync.json')) {
            return http.Response(jsonEncode({'files': [{'id': 'sync1', 'name': '.opensora-sync.json'}]}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return http.Response(jsonEncode({'files': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (request.method == 'GET' && request.url.path == '/drive/v3/files/sync1') {
          return http.Response(jsonEncode(remoteState), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (request.method == 'POST' && request.url.path == '/upload/drive/v3/files') {
          final text = latin1.decode(request.bodyBytes, allowInvalid: true);
          uploads.add(text.contains('.opensora-sync.json') ? 'json' : 'xlsx');
          expect(request.headers['content-type'], contains('multipart/related'));
          return http.Response(jsonEncode({'id': 'uploaded1'}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (request.method == 'PATCH' && request.url.path == '/upload/drive/v3/files/sync1') {
          uploads.add('json-update');
          return http.Response(jsonEncode({'id': 'sync1'}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response(jsonEncode({'error': {'message': 'not found'}}), 404);
      });

      final drive = DriveSyncController(
        library: library,
        httpClient: client,
        tokenStore: store,
        googleClientId: 'client',
        autoSync: false,
      );
      await drive.init();
      expect(drive.isConnected, isTrue);
      await drive.syncNow();
      expect(drive.syncError, isNull);
      expect(library.isLiked('local'), isTrue);
      expect(library.isLiked('remote'), isTrue);
      expect(drive.lastSync, isNotNull);
      expect(uploads, containsAll(['json-update', 'xlsx']));
      drive.dispose();
      library.dispose();
    });

    test('connect uses drive.file scope, loopback root callback and exchanges the code', () async {
      final temp = await Directory.systemTemp.createTemp('opensora_drive_oauth_');
      addTearDown(() => temp.delete(recursive: true));
      final port = await _freePort();
      final store = OAuthTokenStore(directory: temp);
      final library = LibraryController();
      final uploads = <String>[];
      final client = MockClient((request) async {
        Map<String, String> jsonHeaders = const {'content-type': 'application/json; charset=utf-8'};
        if (request.method == 'POST' && request.url.host == 'oauth2.googleapis.com' && request.url.path == '/token') {
          final body = Uri.splitQueryString(request.body);
          expect(body['code'], 'auth-code');
          expect(body['redirect_uri'], 'http://127.0.0.1:$port');
          expect(body['client_id'], 'client-id');
          expect(body['client_secret'], 'client-secret');
          expect(body['code_verifier'], isNotEmpty);
          return http.Response(
            jsonEncode({'access_token': 'fresh-token', 'refresh_token': 'refresh', 'expires_in': 3600}),
            200,
            headers: jsonHeaders,
          );
        }
        expect(request.headers['authorization'], 'Bearer fresh-token');
        if (request.method == 'GET' && request.url.path == '/drive/v3/files') {
          final q = request.url.queryParameters['q'] ?? '';
          if (q.contains("mimeType = 'application/vnd.google-apps.folder'")) {
            return http.Response(jsonEncode({'files': [{'id': 'folder1'}]}), 200, headers: jsonHeaders);
          }
          return http.Response(jsonEncode({'files': []}), 200, headers: jsonHeaders);
        }
        if (request.method == 'POST' && request.url.path == '/upload/drive/v3/files') {
          final text = latin1.decode(request.bodyBytes, allowInvalid: true);
          uploads.add(text.contains('.opensora-sync.json') ? 'json' : 'xlsx');
          return http.Response(jsonEncode({'id': 'file-${uploads.length}'}), 200, headers: jsonHeaders);
        }
        return http.Response(jsonEncode({'error': {'message': 'not found'}}), 404, headers: jsonHeaders);
      });

      final drive = DriveSyncController(
        library: library,
        httpClient: client,
        tokenStore: store,
        googleClientId: 'client-id',
        googleClientSecret: 'client-secret',
        googleRedirectPort: port,
        autoSync: false,
        browserLauncher: (uri) async {
          expect(uri.host, 'accounts.google.com');
          expect(uri.queryParameters['client_id'], 'client-id');
          expect(uri.queryParameters['scope'], 'https://www.googleapis.com/auth/drive.file');
          expect(uri.queryParameters['redirect_uri'], 'http://127.0.0.1:$port');
          expect(uri.queryParameters['code_challenge_method'], 'S256');
          final state = uri.queryParameters['state'];
          Future<void>.delayed(const Duration(milliseconds: 40), () async {
            final callback = http.Client();
            try {
              await callback.get(Uri.parse('http://127.0.0.1:$port/?code=auth-code&state=$state'));
            } catch (_) {
            } finally {
              callback.close();
            }
          });
          return true;
        },
      );
      await drive.init();
      await drive.connect();
      expect(drive.isConnected, isTrue);
      expect(drive.syncError, isNull);
      expect(drive.lastSync, isNotNull);
      expect(await store.get('google_drive'), isNotNull);
      expect(uploads, ['json', 'xlsx']);
      drive.dispose();
      library.dispose();
    });

    test('reports missing client id when not configured', () async {
      final temp = await Directory.systemTemp.createTemp('opensora_drive_noclient_');
      addTearDown(() => temp.delete(recursive: true));
      final store = OAuthTokenStore(directory: temp);
      final library = LibraryController();
      final drive = DriveSyncController(
        library: library,
        httpClient: MockClient((_) async => http.Response('{}', 404)),
        tokenStore: store,
        googleClientId: '',
        autoSync: false,
      );
      await drive.init();
      expect(drive.configured, isFalse);
      await expectLater(drive.connect(), throwsA(isA<DriveSyncException>()));
      drive.dispose();
      library.dispose();
    });
  });
}
