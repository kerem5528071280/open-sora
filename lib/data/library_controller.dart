import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/models.dart';

/// Local persistence for likes, local playlists, history and download metadata.
/// Stored as a single JSON file under the app's support directory.
class LibraryController extends ChangeNotifier {
  final List<Track> _liked = [];
  final List<LocalPlaylist> _playlists = [];
  final List<Track> _recent = [];
  final Map<String, DownloadEntry> _downloads = {};
  final List<String> _searchHistory = [];

  // Per-item sync clocks and tombstones. They let multiple devices merge
  // changes without one device overwriting another device's edits.
  final Map<String, int> _likedUpdatedAt = {};
  final Map<String, int> _likedDeletedAt = {};
  final Map<String, int> _playlistUpdatedAt = {};
  final Map<String, int> _playlistDeletedAt = {};
  final Map<String, int> _recentUpdatedAt = {};
  final Map<String, int> _recentDeletedAt = {};
  int _recentClearedAt = 0;

  Directory? _rootDir;
  Directory? _downloadsDir;
  File? _file;
  Timer? _saveDebounce;
  Future<void> _saveQueue = Future.value();

  List<Track> get liked => List.unmodifiable(_liked);
  List<LocalPlaylist> get playlists => List.unmodifiable(_playlists);
  List<Track> get recent => List.unmodifiable(_recent);
  Map<String, DownloadEntry> get downloads => Map.unmodifiable(_downloads);
  List<DownloadEntry> get downloadList => List<DownloadEntry>.of(_downloads.values)
    ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  Directory get downloadsDir => _downloadsDir!;
  int get totalDownloadBytes => _downloads.values.fold(0, (sum, e) => sum + e.sizeBytes);

  Future<void> init() async {
    final support = await getApplicationSupportDirectory();
    _rootDir = Directory('${support.path}${Platform.pathSeparator}opensora');
    await _rootDir!.create(recursive: true);
    _downloadsDir = Directory('${_rootDir!.path}${Platform.pathSeparator}downloads');
    await _downloadsDir!.create(recursive: true);
    _file = File('${_rootDir!.path}${Platform.pathSeparator}library.json');
    if (!await _file!.exists()) return;
    try {
      final decoded = jsonDecode(await _file!.readAsString());
      if (decoded is! Map) return;
      final json = Map<String, dynamic>.from(decoded);
      _liked
        ..clear()
        ..addAll(_parseTracks(json['liked']));
      _playlists
        ..clear()
        ..addAll((json['playlists'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => LocalPlaylist.fromJson(Map<String, dynamic>.from(e))));
      _recent
        ..clear()
        ..addAll(_parseTracks(json['recent']));
      _searchHistory
        ..clear()
        ..addAll((json['searchHistory'] as List? ?? const []).whereType<String>());
      _downloads.clear();
      final rawDownloads = json['downloads'];
      if (rawDownloads is List) {
        for (final e in rawDownloads.whereType<Map>()) {
          try {
            final entry = DownloadEntry.fromJson(Map<String, dynamic>.from(e));
            if (entry.track.videoId.isNotEmpty) _downloads[entry.track.videoId] = entry;
          } catch (_) {
            // skip malformed entry
          }
        }
      }
      _cleanupDownloads();
      _loadSyncMetadata(json['sync']);
    } catch (_) {
      // Corrupted file: start with an empty library.
    }
  }

  void _cleanupDownloads() {
    // Drop entries whose files disappeared (e.g. cache cleared by the OS).
    _downloads.removeWhere((_, e) => !File(e.path).existsSync());
  }

  static void _readStampMap(dynamic raw, Map<String, int> out) {
    out.clear();
    if (raw is! Map) return;
    raw.forEach((key, value) {
      if (key is String && value is num && value > 0) out[key] = value.toInt();
    });
  }

  void _loadSyncMetadata(dynamic raw) {
    _likedUpdatedAt.clear();
    _likedDeletedAt.clear();
    _playlistUpdatedAt.clear();
    _playlistDeletedAt.clear();
    _recentUpdatedAt.clear();
    _recentDeletedAt.clear();
    _recentClearedAt = 0;
    if (raw is Map) {
      final sync = Map<String, dynamic>.from(raw);
      _readStampMap(sync['liked'], _likedUpdatedAt);
      _readStampMap(sync['likedDeleted'], _likedDeletedAt);
      _readStampMap(sync['playlists'], _playlistUpdatedAt);
      _readStampMap(sync['playlistsDeleted'], _playlistDeletedAt);
      _readStampMap(sync['recent'], _recentUpdatedAt);
      _readStampMap(sync['recentDeleted'], _recentDeletedAt);
      final cleared = sync['recentClearedAt'];
      if (cleared is num && cleared > 0) _recentClearedAt = cleared.toInt();
    }
    // Existing libraries from before sync support keep their data with an old
    // clock; newer cloud records win on conflict, but missing records are kept.
    for (final track in _liked) {
      _likedUpdatedAt.putIfAbsent(track.videoId, () => 1);
      _likedDeletedAt.remove(track.videoId);
    }
    for (final playlist in _playlists) {
      _playlistUpdatedAt.putIfAbsent(playlist.id, () => 1);
      _playlistDeletedAt.remove(playlist.id);
    }
    for (final track in _recent) {
      _recentUpdatedAt.putIfAbsent(track.videoId, () => 1);
      _recentDeletedAt.remove(track.videoId);
    }
  }

  int _nextStamp(String key, Map<String, int> active, [Map<String, int>? deleted]) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final a = active[key] ?? 0;
    final d = deleted?[key] ?? 0;
    final previous = a > d ? a : d;
    return now > previous ? now : previous + 1;
  }

  static List<Track> _parseTracks(dynamic raw) => (raw is List ? raw : const [])
      .whereType<Map>()
      .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
      .where((t) => t.videoId.isNotEmpty)
      .toList();

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_saveNow());
    });
  }

  Future<void> _saveNow() async {
    final file = _file;
    if (file == null) return;
    final data = <String, dynamic>{
      'version': 2,
      'liked': _liked.map((t) => t.toJson()).toList(),
      'playlists': _playlists.map((p) => p.toJson()).toList(),
      'recent': _recent.map((t) => t.toJson()).toList(),
      'downloads': _downloads.values.map((e) => e.toJson()).toList(),
      'searchHistory': _searchHistory,
      'sync': {
        'liked': _likedUpdatedAt,
        'likedDeleted': _likedDeletedAt,
        'playlists': _playlistUpdatedAt,
        'playlistsDeleted': _playlistDeletedAt,
        'recent': _recentUpdatedAt,
        'recentDeleted': _recentDeletedAt,
        'recentClearedAt': _recentClearedAt,
      },
    };
    final text = jsonEncode(data);
    _saveQueue = _saveQueue.then((_) async {
      try {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        // ignore disk errors
      }
    });
    await _saveQueue;
  }

  /// Cancels pending debounce and writes immediately (used after downloads).
  Future<void> flush() async {
    _saveDebounce?.cancel();
    await _saveNow();
  }

  // --- Likes ---------------------------------------------------------------

  bool isLiked(String videoId) => _liked.any((t) => t.videoId == videoId);

  void toggleLike(Track track) {
    final stamp = _nextStamp(track.videoId, _likedUpdatedAt, _likedDeletedAt);
    final index = _liked.indexWhere((t) => t.videoId == track.videoId);
    if (index >= 0) {
      _liked.removeAt(index);
      _likedUpdatedAt.remove(track.videoId);
      _likedDeletedAt[track.videoId] = stamp;
    } else {
      _liked.insert(0, track);
      _likedDeletedAt.remove(track.videoId);
      _likedUpdatedAt[track.videoId] = stamp;
    }
    notifyListeners();
    _scheduleSave();
  }

  // --- History -------------------------------------------------------------

  void addRecent(Track track) {
    final stamp = _nextStamp(track.videoId, _recentUpdatedAt, _recentDeletedAt);
    _recent.removeWhere((t) => t.videoId == track.videoId);
    _recent.insert(0, track);
    _recentDeletedAt.remove(track.videoId);
    _recentUpdatedAt[track.videoId] = stamp;
    if (_recent.length > 80) {
      final removed = _recent.sublist(80);
      _recent.removeRange(80, _recent.length);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final t in removed) {
        _recentUpdatedAt.remove(t.videoId);
        _recentDeletedAt[t.videoId] = now;
      }
    }
    notifyListeners();
    _scheduleSave();
  }

  void clearRecent() {
    _recent.clear();
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentUpdatedAt.clear();
    _recentDeletedAt.clear();
    _recentClearedAt = now > _recentClearedAt ? now : _recentClearedAt + 1;
    notifyListeners();
    _scheduleSave();
  }

  void addSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    _searchHistory.remove(q);
    _searchHistory.insert(0, q);
    if (_searchHistory.length > 15) _searchHistory.removeRange(15, _searchHistory.length);
    notifyListeners();
    _scheduleSave();
  }

  void removeSearch(String query) {
    if (_searchHistory.remove(query)) {
      notifyListeners();
      _scheduleSave();
    }
  }

  void clearSearchHistory() {
    if (_searchHistory.isEmpty) return;
    _searchHistory.clear();
    notifyListeners();
    _scheduleSave();
  }

  // --- Local playlists -----------------------------------------------------

  LocalPlaylist createPlaylist(String name, {List<Track>? initialTracks}) {
    final trimmed = name.trim();
    final playlist = LocalPlaylist(
      id: 'local_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed.isEmpty ? 'Çalma listesi' : trimmed,
      tracks: List<Track>.of(initialTracks ?? const []),
    );
    final stamp = _nextStamp(playlist.id, _playlistUpdatedAt, _playlistDeletedAt);
    _playlistDeletedAt.remove(playlist.id);
    _playlistUpdatedAt[playlist.id] = stamp;
    _playlists.insert(0, playlist);
    notifyListeners();
    _scheduleSave();
    return playlist;
  }

  LocalPlaylist? playlistById(String id) {
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  void renamePlaylist(String id, String name) {
    final p = playlistById(id);
    final trimmed = name.trim();
    if (p == null || trimmed.isEmpty) return;
    p.name = trimmed;
    _playlistUpdatedAt[id] = _nextStamp(id, _playlistUpdatedAt, _playlistDeletedAt);
    notifyListeners();
    _scheduleSave();
  }

  void deletePlaylist(String id) {
    final stamp = _nextStamp(id, _playlistUpdatedAt, _playlistDeletedAt);
    _playlists.removeWhere((p) => p.id == id);
    _playlistUpdatedAt.remove(id);
    _playlistDeletedAt[id] = stamp;
    notifyListeners();
    _scheduleSave();
  }

  bool addToPlaylist(String playlistId, Track track) {
    final p = playlistById(playlistId);
    if (p == null) return false;
    if (p.tracks.any((t) => t.videoId == track.videoId)) return false;
    p.tracks.add(track);
    _playlistUpdatedAt[playlistId] = _nextStamp(playlistId, _playlistUpdatedAt, _playlistDeletedAt);
    notifyListeners();
    _scheduleSave();
    return true;
  }

  bool removeFromPlaylist(String playlistId, String videoId) {
    final p = playlistById(playlistId);
    if (p == null) return false;
    final before = p.tracks.length;
    p.tracks.removeWhere((t) => t.videoId == videoId);
    if (p.tracks.length == before) return false;
    _playlistUpdatedAt[playlistId] = _nextStamp(playlistId, _playlistUpdatedAt, _playlistDeletedAt);
    notifyListeners();
    _scheduleSave();
    return true;
  }

  List<LocalPlaylist> playlistsContaining(String videoId) =>
      _playlists.where((p) => p.tracks.any((t) => t.videoId == videoId)).toList();

  // --- Sync ----------------------------------------------------------------

  static int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  /// Snapshot sent to the sync server. Includes tombstones so deletions on one
  /// device are not resurrected by an older snapshot from another device.
  Map<String, dynamic> exportSyncState() {
    final liked = <Map<String, dynamic>>[];
    final likedIds = <String>{};
    for (final track in _liked) {
      likedIds.add(track.videoId);
      liked.add({
        'videoId': track.videoId,
        'track': track.toJson(),
        'updatedAt': _likedUpdatedAt[track.videoId] ?? 1,
        'deleted': false,
      });
    }
    _likedDeletedAt.forEach((videoId, updatedAt) {
      if (likedIds.contains(videoId)) return;
      liked.add({'videoId': videoId, 'updatedAt': updatedAt, 'deleted': true});
    });

    final playlists = <Map<String, dynamic>>[];
    final playlistIds = <String>{};
    for (final playlist in _playlists) {
      playlistIds.add(playlist.id);
      playlists.add({
        'id': playlist.id,
        'playlist': playlist.toJson(),
        'updatedAt': _playlistUpdatedAt[playlist.id] ?? 1,
        'deleted': false,
      });
    }
    _playlistDeletedAt.forEach((id, updatedAt) {
      if (playlistIds.contains(id)) return;
      playlists.add({'id': id, 'updatedAt': updatedAt, 'deleted': true});
    });

    final recent = <Map<String, dynamic>>[];
    final recentIds = <String>{};
    for (final track in _recent) {
      recentIds.add(track.videoId);
      recent.add({
        'videoId': track.videoId,
        'track': track.toJson(),
        'updatedAt': _recentUpdatedAt[track.videoId] ?? 1,
        'deleted': false,
      });
    }
    _recentDeletedAt.forEach((videoId, updatedAt) {
      if (recentIds.contains(videoId)) return;
      recent.add({'videoId': videoId, 'updatedAt': updatedAt, 'deleted': true});
    });

    return {
      'liked': liked,
      'playlists': playlists,
      'recent': recent,
      'recentClearedAt': _recentClearedAt,
    };
  }

  static Track? _parseSyncTrack(dynamic raw) {
    if (raw is! Map) return null;
    try {
      final track = Track.fromJson(Map<String, dynamic>.from(raw));
      return track.videoId.isEmpty ? null : track;
    } catch (_) {
      return null;
    }
  }

  /// Merges a snapshot returned by the sync server into the local library.
  /// Newer per-item updates win; tombstones propagate removals. Returns true
  /// when anything changed.
  bool applySyncState(Map<String, dynamic> rawState) {
    var changed = false;

    // --- Liked tracks ------------------------------------------------------
    final incomingLiked = rawState['liked'];
    if (incomingLiked is List) {
      final active = <String, Track>{for (final t in _liked) t.videoId: t};
      final activeTs = <String, int>{for (final t in _liked) t.videoId: _likedUpdatedAt[t.videoId] ?? 1};
      final deletedTs = <String, int>{..._likedDeletedAt};
      var categoryChanged = false;
      for (final raw in incomingLiked.whereType<Map>()) {
        final videoId = raw['videoId'];
        if (videoId is! String || videoId.isEmpty) continue;
        final ts = _asInt(raw['updatedAt']);
        final incomingDeleted = raw['deleted'] == true;
        final localTrack = active[videoId];
        final localDeletedTs = deletedTs[videoId];
        final localTs = localTrack != null ? (activeTs[videoId] ?? 1) : (localDeletedTs ?? 0);
        if (incomingDeleted) {
          if (localTrack != null) {
            if (ts < localTs) continue;
            active.remove(videoId);
            activeTs.remove(videoId);
            deletedTs[videoId] = ts;
            categoryChanged = true;
          } else if (localDeletedTs == null) {
            deletedTs[videoId] = ts;
            categoryChanged = true;
          } else if (ts > localDeletedTs) {
            deletedTs[videoId] = ts;
            categoryChanged = true;
          }
        } else {
          final track = _parseSyncTrack(raw['track']);
          if (track == null) continue;
          if (localTrack != null) {
            if (ts <= localTs) continue;
            active[videoId] = track;
            activeTs[videoId] = ts;
            categoryChanged = true;
          } else {
            if (localDeletedTs != null && ts <= localDeletedTs) continue;
            active[videoId] = track;
            activeTs[videoId] = ts;
            deletedTs.remove(videoId);
            categoryChanged = true;
          }
        }
      }
      if (categoryChanged) {
        final list = active.values.toList()
          ..sort((a, b) => (activeTs[b.videoId] ?? 0).compareTo(activeTs[a.videoId] ?? 0));
        _liked
          ..clear()
          ..addAll(list);
        _likedUpdatedAt
          ..clear()
          ..addAll(activeTs);
        _likedDeletedAt
          ..clear()
          ..addAll(deletedTs);
        changed = true;
      }
    }

    // --- Local playlists ---------------------------------------------------
    final incomingPlaylists = rawState['playlists'];
    if (incomingPlaylists is List) {
      final active = <String, LocalPlaylist>{for (final p in _playlists) p.id: p};
      final activeTs = <String, int>{for (final p in _playlists) p.id: _playlistUpdatedAt[p.id] ?? 1};
      final deletedTs = <String, int>{..._playlistDeletedAt};
      var categoryChanged = false;
      for (final raw in incomingPlaylists.whereType<Map>()) {
        final id = raw['id'];
        if (id is! String || id.isEmpty) continue;
        final ts = _asInt(raw['updatedAt']);
        final incomingDeleted = raw['deleted'] == true;
        final localPlaylist = active[id];
        final localDeletedTs = deletedTs[id];
        final localTs = localPlaylist != null ? (activeTs[id] ?? 1) : (localDeletedTs ?? 0);
        if (incomingDeleted) {
          if (localPlaylist != null) {
            if (ts < localTs) continue;
            active.remove(id);
            activeTs.remove(id);
            deletedTs[id] = ts;
            categoryChanged = true;
          } else if (localDeletedTs == null) {
            deletedTs[id] = ts;
            categoryChanged = true;
          } else if (ts > localDeletedTs) {
            deletedTs[id] = ts;
            categoryChanged = true;
          }
        } else {
          final rawPlaylist = raw['playlist'];
          if (rawPlaylist is! Map) continue;
          LocalPlaylist playlist;
          try {
            playlist = LocalPlaylist.fromJson(Map<String, dynamic>.from(rawPlaylist));
            if (playlist.id != id) {
              playlist = LocalPlaylist(
                id: id,
                name: playlist.name,
                tracks: playlist.tracks,
                createdAt: playlist.createdAt,
              );
            }
          } catch (_) {
            continue;
          }
          if (localPlaylist != null) {
            if (ts <= localTs) continue;
            active[id] = playlist;
            activeTs[id] = ts;
            categoryChanged = true;
          } else {
            if (localDeletedTs != null && ts <= localDeletedTs) continue;
            active[id] = playlist;
            activeTs[id] = ts;
            deletedTs.remove(id);
            categoryChanged = true;
          }
        }
      }
      if (categoryChanged) {
        final list = active.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _playlists
          ..clear()
          ..addAll(list);
        _playlistUpdatedAt
          ..clear()
          ..addAll(activeTs);
        _playlistDeletedAt
          ..clear()
          ..addAll(deletedTs);
        changed = true;
      }
    }

    // --- Recently played ---------------------------------------------------
    final incomingCleared = _asInt(rawState['recentClearedAt']);
    if (incomingCleared > _recentClearedAt) {
      _recentClearedAt = incomingCleared;
      changed = true;
    }
    final incomingRecent = rawState['recent'];
    if (incomingRecent is List) {
      final active = <String, Track>{for (final t in _recent) t.videoId: t};
      final activeTs = <String, int>{for (final t in _recent) t.videoId: _recentUpdatedAt[t.videoId] ?? 1};
      final deletedTs = <String, int>{..._recentDeletedAt};
      var categoryChanged = false;
      for (final raw in incomingRecent.whereType<Map>()) {
        final videoId = raw['videoId'];
        if (videoId is! String || videoId.isEmpty) continue;
        final ts = _asInt(raw['updatedAt']);
        if (ts <= _recentClearedAt) {
          if (active.containsKey(videoId) || activeTs.containsKey(videoId)) {
            active.remove(videoId);
            activeTs.remove(videoId);
            categoryChanged = true;
          }
          continue;
        }
        final incomingDeleted = raw['deleted'] == true;
        final localTrack = active[videoId];
        final localDeletedTs = deletedTs[videoId];
        final localTs = localTrack != null ? (activeTs[videoId] ?? 1) : (localDeletedTs ?? 0);
        if (incomingDeleted) {
          if (localTrack != null) {
            if (ts < localTs) continue;
            active.remove(videoId);
            activeTs.remove(videoId);
            deletedTs[videoId] = ts;
            categoryChanged = true;
          } else if (localDeletedTs == null) {
            deletedTs[videoId] = ts;
            categoryChanged = true;
          } else if (ts > localDeletedTs) {
            deletedTs[videoId] = ts;
            categoryChanged = true;
          }
        } else {
          final track = _parseSyncTrack(raw['track']);
          if (track == null) continue;
          if (localTrack != null) {
            if (ts <= localTs) continue;
            active[videoId] = track;
            activeTs[videoId] = ts;
            categoryChanged = true;
          } else {
            if (localDeletedTs != null && ts <= localDeletedTs) continue;
            active[videoId] = track;
            activeTs[videoId] = ts;
            deletedTs.remove(videoId);
            categoryChanged = true;
          }
        }
      }
      // Always drop records older than a newer clear marker.
      active.removeWhere((id, _) => (activeTs[id] ?? 0) <= _recentClearedAt);
      activeTs.removeWhere((_, ts) => ts <= _recentClearedAt);
      if (categoryChanged || active.length != _recent.length) {
        final sorted = active.entries.toList()..sort((a, b) => (activeTs[b.key] ?? 0).compareTo(activeTs[a.key] ?? 0));
        final visible = sorted.take(80).map((e) => e.value).toList();
        // Keep clocks for hidden older entries so repeated syncs stay stable.
        _recent
          ..clear()
          ..addAll(visible);
        _recentUpdatedAt
          ..clear()
          ..addAll(activeTs);
        _recentDeletedAt
          ..clear()
          ..addAll(deletedTs);
        changed = true;
      }
    }

    if (changed) {
      notifyListeners();
      _scheduleSave();
    }
    return changed;
  }

  // --- Downloads -----------------------------------------------------------

  DownloadEntry? downloadOf(String videoId) => _downloads[videoId];

  bool isDownloaded(String videoId) => _downloads.containsKey(videoId);

  Future<void> saveDownload(DownloadEntry entry) async {
    _downloads[entry.track.videoId] = entry;
    notifyListeners();
    await flush();
  }

  Future<void> removeDownload(String videoId, {bool deleteFile = true}) async {
    final entry = _downloads.remove(videoId);
    if (entry != null && deleteFile) {
      try {
        final f = File(entry.path);
        if (await f.exists()) await f.delete();
      } catch (_) {
        // ignore
      }
    }
    notifyListeners();
    await flush();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    super.dispose();
  }
}
