import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opensora/core/models.dart';
import 'package:opensora/data/account_controller.dart';
import 'package:opensora/data/library_controller.dart';

Track _track(String id, String title, [String artist = 'Sanatçı']) => Track(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      duration: const Duration(seconds: 200),
    );

Future<void> _waitUntil(bool Function() condition, {int tries = 50}) async {
  for (var i = 0; i < tries; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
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

  group('AccountController', () {
    test('logs in, merges remote library and restores the session from disk', () async {
      final temp = await Directory.systemTemp.createTemp('opensora_account_test_');
      addTearDown(() => temp.delete(recursive: true));
      final library = LibraryController();
      final local = _track('local', 'Yerel');
      library.toggleLike(local);

      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/login') {
          final body = jsonDecode(request.body) as Map;
          expect(body['email'], 'user@example.com');
          return http.Response(
            jsonEncode({
              'token': 'token-1',
              'user': {'id': 7, 'email': 'user@example.com'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/sync') {
          expect(request.headers['authorization'], 'Bearer token-1');
          final sent = jsonDecode(request.body) as Map;
          final state = Map<String, dynamic>.from(sent['state'] as Map);
          final remote = _track('remote', 'Uzak');
          state['liked'] = [
            ...(state['liked'] as List),
            {
              'videoId': 'remote',
              'track': remote.toJson(),
              'updatedAt': DateTime.now().millisecondsSinceEpoch + 100000,
              'deleted': false,
            },
          ];
          return http.Response(
            jsonEncode({'state': state, 'rev': 1}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(jsonEncode({'error': 'not found'}), 404);
      });

      final account = AccountController(library: library, httpClient: client, storageDir: temp);
      await account.init();
      expect(account.isLoggedIn, isFalse);
      await account.login('user@example.com', 'secret1');
      expect(account.isLoggedIn, isTrue);
      expect(account.user?.email, 'user@example.com');
      await _waitUntil(() => !account.syncing && account.lastSync != null);
      expect(library.isLiked('local'), isTrue);
      expect(library.isLiked('remote'), isTrue);
      expect(account.lastSync, isNotNull);
      expect(File('${temp.path}/session.json').existsSync(), isTrue);

      // A fresh controller restores the saved session and base URL.
      final restoredLibrary = LibraryController();
      final restored = AccountController(library: restoredLibrary, httpClient: client, storageDir: temp, autoSync: false);
      await restored.init();
      expect(restored.isLoggedIn, isTrue);
      expect(restored.user?.email, 'user@example.com');
      expect(restored.baseUrl, account.baseUrl);
      account.dispose();
      restored.dispose();
      library.dispose();
      restoredLibrary.dispose();
    });

    test('pairing start/poll logs the PC in after phone approval', () async {
      final temp = await Directory.systemTemp.createTemp('opensora_pair_test_');
      addTearDown(() => temp.delete(recursive: true));
      var polls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/pair/start') {
          return http.Response(
            jsonEncode({'code': '123456', 'secret': 'sec', 'expiresAt': DateTime.now().millisecondsSinceEpoch + 600000}),
            201,
          );
        }
        if (request.url.path == '/api/pair/poll') {
          polls++;
          if (polls == 1) return http.Response(jsonEncode({'status': 'pending'}), 200);
          return http.Response(
            jsonEncode({
              'status': 'approved',
              'token': 'pc-token',
              'user': {'id': 9, 'email': 'pc@example.com'},
            }),
            200,
          );
        }
        if (request.url.path == '/api/sync') {
          return http.Response(
            jsonEncode({'state': {'liked': [], 'playlists': [], 'recent': [], 'recentClearedAt': 0}, 'rev': 0}),
            200,
          );
        }
        return http.Response(jsonEncode({'error': 'not found'}), 404);
      });
      final library = LibraryController();
      final account = AccountController(library: library, httpClient: client, storageDir: temp, autoSync: false);
      await account.init();
      final session = await account.startPairing();
      expect(session.code, '123456');
      expect(session.deepLink, contains('123456'));
      expect(await account.pollPairing(session.secret), isFalse);
      expect(account.isLoggedIn, isFalse);
      expect(await account.pollPairing(session.secret), isTrue);
      expect(account.isLoggedIn, isTrue);
      expect(account.user?.email, 'pc@example.com');
      await _waitUntil(() => !account.syncing);
      account.dispose();
      library.dispose();
    });
  });
}
