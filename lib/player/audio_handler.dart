import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../core/stream_cache.dart';
import '../core/models.dart';
import '../core/music_api.dart';
import '../core/stream_resolver.dart';
import '../data/settings_controller.dart';

/// Creates the audio handler. On Android/iOS it registers with [AudioService]
/// (foreground service, notification & lock-screen controls); on desktop the
/// handler is used directly (just_audio + media_kit backend).
Future<AuraAudioHandler> createAudioHandler({
  required StreamResolver resolver,
  required MusicApi api,
  required SettingsController settings,
  void Function(Track track)? onTrackStarted,
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final handler = await AudioService.init(
      builder: () => AuraAudioHandler(
        resolver: resolver,
        api: api,
        settings: settings,
        onTrackStarted: onTrackStarted,
      ),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.opensora.music.channel.audio',
        androidNotificationChannelName: 'OpenSora müzik çalma',
        androidNotificationIcon: 'drawable/ic_stat_opensora',
        androidStopForegroundOnPause: true,
        androidNotificationOngoing: false,
        fastForwardInterval: Duration(seconds: 15),
        rewindInterval: Duration(seconds: 15),
      ),
    );
    return handler;
  }
  return AuraAudioHandler(
    resolver: resolver,
    api: api,
    settings: settings,
    onTrackStarted: onTrackStarted,
  );
}

/// Owns the playback queue and the [AudioPlayer].
class AuraAudioHandler extends BaseAudioHandler with ChangeNotifier, SeekHandler {
  AuraAudioHandler({
    required this.resolver,
    required this.api,
    required this.settings,
    this.onTrackStarted,
  }) {
    _player = AudioPlayer();
  }

  final StreamResolver resolver;
  final MusicApi api;
  final SettingsController settings;
  final void Function(Track track)? onTrackStarted;

  late final AudioPlayer _player;

  final List<Track> _queue = [];
  int _index = -1;
  bool _shuffle = false;
  List<Track>? _unshuffled;
  PlayRepeatMode _repeat = PlayRepeatMode.off;

  bool _initialized = false;
  bool _disposed = false;
  bool _loading = false;
  bool _advancing = false;
  bool _radioLoading = false;
  int _loadSeq = 0;
  String? _prefetchingVideoId;
  int _errorStreak = 0;
  double _volume = 1.0;
  String? _lastError;

  Timer? _sleepTimer;
  DateTime? _sleepAt;

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<Duration>? _positionSub;

  // --- Getters ---------------------------------------------------------------

  Track? get current => (_index >= 0 && _index < _queue.length) ? _queue[_index] : null;
  List<Track> get playQueue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  bool get hasQueue => _queue.isNotEmpty;
  List<Track> get upcoming =>
      (_index >= 0 && _index + 1 < _queue.length) ? List.unmodifiable(_queue.sublist(_index + 1)) : const [];
  bool get shuffleEnabled => _shuffle;
  PlayRepeatMode get repeatMode => _repeat;
  String? get lastError => _lastError;
  DateTime? get sleepAt => _sleepAt;
  bool get hasSleepTimer => _sleepTimer?.isActive ?? false;

  bool get isPlaying => _player.playing && _player.processingState != ProcessingState.completed;
  bool get isStopped => current != null && _player.processingState == ProcessingState.idle;
  bool get isLoading =>
      _loading ||
      _player.processingState == ProcessingState.loading ||
      _player.processingState == ProcessingState.buffering;
  Duration get position => _player.position;
  double get volume => _volume;
  Duration? get duration {
    final d = _player.duration;
    if (d != null && d > Duration.zero) return d;
    return current?.duration;
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get bufferedPositionStream => _player.bufferedPositionStream;

  // --- Lifecycle -------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {
      // Not supported on desktop; just_audio handles focus on mobile itself.
    }
    _stateSub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _onCompleted();
      }
      _broadcast();
      _notify();
    });
    _eventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stack) {
        if (!_loading) _onStreamError(error);
      },
    );
    _positionSub = _player.positionStream.listen((pos) {
      if (_errorStreak > 0 && pos > const Duration(seconds: 3)) _errorStreak = 0;
    });
    _broadcast();
  }

  @override
  void dispose() {
    _disposed = true;
    _sleepTimer?.cancel();
    unawaited(_stateSub?.cancel());
    unawaited(_eventSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // --- Media item / system state ---------------------------------------------

  MediaItem _toMediaItem(Track t, {String? url}) => MediaItem(
        id: t.videoId,
        album: t.album ?? '',
        title: t.title,
        artist: t.artistLine,
        duration: t.duration,
        artUri: t.thumbnail.isEmpty ? null : Uri.tryParse(t.thumbnail),
        extras: {'url': url},
      );

  void _syncSystemQueue() {
    queue.add(_queue.map((t) => _toMediaItem(t)).toList());
    _broadcast();
  }

  void _broadcast() {
    if (_disposed) return;
    final playing = isPlaying;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (_player.processingState) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index < 0 ? null : _index,
      shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: switch (_repeat) {
        PlayRepeatMode.off => AudioServiceRepeatMode.none,
        PlayRepeatMode.all => AudioServiceRepeatMode.all,
        PlayRepeatMode.one => AudioServiceRepeatMode.one,
      },
    ));
  }

  // --- Playback core ---------------------------------------------------------

  void _startPlay() {
    _player.play().catchError((Object error) {
      if (error is PlayerInterruptedException) return;
      if (!_loading) _onStreamError(error);
    });
  }

  Future<void> _loadCurrent({bool autoPlay = true}) async {
    final track = current;
    if (track == null) return;
    final seq = ++_loadSeq;
    _loading = true;
    _lastError = null;
    mediaItem.add(_toMediaItem(track));
    _notify();
    try {
      if (_player.playing) {
        try {
          await _player.pause();
        } catch (_) {}
        if (seq != _loadSeq || _disposed) return;
      }
      final stream = await resolver.resolve(track);
      if (seq != _loadSeq || _disposed) return;
      String playPath;
      if (stream.isLocal) {
        playPath = stream.url;
      } else {
        // Download the track completely to a local cache file first. Playing a
        // local file keeps network hiccups, expiring googlevideo tokens and
        // libmpv's short network timeout out of the playback path entirely.
        final key = StreamCache.keyFor(track.videoId, stream, settings.quality.name);
        final file = await StreamCache.instance.ensureCached(
          key: key,
          stream: stream,
          refresh: () => resolver.refresh(track),
          isCancelled: () => seq != _loadSeq || _disposed,
        );
        if (seq != _loadSeq || _disposed) return;
        playPath = file.path;
      }
      await _player.setFilePath(playPath);
      if (seq != _loadSeq || _disposed) return;
      _loading = false;
      mediaItem.add(_toMediaItem(track, url: stream.url));
      if (autoPlay) {
        _startPlay();
        onTrackStarted?.call(track);
      }
      _broadcast();
      _notify();
      unawaited(_prefetchNext());
      unawaited(_maybeExtendRadio());
    } catch (error) {
      if (seq != _loadSeq || _disposed) return;
      _loading = false;
      if (error is PlayerInterruptedException) return;
      if (error is StreamCacheCancelled) return;
      _lastError = _friendlyError(error);
      _notify();
      _broadcast();
      _handleLoadFailure();
    }
  }

  Future<void> _prefetchNext() async {
    final nextIndex = _index + 1;
    if (nextIndex >= _queue.length) return;
    final track = _queue[nextIndex];
    if (_prefetchingVideoId != null) return;
    _prefetchingVideoId = track.videoId;
    try {
      final stream = await resolver.resolve(track);
      if (stream.isLocal) return;
      final key = StreamCache.keyFor(track.videoId, stream, settings.quality.name);
      await StreamCache.instance.ensureCached(
        key: key,
        stream: stream,
        refresh: () => resolver.refresh(track),
      );
    } catch (_) {
      // Prefetch is best effort; playback will retry when the track starts.
    } finally {
      if (_prefetchingVideoId == track.videoId) _prefetchingVideoId = null;
    }
  }

  void _handleLoadFailure() {
    if (_disposed) return;
    if (_errorStreak >= 2 || _index + 1 >= _queue.length) {
      // Give up on this track; the user can retry or skip.
      unawaited(_player.pause().catchError((_) {}));
      _broadcast();
      _notify();
      return;
    }
    _errorStreak++;
    _index++;
    unawaited(_loadCurrent());
  }

  void _onStreamError(Object error) {
    if (_disposed || error is PlayerInterruptedException) return;
    _lastError = _friendlyError(error);
    final id = current?.videoId;
    if (id != null) resolver.invalidate(id);
    _notify();
    _handleLoadFailure();
  }

  String _friendlyError(Object error) {
    if (error is MusicApiException) return error.message;
    if (error is StreamCacheException) return error.message;
    if (error is PlayerException) return 'Oynatma hatası: ${error.message ?? 'bilinmeyen'}';
    final s = error.toString();
    if (s.contains('SocketException') || s.contains('Failed host lookup')) return 'İnternet bağlantısı yok.';
    if (s.contains('403')) return 'Akış sunucusu isteği reddetti (403).';
    return 'Parça oynatılamadı.';
  }

  // --- Queue / radio -----------------------------------------------------------

  /// Replaces the queue with [tracks] and starts playing at [startIndex].
  /// When [shuffle] is true the chosen track plays first and the rest is shuffled.
  Future<void> playTracks(List<Track> tracks, {int startIndex = 0, bool shuffle = false}) async {
    final list = tracks.where((t) => t.videoId.isNotEmpty).toList();
    if (list.isEmpty) return;
    final start = startIndex.clamp(0, list.length - 1);
    _queue
      ..clear()
      ..addAll(list);
    _errorStreak = 0;
    if (shuffle) {
      _shuffle = true;
      _unshuffled = List.of(list);
      final picked = _queue.removeAt(start);
      _queue.shuffle();
      _queue.insert(0, picked);
    } else {
      _shuffle = false;
      _unshuffled = null;
      if (start != 0) {
        final picked = _queue.removeAt(start);
        _queue.insert(0, picked);
      }
    }
    _index = 0;
    _syncSystemQueue();
    _notify();
    await _loadCurrent();
  }

  Future<void> _maybeExtendRadio() async {
    if (!settings.autoplayRadio) return;
    if (_queue.length - 1 - _index >= 5) return;
    await _extendRadio();
  }

  /// Appends similar tracks (YouTube Music "Mix") to the end of the queue based
  /// on the last queued track. Returns true when something was added.
  Future<bool> _extendRadio() async {
    if (_radioLoading || _queue.isEmpty) return false;
    _radioLoading = true;
    try {
      final seed = _queue.last;
      final result = await api.getNext(videoId: seed.videoId);
      final existing = _queue.map((t) => t.videoId).toSet();
      final fresh = <Track>[];
      final freshIds = <String>{};
      for (final t in result.tracks) {
        if (t.videoId == seed.videoId) continue;
        if (existing.contains(t.videoId) || freshIds.contains(t.videoId)) continue;
        freshIds.add(t.videoId);
        fresh.add(t);
      }
      if (fresh.isEmpty) return false;
      _queue.addAll(fresh);
      _unshuffled?.addAll(fresh);
      _syncSystemQueue();
      _notify();
      return true;
    } catch (_) {
      return false;
    } finally {
      _radioLoading = false;
    }
  }

  void _onCompleted() {
    if (_advancing || _disposed) return;
    if (_repeat == PlayRepeatMode.one && current != null) {
      _advancing = true;
      () async {
        try {
          await _player.seek(Duration.zero);
          _startPlay();
        } catch (_) {
          // ignore
        } finally {
          _advancing = false;
        }
      }();
      return;
    }
    unawaited(_autoAdvance());
  }

  Future<void> _autoAdvance() async {
    if (_advancing || _disposed) return;
    _advancing = true;
    try {
      if (_index + 1 < _queue.length) {
        _index++;
        await _loadCurrent();
        return;
      }
      if (_repeat == PlayRepeatMode.all && _queue.isNotEmpty) {
        _index = 0;
        await _loadCurrent();
        return;
      }
      if (settings.autoplayRadio && current != null) {
        final added = await _extendRadio();
        if (added && _index + 1 < _queue.length) {
          _index++;
          await _loadCurrent();
          return;
        }
      }
      // End of queue.
      try {
        await _player.pause();
        await _player.seek(Duration.zero);
      } catch (_) {}
      _broadcast();
      _notify();
    } finally {
      _advancing = false;
    }
  }

  // --- Transport (also called by audio_service) --------------------------------

  Future<void> setVolume(double value) async {
    final v = value.clamp(0.0, 1.0).toDouble();
    if ((_volume - v).abs() < 0.001) return;
    _volume = v;
    _notify();
    try {
      await _player.setVolume(v);
    } catch (_) {
      // Volume control is best-effort on backends without support.
    }
  }

  @override
  Future<void> play() async {
    _errorStreak = 0;
    if (_index < 0 || _queue.isEmpty) return;
    if (_loading) return;
    if (_player.playing && _player.processingState != ProcessingState.completed) return;
    final state = _player.processingState;
    if (state == ProcessingState.completed) {
      try {
        await _player.seek(Duration.zero);
      } catch (_) {}
    }
    if (state == ProcessingState.idle) {
      await _loadCurrent();
      return;
    }
    _startPlay();
    _broadcast();
    _notify();
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (_) {}
    _broadcast();
    _notify();
  }

  Future<void> togglePlayPause() async {
    _errorStreak = 0;
    if (_player.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> skipToPrevious() => previous();

  Future<void> next() async {
    if (_advancing || _queue.isEmpty) return;
    _errorStreak = 0;
    _advancing = true;
    try {
      if (_index + 1 < _queue.length) {
        _index++;
        await _loadCurrent();
        return;
      }
      if (_repeat == PlayRepeatMode.all) {
        _index = 0;
        await _loadCurrent();
        return;
      }
      if (settings.autoplayRadio && current != null) {
        final added = await _extendRadio();
        if (added && _index + 1 < _queue.length) {
          _index++;
          await _loadCurrent();
        }
      }
    } finally {
      _advancing = false;
    }
  }

  Future<void> previous() async {
    _errorStreak = 0;
    if (_player.position > const Duration(seconds: 3) || _index <= 0) {
      try {
        await _player.seek(Duration.zero);
      } catch (_) {}
      return;
    }
    _index--;
    await _loadCurrent();
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await _player.seek(position);
    } catch (_) {}
    _broadcast();
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
    await super.stop();
    _broadcast();
    _notify();
  }

  void setShuffle(bool enabled) {
    if (_shuffle == enabled) return;
    toggleShuffle();
  }

  void setPlayRepeatMode(PlayRepeatMode mode) {
    if (_repeat == mode) return;
    _repeat = mode;
    _broadcast();
    _notify();
  }

  void toggleShuffle() {
    final cur = current;
    if (!_shuffle) {
      _unshuffled = List.of(_queue);
      _shuffle = true;
      if (cur != null && _index >= 0) {
        final upcoming = _queue.sublist(_index + 1)..shuffle();
        _queue
          ..removeRange(_index + 1, _queue.length)
          ..addAll(upcoming);
      }
    } else {
      _shuffle = false;
      final original = _unshuffled;
      _unshuffled = null;
      if (original != null && cur != null) {
        final newIndex = original.indexWhere((t) => t.videoId == cur.videoId);
        if (newIndex >= 0) {
          _queue
            ..clear()
            ..addAll(original);
          _index = newIndex;
        }
      }
    }
    _syncSystemQueue();
    _notify();
  }

  void cycleRepeatMode() {
    _repeat = switch (_repeat) {
      PlayRepeatMode.off => PlayRepeatMode.all,
      PlayRepeatMode.all => PlayRepeatMode.one,
      PlayRepeatMode.one => PlayRepeatMode.off,
    };
    _broadcast();
    _notify();
  }

  // --- Queue editing -----------------------------------------------------------

  void playNext(Track track) {
    if (_index < 0 || _queue.isEmpty) {
      unawaited(playTracks([track]));
      return;
    }
    final curId = current?.videoId;
    final existing = _queue.indexWhere((t) => t.videoId == track.videoId);
    if (existing == _index) return; // already playing
    if (existing > _index) _queue.removeAt(existing);
    _queue.insert(_index + 1, track);
    final un = _unshuffled;
    if (un != null && curId != null) {
      un.removeWhere((t) => t.videoId == track.videoId && t.videoId != curId);
      final ci = un.indexWhere((t) => t.videoId == curId);
      if (ci >= 0) {
        un.insert(ci + 1, track);
      } else {
        un.add(track);
      }
    }
    _syncSystemQueue();
    _notify();
  }

  void addToQueue(Track track) {
    if (_index < 0 || _queue.isEmpty) {
      unawaited(playTracks([track]));
      return;
    }
    _queue.add(track);
    _unshuffled?.add(track);
    _syncSystemQueue();
    _notify();
  }

  /// Removes the queue entry at [queueIndex] (absolute index, including history).
  Future<void> removeAt(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length) return;
    if (queueIndex == _index) {
      final wasPlaying = _player.playing;
      final removed = _queue.removeAt(queueIndex);
      _removeFromUnshuffled(removed, keepCurrent: false);
      if (_queue.isEmpty) {
        _index = -1;
        _loadSeq++;
        try {
          await _player.stop();
        } catch (_) {}
        mediaItem.add(null);
        _syncSystemQueue();
        _notify();
        return;
      }
      if (queueIndex >= _queue.length) {
        _index = _queue.length - 1;
      } else {
        _index = queueIndex;
      }
      _syncSystemQueue();
      await _loadCurrent(autoPlay: wasPlaying);
      return;
    }
    final removed = _queue.removeAt(queueIndex);
    if (queueIndex < _index) _index--;
    _removeFromUnshuffled(removed, keepCurrent: true);
    _syncSystemQueue();
    _notify();
  }

  void _removeFromUnshuffled(Track removed, {required bool keepCurrent}) {
    final un = _unshuffled;
    if (un == null) return;
    final curId = current?.videoId;
    un.removeWhere((t) => t.videoId == removed.videoId && (!keepCurrent || t.videoId != curId));
  }

  Future<void> jumpTo(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length || queueIndex == _index) return;
    _errorStreak = 0;
    _index = queueIndex;
    _syncSystemQueue();
    await _loadCurrent();
  }

  /// Moves the entry at [from] to the final position [to] (both absolute).
  void moveInQueue(int from, int to) {
    if (from < 0 || from >= _queue.length || to < 0 || to >= _queue.length || from == to) return;
    final curId = current?.videoId;
    final item = _queue.removeAt(from);
    _queue.insert(to, item);
    if (curId != null) {
      final newIndex = _queue.indexWhere((t) => t.videoId == curId);
      if (newIndex >= 0) _index = newIndex;
    }
    final un = _unshuffled;
    if (un != null) {
      un.remove(item);
      var insertAt = 0;
      for (var i = to - 1; i >= 0; i--) {
        final idx = un.indexOf(_queue[i]);
        if (idx >= 0) {
          insertAt = idx + 1;
          break;
        }
      }
      un.insert(insertAt.clamp(0, un.length), item);
    }
    _syncSystemQueue();
    _notify();
  }

  Future<void> clearQueue() async {
    _loadSeq++;
    _index = -1;
    _queue.clear();
    _unshuffled = null;
    try {
      await _player.stop();
    } catch (_) {}
    mediaItem.add(null);
    _syncSystemQueue();
    _notify();
  }

  // --- Sleep timer --------------------------------------------------------------

  void setSleepTimer(Duration? delay) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (delay == null) {
      _sleepAt = null;
    } else {
      _sleepAt = DateTime.now().add(delay);
      _sleepTimer = Timer(delay, () {
        _sleepTimer = null;
        _sleepAt = null;
        unawaited(pause());
        _notify();
      });
    }
    _notify();
  }
}
