/// Core data models shared by the API layer, the player and the UI.
library;

class ArtistRef {
  const ArtistRef({required this.name, this.browseId});

  final String name;
  final String? browseId;

  factory ArtistRef.fromJson(Map<String, dynamic> json) => ArtistRef(
        name: json['name'] as String? ?? '',
        browseId: json['browseId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        if (browseId != null) 'browseId': browseId,
      };
}

/// A playable song (or music video's audio).
class Track {
  const Track({
    required this.videoId,
    required this.title,
    this.artists = const [],
    this.album,
    this.albumBrowseId,
    this.duration,
    this.thumbnail = '',
    this.isVideo = false,
  });

  final String videoId;
  final String title;
  final List<ArtistRef> artists;
  final String? album;
  final String? albumBrowseId;
  final Duration? duration;
  final String thumbnail;
  final bool isVideo;

  String get artistLine {
    final names = artists.map((a) => a.name.trim()).where((n) => n.isNotEmpty).toList();
    return names.isEmpty ? 'Bilinmeyen sanatçı' : names.join(', ');
  }

  ArtistRef? get primaryArtist {
    for (final a in artists) {
      if (a.browseId != null && a.browseId!.isNotEmpty) return a;
    }
    return artists.isEmpty ? null : artists.first;
  }

  Track copyWith({
    String? title,
    List<ArtistRef>? artists,
    String? album,
    String? albumBrowseId,
    Duration? duration,
    String? thumbnail,
    bool? isVideo,
  }) =>
      Track(
        videoId: videoId,
        title: title ?? this.title,
        artists: artists ?? this.artists,
        album: album ?? this.album,
        albumBrowseId: albumBrowseId ?? this.albumBrowseId,
        duration: duration ?? this.duration,
        thumbnail: thumbnail ?? this.thumbnail,
        isVideo: isVideo ?? this.isVideo,
      );

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        videoId: json['videoId'] as String? ?? '',
        title: json['title'] as String? ?? '',
        artists: (json['artists'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => ArtistRef.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        album: json['album'] as String?,
        albumBrowseId: json['albumBrowseId'] as String?,
        duration: json['durationMs'] is num
            ? Duration(milliseconds: (json['durationMs'] as num).toInt())
            : null,
        thumbnail: json['thumbnail'] as String? ?? '',
        isVideo: json['isVideo'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'artists': artists.map((a) => a.toJson()).toList(),
        if (album != null) 'album': album,
        if (albumBrowseId != null) 'albumBrowseId': albumBrowseId,
        if (duration != null) 'durationMs': duration!.inMilliseconds,
        'thumbnail': thumbnail,
        if (isVideo) 'isVideo': true,
      };

  @override
  bool operator ==(Object other) => other is Track && other.videoId == videoId;

  @override
  int get hashCode => videoId.hashCode;
}

enum MediaKind { song, video, album, playlist, artist }

/// A browsable / playable card shown in lists, carousels and search results.
class MediaEntry {
  const MediaEntry({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.thumbnail = '',
    this.videoId,
    this.browseId,
    this.browseParams,
    this.duration,
    this.track,
    this.year,
  });

  final MediaKind kind;
  final String id;
  final String title;
  final String subtitle;
  final String thumbnail;
  final String? videoId;
  final String? browseId;
  final String? browseParams;
  final Duration? duration;
  final Track? track;
  final String? year;

  bool get isPlayable => track != null;

  bool get isCollection =>
      browseId != null && (kind == MediaKind.album || kind == MediaKind.playlist);
}

class HomeSection {
  const HomeSection({required this.title, this.subtitle = '', required this.items});

  final String title;
  final String subtitle;
  final List<MediaEntry> items;
}

class RadioResult {
  const RadioResult({required this.tracks, this.lyricsBrowseId});

  final List<Track> tracks;
  final String? lyricsBrowseId;
}

class CollectionResult {
  const CollectionResult({
    required this.title,
    required this.subtitle,
    required this.secondSubtitle,
    required this.thumbnail,
    required this.tracks,
    this.continuation,
    this.isAlbum = false,
    this.artists = const [],
  });

  final String title;
  final String subtitle;
  final String secondSubtitle;
  final String thumbnail;
  final List<Track> tracks;
  final String? continuation;
  final bool isAlbum;

  /// Album artists (from the header strapline), used when track rows omit them.
  final List<ArtistRef> artists;
}

class CollectionPage {
  const CollectionPage({required this.tracks, this.continuation});

  final List<Track> tracks;
  final String? continuation;
}

class ArtistResult {
  const ArtistResult({
    required this.name,
    required this.thumbnail,
    required this.description,
    required this.monthlyListeners,
    this.radioVideoId,
    this.radioPlaylistId,
    this.radioParams,
    required this.topSongs,
    required this.sections,
    required this.about,
  });

  final String name;
  final String thumbnail;
  final String description;
  final String monthlyListeners;
  final String? radioVideoId;
  final String? radioPlaylistId;
  final String? radioParams;
  final List<Track> topSongs;
  final List<HomeSection> sections;
  final String about;
}

enum SearchFilter { songs, albums, artists, playlists, videos }

extension SearchFilterX on SearchFilter {
  String get label => switch (this) {
        SearchFilter.songs => 'Şarkılar',
        SearchFilter.albums => 'Albümler',
        SearchFilter.artists => 'Sanatçılar',
        SearchFilter.playlists => 'Çalma listeleri',
        SearchFilter.videos => 'Videolar',
      };

  /// InnerTube search filter params (verified against music.youtube.com).
  String get apiParams => switch (this) {
        SearchFilter.songs => 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D',
        SearchFilter.albums => 'EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D',
        SearchFilter.artists => 'EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D',
        SearchFilter.playlists => 'EgWKAQIoAWoKEAkQChAFEAMQBA%3D%3D',
        SearchFilter.videos => 'EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D',
      };
}

enum AudioQuality { low, medium, high }

extension AudioQualityX on AudioQuality {
  String get label => switch (this) {
        AudioQuality.low => 'Düşük (~48 kbps)',
        AudioQuality.medium => 'Orta (~128 kbps)',
        AudioQuality.high => 'Yüksek (~160 kbps)',
      };

  String get shortLabel => switch (this) {
        AudioQuality.low => 'Düşük',
        AudioQuality.medium => 'Orta',
        AudioQuality.high => 'Yüksek',
      };
}

enum PlayRepeatMode { off, all, one }

class LocalPlaylist {
  LocalPlaylist({
    required this.id,
    required this.name,
    List<Track>? tracks,
    DateTime? createdAt,
  })  : tracks = tracks ?? [],
        createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  final List<Track> tracks;
  final DateTime createdAt;

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) => LocalPlaylist(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Çalma listesi',
        tracks: (json['tracks'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };
}

class DownloadEntry {
  const DownloadEntry({
    required this.track,
    required this.path,
    required this.sizeBytes,
    required this.itag,
    required this.mimeType,
    required this.savedAt,
  });

  final Track track;
  final String path;
  final int sizeBytes;
  final int itag;
  final String mimeType;
  final DateTime savedAt;

  factory DownloadEntry.fromJson(Map<String, dynamic> json) => DownloadEntry(
        track: Track.fromJson(Map<String, dynamic>.from(json['track'] as Map? ?? {})),
        path: json['path'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        itag: (json['itag'] as num?)?.toInt() ?? 0,
        mimeType: json['mimeType'] as String? ?? 'audio/mp4',
        savedAt: DateTime.tryParse(json['savedAt'] as String? ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'track': track.toJson(),
        'path': path,
        'sizeBytes': sizeBytes,
        'itag': itag,
        'mimeType': mimeType,
        'savedAt': savedAt.toIso8601String(),
      };
}

class PlaylistRow {
  const PlaylistRow({required this.track, this.addedAt});

  final Track track;
  final DateTime? addedAt;
}
