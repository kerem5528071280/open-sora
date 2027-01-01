import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import '../core/models.dart';
import 'audio_handler.dart';

/// D-Bus name and object path exposed to Linux desktop media controls.
const mprisBusName = 'org.mpris.MediaPlayer2.opensora';
const mprisObjectPath = '/org/mpris/MediaPlayer2';

const _rootInterface = 'org.mpris.MediaPlayer2';
const _playerInterface = 'org.mpris.MediaPlayer2.Player';
const _noTrackPath = '/org/mpris/MediaPlayer2/TrackList/NoTrack';

/// Builds the MPRIS `Metadata` dictionary for a track.
Map<String, DBusValue> buildMprisMetadata(Track? track, Duration? duration) {
  if (track == null) {
    return {'mpris:trackid': DBusObjectPath(_noTrackPath)};
  }
  final sanitized = track.videoId.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
  final id = sanitized.isEmpty ? 'unknown' : sanitized;
  final metadata = <String, DBusValue>{
    'mpris:trackid': DBusObjectPath('/com/opensora/track/$id'),
    'xesam:title': DBusString(track.title),
    'xesam:artist': DBusArray(
      DBusSignature('s'),
      (() {
        final names = track.artists
            .map((a) => a.name.trim())
            .where((name) => name.isNotEmpty)
            .toList();
        return (names.isEmpty ? [track.artistLine] : names)
            .map((name) => DBusString(name));
      })(),
    ),
    'xesam:album': DBusString(track.album ?? ''),
    'xesam:url': DBusString('https://music.youtube.com/watch?v=${track.videoId}'),
  };
  if (track.thumbnail.trim().isNotEmpty) {
    metadata['mpris:artUrl'] = DBusString(track.thumbnail.trim());
  }
  final length = duration ?? track.duration;
  if (length != null && length.inMicroseconds > 0) {
    metadata['mpris:length'] = DBusInt64(length.inMicroseconds);
  }
  return metadata;
}

/// Exposes the Linux player over MPRIS so desktop environments, media keys,
/// Bluetooth headsets (AVRCP) and tools like `playerctl` can control playback.
class LinuxMprisService {
  LinuxMprisService(this.handler);

  final AuraAudioHandler handler;

  DBusClient? _client;
  _MprisObject? _object;
  Map<String, DBusValue> _lastPlayerProperties = const {};
  bool _started = false;
  bool _disposed = false;

  Future<void> start() async {
    if (_started || _disposed || !Platform.isLinux) return;
    _started = true;
    try {
      final client = DBusClient.session();
      final reply = await client.requestName(
        mprisBusName,
        flags: {DBusRequestNameFlag.doNotQueue},
      );
      if (reply != DBusRequestNameReply.primaryOwner &&
          reply != DBusRequestNameReply.alreadyOwner) {
        debugPrint('MPRIS: $mprisBusName is already owned by another instance');
        await client.close();
        return;
      }
      final object = _MprisObject(this);
      _client = client;
      _object = object;
      _lastPlayerProperties = object.playerProperties();
      await client.registerObject(object);
      handler.addListener(_onHandlerChanged);
    } catch (error) {
      debugPrint('MPRIS unavailable: $error');
      await _cleanup();
      _started = false;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    handler.removeListener(_onHandlerChanged);
    await _cleanup();
  }

  Future<void> _cleanup() async {
    final client = _client;
    _client = null;
    _object = null;
    if (client != null) {
      try {
        await client.close();
      } catch (_) {
        // Ignore bus shutdown errors.
      }
    }
  }

  void _onHandlerChanged() {
    final object = _object;
    if (_disposed || object == null) return;
    final next = object.playerProperties();
    final changed = <String, DBusValue>{};
    for (final entry in next.entries) {
      // Position changes continuously and must not be broadcast as a property
      // change; clients query it directly and receive Seeked signals instead.
      if (entry.key == 'Position') continue;
      if (_lastPlayerProperties[entry.key] != entry.value) {
        changed[entry.key] = entry.value;
      }
    }
    _lastPlayerProperties = next;
    if (changed.isNotEmpty) {
      unawaited(
        object
            .emitPropertiesChanged(
              _playerInterface,
              changedProperties: changed,
            )
            .catchError((Object _) {}),
      );
    }
  }
}

class _MprisObject extends DBusObject {
  _MprisObject(this.service) : super(DBusObjectPath(mprisObjectPath));

  final LinuxMprisService service;

  AuraAudioHandler get handler => service.handler;

  String get _playbackStatus {
    if (handler.current == null || handler.isStopped) return 'Stopped';
    return handler.isPlaying ? 'Playing' : 'Paused';
  }

  String get _loopStatus => switch (handler.repeatMode) {
        PlayRepeatMode.off => 'None',
        PlayRepeatMode.all => 'Playlist',
        PlayRepeatMode.one => 'Track',
      };

  Map<String, DBusValue> rootProperties() => {
        'CanQuit': const DBusBoolean(false),
        'CanRaise': const DBusBoolean(false),
        'HasTrackList': const DBusBoolean(false),
        'Identity': const DBusString('OpenSora'),
        'DesktopEntry': const DBusString('opensora'),
        'SupportedUriSchemes': DBusArray(DBusSignature('s')),
        'SupportedMimeTypes': DBusArray(DBusSignature('s')),
      };

  Map<String, DBusValue> playerProperties() {
    final track = handler.current;
    final hasTrack = track != null;
    return {
      'PlaybackStatus': DBusString(_playbackStatus),
      'LoopStatus': DBusString(_loopStatus),
      'Rate': const DBusDouble(1.0),
      'Shuffle': DBusBoolean(handler.shuffleEnabled),
      'Metadata': DBusDict.stringVariant(
        buildMprisMetadata(track, handler.duration),
      ),
      'Volume': DBusDouble(handler.volume.clamp(0.0, 1.0).toDouble()),
      'Position': DBusInt64(handler.position.inMicroseconds),
      'MinimumRate': const DBusDouble(1.0),
      'MaximumRate': const DBusDouble(1.0),
      'CanGoNext': DBusBoolean(hasTrack),
      'CanGoPrevious': DBusBoolean(hasTrack),
      'CanPlay': DBusBoolean(hasTrack),
      'CanPause': DBusBoolean(hasTrack),
      'CanSeek': DBusBoolean(hasTrack),
      'CanControl': const DBusBoolean(true),
    };
  }

  @override
  List<DBusIntrospectInterface> introspect() => [
        DBusIntrospectInterface(
          _rootInterface,
          methods: [
            DBusIntrospectMethod('Raise'),
            DBusIntrospectMethod('Quit'),
          ],
          properties: [
            DBusIntrospectProperty('CanQuit', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanRaise', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('HasTrackList', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('Identity', DBusSignature('s'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('DesktopEntry', DBusSignature('s'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('SupportedUriSchemes', DBusSignature('as'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('SupportedMimeTypes', DBusSignature('as'),
                access: DBusPropertyAccess.read),
          ],
        ),
        DBusIntrospectInterface(
          _playerInterface,
          methods: [
            DBusIntrospectMethod('Next'),
            DBusIntrospectMethod('Previous'),
            DBusIntrospectMethod('Pause'),
            DBusIntrospectMethod('PlayPause'),
            DBusIntrospectMethod('Stop'),
            DBusIntrospectMethod('Play'),
            DBusIntrospectMethod('Seek', args: [
              DBusIntrospectArgument(DBusSignature('x'),
                  DBusArgumentDirection.in_,
                  name: 'Offset'),
            ]),
            DBusIntrospectMethod('SetPosition', args: [
              DBusIntrospectArgument(DBusSignature('o'),
                  DBusArgumentDirection.in_,
                  name: 'TrackId'),
              DBusIntrospectArgument(DBusSignature('x'),
                  DBusArgumentDirection.in_,
                  name: 'Position'),
            ]),
            DBusIntrospectMethod('OpenUri', args: [
              DBusIntrospectArgument(DBusSignature('s'),
                  DBusArgumentDirection.in_,
                  name: 'Uri'),
            ]),
          ],
          signals: [
            DBusIntrospectSignal('Seeked', args: [
              DBusIntrospectArgument(DBusSignature('x'),
                  DBusArgumentDirection.out,
                  name: 'Position'),
            ]),
          ],
          properties: [
            DBusIntrospectProperty('PlaybackStatus', DBusSignature('s'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('LoopStatus', DBusSignature('s')),
            DBusIntrospectProperty('Rate', DBusSignature('d')),
            DBusIntrospectProperty('Shuffle', DBusSignature('b')),
            DBusIntrospectProperty('Metadata', DBusSignature('a{sv}'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('Volume', DBusSignature('d')),
            DBusIntrospectProperty('Position', DBusSignature('x'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('MinimumRate', DBusSignature('d'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('MaximumRate', DBusSignature('d'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanGoNext', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanGoPrevious', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanPlay', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanPause', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanSeek', DBusSignature('b'),
                access: DBusPropertyAccess.read),
            DBusIntrospectProperty('CanControl', DBusSignature('b'),
                access: DBusPropertyAccess.read),
          ],
        ),
      ];

  @override
  Future<DBusMethodResponse> getProperty(
    String interface,
    String name,
  ) async {
    if (interface == _rootInterface) {
      final value = rootProperties()[name];
      if (value == null) return DBusMethodErrorResponse.unknownProperty();
      return DBusGetPropertyResponse(value);
    }
    if (interface == _playerInterface) {
      final value = playerProperties()[name];
      if (value == null) return DBusMethodErrorResponse.unknownProperty();
      return DBusGetPropertyResponse(value);
    }
    return DBusMethodErrorResponse.unknownInterface();
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    if (interface == _rootInterface) {
      return DBusGetAllPropertiesResponse(rootProperties());
    }
    if (interface == _playerInterface) {
      final properties = playerProperties();
      // Keep internal bookkeeping snapshot in sync with what was just read.
      service._lastPlayerProperties = properties;
      return DBusGetAllPropertiesResponse(properties);
    }
    return DBusMethodErrorResponse.unknownInterface();
  }

  @override
  Future<DBusMethodResponse> setProperty(
    String interface,
    String name,
    DBusValue value,
  ) async {
    if (interface != _playerInterface) {
      return interface == _rootInterface
          ? DBusMethodErrorResponse.propertyReadOnly()
          : DBusMethodErrorResponse.unknownInterface();
    }
    switch (name) {
      case 'LoopStatus':
        final mode = switch (value.asString()) {
          'None' => PlayRepeatMode.off,
          'Track' => PlayRepeatMode.one,
          'Playlist' => PlayRepeatMode.all,
          _ => null,
        };
        if (mode == null) return DBusMethodErrorResponse.invalidArgs();
        handler.setPlayRepeatMode(mode);
        return DBusMethodSuccessResponse();
      case 'Shuffle':
        handler.setShuffle(value.asBoolean());
        return DBusMethodSuccessResponse();
      case 'Rate':
        if ((value.asDouble() - 1.0).abs() > 0.0001) {
          return DBusMethodErrorResponse.notSupported(
            'Only rate 1.0 is supported',
          );
        }
        return DBusMethodSuccessResponse();
      case 'Volume':
        handler.setVolume(value.asDouble().clamp(0.0, 1.0).toDouble());
        return DBusMethodSuccessResponse();
      case 'PlaybackStatus':
      case 'Metadata':
      case 'Position':
      case 'MinimumRate':
      case 'MaximumRate':
      case 'CanGoNext':
      case 'CanGoPrevious':
      case 'CanPlay':
      case 'CanPause':
      case 'CanSeek':
      case 'CanControl':
        return DBusMethodErrorResponse.propertyReadOnly();
      default:
        return DBusMethodErrorResponse.unknownProperty();
    }
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface == _rootInterface) {
      switch (call.name) {
        case 'Raise':
        case 'Quit':
          return DBusMethodSuccessResponse();
        default:
          return DBusMethodErrorResponse.unknownMethod();
      }
    }
    if (call.interface != null && call.interface != _playerInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (call.name) {
      case 'Next':
        await handler.next();
        return DBusMethodSuccessResponse();
      case 'Previous':
        await handler.previous();
        return DBusMethodSuccessResponse();
      case 'Pause':
        await handler.pause();
        return DBusMethodSuccessResponse();
      case 'PlayPause':
        await handler.togglePlayPause();
        return DBusMethodSuccessResponse();
      case 'Stop':
        await handler.stop();
        return DBusMethodSuccessResponse();
      case 'Play':
        await handler.play();
        return DBusMethodSuccessResponse();
      case 'Seek':
        if (call.signature != DBusSignature('x')) {
          return DBusMethodErrorResponse.invalidArgs();
        }
        final offset = call.values[0].asInt64();
        await _seekTo(handler.position + Duration(microseconds: offset));
        return DBusMethodSuccessResponse();
      case 'SetPosition':
        if (call.signature != DBusSignature('ox')) {
          return DBusMethodErrorResponse.invalidArgs();
        }
        final trackId = call.values[0].asObjectPath();
        final current = buildMprisMetadata(handler.current, handler.duration);
        final currentId = current['mpris:trackid'];
        if (currentId is! DBusObjectPath || currentId.value != trackId.value) {
          return DBusMethodErrorResponse.invalidArgs(
            'TrackId does not match the current track',
          );
        }
        final position = call.values[1].asInt64();
        await _seekTo(Duration(microseconds: position));
        return DBusMethodSuccessResponse();
      case 'OpenUri':
        return DBusMethodErrorResponse.notSupported();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  Future<void> _seekTo(Duration target) async {
    var clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    final duration = handler.duration;
    if (duration != null && clamped > duration) clamped = duration;
    await handler.seek(clamped);
    unawaited(
      emitSignal(
        _playerInterface,
        'Seeked',
        [DBusInt64(clamped.inMicroseconds)],
      ).catchError((Object _) {}),
    );
  }
}
