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
      // Drop entries whose files disappeared (e.g. cache cleared by the OS).
      _downloads.removeWhere((_, e) => !File(e.path).existsSync());
    } catch (_) {
      // Corrupted file: start with an empty library.
    }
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
      'version': 1,
      'liked': _liked.map((t) => t.toJson()).toList(),
      'playlists': _playlists.map((p) => p.toJson()).toList(),
      'recent': _recent.map((t) => t.toJson()).toList(),
      'downloads': _downloads.values.map((e) => e.toJson()).toList(),
      'searchHistory': _searchHistory,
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
    final index = _liked.indexWhere((t) => t.videoId == track.videoId);
    if (index >= 0) {
      _liked.removeAt(index);
    } else {
      _liked.insert(0, track);
    }
    notifyListeners();
    _scheduleSave();
  }

  // --- History -------------------------------------------------------------

  void addRecent(Track track) {
    _recent.removeWhere((t) => t.videoId == track.videoId);
    _recent.insert(0, track);
    if (_recent.length > 80) _recent.removeRange(80, _recent.length);
    notifyListeners();
    _scheduleSave();
  }

  void clearRecent() {
    _recent.clear();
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
    notifyListeners();
    _scheduleSave();
  }

  void deletePlaylist(String id) {
    _playlists.removeWhere((p) => p.id == id);
    notifyListeners();
    _scheduleSave();
  }

  bool addToPlaylist(String playlistId, Track track) {
    final p = playlistById(playlistId);
    if (p == null) return false;
    if (p.tracks.any((t) => t.videoId == track.videoId)) return false;
    p.tracks.add(track);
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
    notifyListeners();
    _scheduleSave();
    return true;
  }

  List<LocalPlaylist> playlistsContaining(String videoId) =>
      _playlists.where((p) => p.tracks.any((t) => t.videoId == videoId)).toList();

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
