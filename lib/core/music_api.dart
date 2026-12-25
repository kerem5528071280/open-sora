import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'format.dart';
import 'models.dart';

/// User-Agent of the YouTube iOS app (legacy fallback stream client).
const String kIosUserAgent =
    'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)';
const String _iosClientVersion = '20.10.4';

/// The visionOS InnerTube client returns direct audio URLs without PO tokens
/// and (unlike the IOS client) without restrictive Range limits, so libmpv /
/// ExoPlayer can stream the whole track with open-ended Range requests.
const String kVisionUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
const String _visionClientVersion = '1.02';
const String _browserUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36';
// ignore: constant_identifier_names
const String _fallbackClientVersion = '1.20261213.16.00';
const String _fallbackVisitorData =
    'CgtldWlES29iVlJWTSiPy7rZBjIKCgJUUhIEGgAgGUgBYrICCq8CQ3VBQkNBVVNrZ0VCcmRwT0NTX1pDMVpGX2FzR05HYnJpVE1QTnpMRWtJV1J1eWd0WlNDNXZ3VXZMeVYxU3pTZm5NTGhLSS1CRVplcXlDRVFRQjhDYlljNy14MVJhd2hrX20zMmxkTmtzTEFOSFU4RWpIZDYwalZPVDVpQVdnaGtvdmxuMHpyLXoxUmFYZ3hWRHRGc3NwS0NfT19hR0E2WE1ab1pxZjU1VTNvM004UlpfM3NvOXg4dHBnZlQyMWFLLWR4QldrTHRxQjlSalNnRk1rVUJ6eDh3NmxFbEpFRXc1dlpkUGhaNFI3NDZDOWlWY01LS2cwcUFpdTFQdGdfWUQtM01WTjVrMjhCeFhKbV9wU3c0RDliZFU5OEVGbW91SmItQUEtUm5ZbkFpakFv';

class MusicApiException implements Exception {
  MusicApiException(this.message, {this.isNetwork = false});

  final String message;
  final bool isNetwork;

  @override
  String toString() => message;
}

class StreamInfo {
  const StreamInfo({
    required this.url,
    required this.itag,
    required this.mimeType,
    required this.bitrate,
    required this.expiresAt,
    this.contentLength = 0,
  });

  final String url;
  final int itag;
  final String mimeType;
  final int bitrate;
  final DateTime expiresAt;

  /// Size of the audio stream in bytes (0 when unknown).
  final int contentLength;

  String get extension => mimeType.contains('webm') ? 'webm' : 'm4a';
}

/// Minimal, dependency-free client for YouTube Music's private InnerTube API.
/// Unofficial: endpoints may change without notice.
class MusicApi {
  MusicApi({http.Client? httpClient, this.hl = 'tr', this.gl = 'TR'})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  String hl;
  String gl;

  String? _visitorData;
  String? _clientVersion;
  Future<void>? _sessionFuture;

  void updateLocale(String newHl, String newGl) {
    hl = newHl;
    gl = newGl;
  }

  // ---------------------------------------------------------------------------
  // Transport
  // ---------------------------------------------------------------------------

  Future<void> _ensureSession() => _sessionFuture ??= _loadSession();

  Future<void> _loadSession() async {
    try {
      final res = await _http
          .get(Uri.parse('https://music.youtube.com/'), headers: {'User-Agent': _browserUserAgent})
          .timeout(const Duration(seconds: 10));
      final body = utf8.decode(res.bodyBytes, allowMalformed: true);
      _visitorData = RegExp(r'"VISITOR_DATA":"([^"]+)"').firstMatch(body)?.group(1);
      _clientVersion = RegExp(r'"INNERTUBE_CLIENT_VERSION":"([^"]+)"').firstMatch(body)?.group(1);
    } catch (_) {
      // Offline / blocked: fall back to baked-in defaults.
    }
    if (_visitorData == null || _visitorData!.isEmpty) _visitorData = _fallbackVisitorData;
    if (_clientVersion == null || _clientVersion!.isEmpty) _clientVersion = _fallbackClientVersion;
  }

  Future<Map<String, dynamic>> _webPost(String endpoint, Map<String, dynamic> body) async {
    await _ensureSession();
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': _clientVersion,
          'hl': hl,
          'gl': gl,
          'visitorData': _visitorData,
        },
        'user': {'lockedSafetyMode': false},
        'request': {'useSsl': true},
      },
      ...body,
    };
    http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false'),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _browserUserAgent,
              'Origin': 'https://music.youtube.com',
              'Referer': 'https://music.youtube.com/',
              'X-Goog-Visitor-Id': _visitorData!,
              'Accept-Language': '$hl-$gl,$hl;q=0.9',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw MusicApiException('Bağlantı zaman aşımına uğradı. İnternetini kontrol et.', isNetwork: true);
    } catch (_) {
      throw MusicApiException('İnternete bağlanılamadı. Bağlantını kontrol et.', isNetwork: true);
    }
    if (res.statusCode != 200) {
      throw MusicApiException('Müzik servisi hata döndürdü (${res.statusCode}).', isNetwork: true);
    }
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      return decoded;
    } catch (_) {
      throw MusicApiException('Beklenmeyen sunucu yanıtı.', isNetwork: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<List<MediaEntry>> search(String query, {SearchFilter filter = SearchFilter.songs}) async {
    final data = await _webPost('search', {'query': query, 'params': filter.apiParams});
    final sections =
        at(data, ['contents', 'tabbedSearchResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents']);
    var contents = const <dynamic>[];
    if (sections is List) {
      for (final s in sections) {
        final direct = at(s, ['musicShelfRenderer', 'contents']);
        if (direct is List && direct.isNotEmpty) {
          contents = direct;
          break;
        }
        final nested = at(s, ['itemSectionRenderer', 'contents', 0, 'musicShelfRenderer', 'contents']);
        if (nested is List && nested.isNotEmpty) {
          contents = nested;
          break;
        }
      }
    }
    final items = <MediaEntry>[];
    for (final c in contents) {
      final map = at(c, ['musicResponsiveListItemRenderer']);
      if (map is! Map) continue;
      final item = _parseResponsive(
        Map<String, dynamic>.from(map),
        kindForPlayable: filter == SearchFilter.videos ? MediaKind.video : MediaKind.song,
      );
      if (item != null) items.add(item);
    }
    return items;
  }

  // ---------------------------------------------------------------------------
  // Home
  // ---------------------------------------------------------------------------

  Future<List<HomeSection>> getHome() async {
    final data = await _webPost('browse', {'browseId': 'FEmusic_home'});
    final sections =
        at(data, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents']);
    final out = <HomeSection>[];
    if (sections is! List) return out;
    for (final s in sections) {
      final car = at(s, ['musicCarouselShelfRenderer']);
      if (car is! Map) continue;
      final header = at(car, ['header', 'musicCarouselShelfBasicHeaderRenderer']);
      final title = cleanText(runsText(at(header, ['title'])));
      final subtitle = cleanText(runsText(at(header, ['strapline'])));
      final contents = car['contents'];
      if (contents is! List) continue;
      final items = <MediaEntry>[];
      for (final c in contents) {
        final two = at(c, ['musicTwoRowItemRenderer']);
        if (two is Map) {
          final item = _parseTwoRow(Map<String, dynamic>.from(two));
          if (item != null) items.add(item);
          continue;
        }
        final resp = at(c, ['musicResponsiveListItemRenderer']);
        if (resp is Map) {
          final item = _parseResponsive(Map<String, dynamic>.from(resp));
          if (item != null) items.add(item);
        }
      }
      if (items.isNotEmpty) {
        out.add(HomeSection(title: title.isEmpty ? 'Senin için' : title, subtitle: subtitle, items: items));
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Album / playlist
  // ---------------------------------------------------------------------------

  Future<CollectionResult> getCollection(String browseId, {String? params}) async {
    final data = await _webPost('browse', {
      'browseId': browseId,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    return _parseCollection(data, browseId);
  }

  CollectionResult _parseCollection(Map<String, dynamic> data, String browseId) {
    final header = findMap(data, 'musicResponsiveHeaderRenderer') ??
        findMap(data, 'musicDetailHeaderRenderer') ??
        findMap(data, 'musicEditablePlaylistDetailHeaderRenderer');
    final title = cleanText(runsText(at(header, ['title'])));
    final rawSubtitle = runsText(at(header, ['subtitle']));
    final strapline = cleanText(runsText(at(header, ['straplineTextOne'])));
    final secondSubtitle = cleanText(runsText(at(header, ['secondSubtitle'])));
    final thumb = thumbFrom(header);

    // Album artists live in `straplineTextOne` (subtitle only has "Single • 2021").
    final headerArtists = <ArtistRef>[];
    final straplineRuns = at(header, ['straplineTextOne', 'runs']);
    if (straplineRuns is List) {
      for (final run in straplineRuns) {
        final txt = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
        if (txt.isEmpty || txt == '•') continue;
        final bid = browseIdOf(run);
        if (pageTypeOf(run) == 'MUSIC_PAGE_TYPE_ARTIST' && bid != null) {
          headerArtists.add(ArtistRef(name: txt, browseId: bid));
        }
      }
    }

    final lowerSub = rawSubtitle.toLowerCase();
    final lowerStrapline = strapline.toLowerCase();
    final isAlbum = browseId.startsWith('MPRE') ||
        browseId.startsWith('OLAK') ||
        (!lowerSub.contains('listesi') &&
            !lowerStrapline.contains('listesi') &&
            !lowerSub.contains('playlist') &&
            !lowerStrapline.contains('playlist') &&
            !lowerSub.contains('mix') &&
            !lowerStrapline.contains('mix') &&
            !browseId.startsWith('VL'));

    if (headerArtists.isEmpty && isAlbum && strapline.isNotEmpty) {
      headerArtists.add(ArtistRef(name: strapline));
    }
    final subtitle = cleanSubtitle([strapline, runsText(at(header, ['subtitle']))].where((s) => s.trim().isNotEmpty).join(' • '));

    Map<String, dynamic>? shelf = findMap(data, 'musicPlaylistShelfRenderer');
    shelf ??= at(data, [
      'contents',
      'twoColumnBrowseResultsRenderer',
      'secondaryContents',
      'sectionListRenderer',
      'contents',
      0,
      'musicShelfRenderer',
    ]) as Map<String, dynamic>?;
    shelf ??= findMap(data, 'musicShelfRenderer');
    final tracks = <Track>[];
    if (shelf != null) {
      final contents = shelf['contents'];
      if (contents is List) {
        tracks.addAll(_parseTracksFromContents(
          contents,
          albumHint: isAlbum ? title : null,
          albumBrowseHint: isAlbum ? browseId : null,
          artistHint: headerArtists,
        ));
      }
    }
    return CollectionResult(
      title: title.isEmpty ? 'Çalma listesi' : title,
      subtitle: subtitle,
      secondSubtitle: secondSubtitle,
      thumbnail: thumb,
      tracks: tracks,
      continuation: _continuationOf(shelf),
      isAlbum: isAlbum,
      artists: headerArtists,
    );
  }

  Future<CollectionPage> getCollectionMore(
    String browseId,
    String continuation, {
    String? params,
    String? albumTitle,
    String? albumBrowseId,
    List<ArtistRef>? artistHint,
  }) async {
    final data = await _webPost('browse', {
      'continuation': continuation,
      'browseId': browseId,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    Map<String, dynamic>? cont = findMap(data, 'musicPlaylistShelfContinuation') ?? findMap(data, 'musicShelfContinuation');
    cont ??= findMap(data, 'musicPlaylistShelfRenderer') ?? findMap(data, 'musicShelfRenderer');
    final contents = cont?['contents'];
    final tracks = contents is List
        ? _parseTracksFromContents(contents, albumHint: albumTitle, albumBrowseHint: albumBrowseId, artistHint: artistHint)
        : <Track>[];
    return CollectionPage(tracks: tracks, continuation: _continuationOf(cont));
  }

  List<Track> _parseTracksFromContents(
    List<dynamic> contents, {
    String? albumHint,
    String? albumBrowseHint,
    List<ArtistRef>? artistHint,
  }) {
    final tracks = <Track>[];
    for (final c in contents) {
      final resp = at(c, ['musicResponsiveListItemRenderer']);
      if (resp is! Map) continue;
      final item = _parseResponsive(
        Map<String, dynamic>.from(resp),
        albumHint: albumHint,
        albumBrowseIdHint: albumBrowseHint,
        artistHint: artistHint,
      );
      final t = item?.track;
      if (t != null) tracks.add(t);
    }
    return tracks;
  }

  // ---------------------------------------------------------------------------
  // Artist
  // ---------------------------------------------------------------------------

  Future<ArtistResult> getArtist(String browseId) async {
    final data = await _webPost('browse', {'browseId': browseId});
    final header = findMap(data, 'musicImmersiveHeaderRenderer') ?? findMap(data, 'musicVisualHeaderRenderer');
    final name = cleanText(runsText(at(header, ['title'])));
    final thumb = thumbFrom(header);
    final monthly = cleanText(runsText(at(header, ['monthlyListenerCount'])));
    var description = cleanText(runsText(at(header, ['description'])));

    final radio = at(header, ['startRadioButton', 'buttonRenderer', 'navigationEndpoint', 'watchEndpoint']);
    final radioVideoId = at(radio, ['videoId']) as String?;
    final radioPlaylistId = at(radio, ['playlistId']) as String?;
    final radioParams = at(radio, ['params']) as String?;

    final sections = at(data, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);

    final topSongs = <Track>[];
    final carousels = <HomeSection>[];
    var about = '';
    if (sections is List) {
      for (final s in sections) {
        final shelf = at(s, ['musicShelfRenderer']);
        if (shelf is Map && topSongs.isEmpty) {
          final contents = shelf['contents'];
          if (contents is List) {
            topSongs.addAll(_parseTracksFromContents(contents));
          }
          continue;
        }
        final car = at(s, ['musicCarouselShelfRenderer']);
        if (car is Map) {
          final parsed = _parseCarousel(Map<String, dynamic>.from(car));
          if (parsed != null) carousels.add(parsed);
          continue;
        }
        final desc = at(s, ['musicDescriptionShelfRenderer']);
        if (desc is Map) {
          final text = cleanText(runsText(at(desc, ['description'])));
          if (text.isNotEmpty) about = text;
        }
      }
    }
    if (about.isEmpty) about = description;
    if (description.isEmpty) description = about;
    return ArtistResult(
      name: name.isEmpty ? 'Sanatçı' : name,
      thumbnail: thumb,
      description: description,
      monthlyListeners: monthly,
      radioVideoId: radioVideoId,
      radioPlaylistId: radioPlaylistId,
      radioParams: radioParams,
      topSongs: topSongs,
      sections: carousels,
      about: about,
    );
  }

  // ---------------------------------------------------------------------------
  // Radio / "up next"
  // ---------------------------------------------------------------------------

  Future<RadioResult> getNext({String? videoId, String? playlistId, String? params}) async {
    final data = await _webPost('next', {
      if (videoId != null && videoId.isNotEmpty) 'videoId': videoId,
      if (playlistId != null && playlistId.isNotEmpty) 'playlistId': playlistId,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    final panel = findMap(data, 'playlistPanelRenderer');
    final tracks = <Track>[];
    final contents = panel?['contents'];
    if (contents is List) {
      for (final c in contents) {
        final p = at(c, ['playlistPanelVideoRenderer']);
        if (p is! Map) continue;
        final t = _parsePanelTrack(Map<String, dynamic>.from(p));
        if (t != null) tracks.add(t);
      }
    }
    String? lyricsId;
    final tabs = at(data, [
      'contents',
      'singleColumnMusicWatchNextResultsRenderer',
      'tabbedRenderer',
      'watchNextTabbedResultsRenderer',
      'tabs',
    ]);
    if (tabs is List) {
      for (final t in tabs) {
        final bid = at(t, ['tabRenderer', 'endpoint', 'browseEndpoint', 'browseId']);
        if (bid is String && bid.startsWith('MPLYt')) {
          lyricsId = bid;
          break;
        }
      }
    }
    return RadioResult(tracks: tracks, lyricsBrowseId: lyricsId);
  }

  Future<String?> getLyricsText(String lyricsBrowseId) async {
    final data = await _webPost('browse', {'browseId': lyricsBrowseId});
    final shelf = findMap(data, 'musicDescriptionShelfRenderer');
    final text = cleanText(runsText(at(shelf, ['description'])));
    return text.isEmpty ? null : text;
  }

  // ---------------------------------------------------------------------------
  // Stream resolution (visionOS client + IOS fallback)
  // ---------------------------------------------------------------------------

  Future<StreamInfo> getStreamInfo(
    String videoId, {
    AudioQuality quality = AudioQuality.high,
    bool preferM4a = false,
  }) async {
    Future<StreamInfo> vision() => _requestStreamInfo(
          videoId,
          clientName: 'VISIONOS',
          clientId: '101',
          clientVersion: _visionClientVersion,
          userAgent: kVisionUserAgent,
          extraClient: const {
            'deviceMake': 'Apple',
            'deviceModel': 'RealityDevice17,1',
            'userAgent': kVisionUserAgent,
            'osName': 'visionOS',
            'osVersion': '26.5.23O471',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
          },
          quality: quality,
          preferM4a: preferM4a,
        );

    await _ensureSession();
    try {
      return await vision();
    } on MusicApiException catch (visionError) {
      // A stale visitor session gets flagged as a bot; refresh it once.
      if (visionError.message.contains('Bot') || visionError.message.contains('oturum')) {
        _sessionFuture = null;
        await _ensureSession();
        try {
          return await vision();
        } on MusicApiException catch (_) {
          // Fall through to the legacy client below.
        }
      }
      // Legacy fallback client; googlevideo may reject its media ranges.
      try {
        return await _requestStreamInfo(
          videoId,
          clientName: 'IOS',
          clientId: '5',
          clientVersion: _iosClientVersion,
          userAgent: kIosUserAgent,
          extraClient: const {
            'osName': 'iPhone',
            'osVersion': '18.1.0.22B83',
            'deviceMake': 'Apple',
            'deviceModel': 'iPhone16,2',
          },
          quality: quality,
          preferM4a: preferM4a,
        );
      } on MusicApiException catch (_) {
        throw visionError;
      }
    }
  }

  Future<StreamInfo> _requestStreamInfo(
    String videoId, {
    required String clientName,
    required String clientId,
    required String clientVersion,
    required String userAgent,
    required Map<String, dynamic> extraClient,
    required AudioQuality quality,
    required bool preferM4a,
  }) async {
    final payload = <String, dynamic>{
      'context': {
        'client': {
          'clientName': clientName,
          'clientVersion': clientVersion,
          'hl': hl,
          'gl': gl,
          'visitorData': _visitorData,
          ...extraClient,
        },
      },
      'videoId': videoId,
      'playbackContext': {
        'contentPlaybackContext': {'html5Preference': 'HTML5_PREF_WANTS'},
      },
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': userAgent,
              'Origin': 'https://www.youtube.com',
              'Referer': 'https://www.youtube.com/',
              'X-Youtube-Client-Name': clientId,
              'X-Youtube-Client-Version': clientVersion,
              if (_visitorData != null) 'X-Goog-Visitor-Id': _visitorData!,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw MusicApiException('Akış adresi alınamadı (zaman aşımı).', isNetwork: true);
    } catch (_) {
      throw MusicApiException('Akış adresi alınamadı (bağlantı hatası).', isNetwork: true);
    }
    if (res.statusCode != 200) {
      throw MusicApiException('Akış servisi hata döndü (${res.statusCode}).', isNetwork: true);
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw MusicApiException('Akış yanıtı okunamadı.', isNetwork: true);
    }
    final status = at(data, ['playabilityStatus', 'status']);
    if (status != 'OK') {
      final reason = at(data, ['playabilityStatus', 'reason'])?.toString() ?? status?.toString() ?? 'bilinmeyen hata';
      throw MusicApiException('Bu parça oynatılamıyor: $reason');
    }
    final formatsRaw = at(data, ['streamingData', 'adaptiveFormats']) ?? at(data, ['streamingData', 'formats']);
    final audio = <Map<String, dynamic>>[];
    if (formatsRaw is List) {
      for (final f in formatsRaw) {
        if (f is! Map) continue;
        final map = Map<String, dynamic>.from(f);
        final mime = map['mimeType'] as String? ?? '';
        if (mime.startsWith('audio/') && map['url'] is String) audio.add(map);
      }
    }
    if (audio.isEmpty) {
      throw MusicApiException('Bu parça için ses akışı bulunamadı.');
    }
    List<int> preference;
    if (preferM4a) {
      preference = [140, 139];
    } else if (quality == AudioQuality.high) {
      preference = [251, 140, 250, 139, 249];
    } else if (quality == AudioQuality.medium) {
      preference = [140, 251, 139, 250, 249];
    } else {
      preference = [139, 249, 140, 251, 250];
    }
    Map<String, dynamic>? chosen;
    for (final itag in preference) {
      for (final f in audio) {
        if (f['itag'] == itag) {
          chosen = f;
          break;
        }
      }
      if (chosen != null) break;
    }
    if (chosen == null) {
      // Highest bitrate available.
      audio.sort((a, b) => ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));
      chosen = audio.first;
    }
    final url = chosen['url'] as String;
    var expiresAt = DateTime.now().add(const Duration(hours: 6));
    var contentLength = int.tryParse((chosen['contentLength'] ?? '').toString()) ?? 0;
    try {
      final params = Uri.parse(url).queryParameters;
      final exp = params['expire'];
      if (exp != null) {
        expiresAt = DateTime.fromMillisecondsSinceEpoch(int.parse(exp) * 1000);
      }
      if (contentLength <= 0) contentLength = int.tryParse(params['clen'] ?? '') ?? 0;
    } catch (_) {}
    return StreamInfo(
      url: url,
      itag: (chosen['itag'] as num?)?.toInt() ?? 0,
      mimeType: chosen['mimeType'] as String? ?? 'audio/mp4',
      bitrate: (chosen['bitrate'] as num?)?.toInt() ?? 0,
      expiresAt: expiresAt,
      contentLength: contentLength,
    );
  }

  // ---------------------------------------------------------------------------
  // Parsers
  // ---------------------------------------------------------------------------

  MediaEntry? _parseResponsive(
    Map<String, dynamic> r, {
    MediaKind kindForPlayable = MediaKind.song,
    String? albumHint,
    String? albumBrowseIdHint,
    List<ArtistRef>? artistHint,
  }) {
    final colsRaw = r['flexColumns'];
    final colRuns = <List<dynamic>>[];
    if (colsRaw is List) {
      for (final c in colsRaw) {
        final runs = at(c, ['musicResponsiveListItemFlexColumnRenderer', 'text', 'runs']);
        colRuns.add(runs is List ? runs : const []);
      }
    }
    if (colRuns.isEmpty) return null;
    final title = cleanText(runsText(colRuns[0]));
    if (title.isEmpty) return null;

    // --- playable id
    String? videoId = at(r, ['playlistItemData', 'videoId']) as String?;
    videoId ??= at(r, [
      'overlay',
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
      'watchEndpoint',
      'videoId',
    ]) as String?;
    if (videoId == null) {
      for (final run in colRuns[0]) {
        final v = at(run, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
        if (v is String && v.isNotEmpty) {
          videoId = v;
          break;
        }
      }
    }

    // --- browse endpoint for non-playable items
    Map? be;
    for (final run in colRuns[0]) {
      final b = at(run, ['navigationEndpoint', 'browseEndpoint']);
      if (b is Map) {
        be = b;
        break;
      }
    }
    be ??= at(r, ['navigationEndpoint', 'browseEndpoint']);
    final browseId = be?['browseId'] as String?;
    final browseParams = be?['params'] as String?;
    final pageType = at(be, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);

    // --- metadata column
    final meta = colRuns.length > 1 ? colRuns[1] : const <dynamic>[];
    final artists = <ArtistRef>[];
    String? album;
    String? albumBrowseId;
    String? year;
    for (final run in meta) {
      if (run is! Map) continue;
      final text = cleanText(run['text']?.toString() ?? '');
      if (text.isEmpty || text == '•') continue;
      final pt = pageTypeOf(run);
      final bid = browseIdOf(run);
      if (pt == 'MUSIC_PAGE_TYPE_ARTIST' && bid != null) {
        artists.add(ArtistRef(name: text, browseId: bid));
      } else if (pt == 'MUSIC_PAGE_TYPE_ALBUM' && bid != null) {
        album = text;
        albumBrowseId = bid;
      } else if (RegExp(r'^(19|20)\d{2}$').hasMatch(text)) {
        year = text;
      }
    }
    if (artists.isEmpty) {
      // Some rows (e.g. artist top songs) carry artist names without endpoints.
      for (final run in meta) {
        final text = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
        if (text.isNotEmpty && text != '•') {
          if (text.contains(' • ')) {
            final first = text.split(' • ').first.trim();
            if (first.isNotEmpty) artists.add(ArtistRef(name: first));
          } else {
            artists.add(ArtistRef(name: text));
          }
          break;
        }
      }
    }
    // Artist top songs layout: [title, artist, plays, album]
    if (album == null && colRuns.length >= 4) {
      final t = cleanText(runsText(colRuns[3]));
      if (t.isNotEmpty && !t.contains(' • ')) album = t;
    }
    // Album pages: rows often omit the artist; inherit it from the header.
    if (artists.isEmpty && artistHint != null && artistHint.isNotEmpty) {
      artists.addAll(artistHint);
    }

    final durText = _durationText(r, colRuns);
    final duration = parseClock(durText);
    final thumb = thumbFrom(r);

    MediaKind kind;
    if (videoId != null) {
      kind = kindForPlayable;
    } else {
      kind = switch (pageType) {
        'MUSIC_PAGE_TYPE_ALBUM' => MediaKind.album,
        'MUSIC_PAGE_TYPE_PLAYLIST' => MediaKind.playlist,
        'MUSIC_PAGE_TYPE_ARTIST' => MediaKind.artist,
        _ => browseId == null
            ? MediaKind.playlist
            : browseId.startsWith('MPRE') || browseId.startsWith('OLAK')
                ? MediaKind.album
                : browseId.startsWith('VL')
                    ? MediaKind.playlist
                    : browseId.startsWith('UC')
                        ? MediaKind.artist
                        : MediaKind.playlist,
      };
    }

    final rawSub = cleanSubtitle(runsText(meta));
    String subtitle;
    if (videoId != null) {
      final names = artists.map((a) => a.name).where((n) => n.isNotEmpty).join(', ');
      final parts = <String>[
        if (names.isNotEmpty) names,
        if (album != null && album.isNotEmpty && album != names) album,
      ];
      subtitle = parts.isEmpty ? rawSub : parts.join(' • ');
    } else {
      subtitle = rawSub;
    }

    if (videoId != null) {
      final track = Track(
        videoId: videoId,
        title: title,
        artists: artists,
        album: album ?? albumHint,
        albumBrowseId: albumBrowseId ?? albumBrowseIdHint,
        duration: duration,
        thumbnail: thumb,
        isVideo: kind == MediaKind.video,
      );
      return MediaEntry(
        kind: kind,
        id: videoId,
        title: title,
        subtitle: subtitle,
        thumbnail: thumb,
        videoId: videoId,
        duration: duration,
        track: track,
        year: year,
      );
    }
    return MediaEntry(
      kind: kind,
      id: browseId ?? '',
      title: title,
      subtitle: subtitle,
      thumbnail: thumb,
      browseId: browseId,
      browseParams: browseParams,
      year: year,
    );
  }

  MediaEntry? _parseTwoRow(Map<String, dynamic> tr) {
    final title = cleanText(runsText(at(tr, ['title'])));
    if (title.isEmpty) return null;
    final subRuns = at(tr, ['subtitle', 'runs']);
    final subtitle = cleanSubtitle(runsText(subRuns));
    final thumb = thumbFrom(tr);
    final nav = tr['navigationEndpoint'];
    final be = at(nav, ['browseEndpoint']);
    final we = at(nav, ['watchEndpoint']);
    final wpe = at(nav, ['watchPlaylistEndpoint']);

    if (we is Map && we['videoId'] is String) {
      final vid = we['videoId'] as String;
      final artists = <ArtistRef>[];
      for (final src in [subRuns, at(tr, ['title', 'runs'])]) {
        if (src is! List) continue;
        for (final run in src) {
          final pt = pageTypeOf(run);
          final bid = browseIdOf(run);
          final txt = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
          if (pt == 'MUSIC_PAGE_TYPE_ARTIST' && bid != null && txt.isNotEmpty) {
            artists.add(ArtistRef(name: txt, browseId: bid));
          }
        }
      }
      if (artists.isEmpty && subRuns is List) {
        for (final run in subRuns) {
          final txt = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
          if (txt.isNotEmpty && txt != '•') {
            artists.add(ArtistRef(name: txt));
            break;
          }
        }
      }
      final track = Track(videoId: vid, title: title, artists: artists, thumbnail: thumb);
      return MediaEntry(
        kind: MediaKind.song,
        id: vid,
        title: title,
        subtitle: subtitle,
        thumbnail: thumb,
        videoId: vid,
        track: track,
      );
    }
    if (be is Map && be['browseId'] is String) {
      final bid = be['browseId'] as String;
      final pt = at(be, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);
      final kind = switch (pt) {
        'MUSIC_PAGE_TYPE_ALBUM' => MediaKind.album,
        'MUSIC_PAGE_TYPE_ARTIST' => MediaKind.artist,
        'MUSIC_PAGE_TYPE_PLAYLIST' => MediaKind.playlist,
        _ => bid.startsWith('MPRE') || bid.startsWith('OLAK')
            ? MediaKind.album
            : bid.startsWith('UC')
                ? MediaKind.artist
                : MediaKind.playlist,
      };
      String? year;
      final ym = RegExp(r'\b(19|20)\d{2}\b').firstMatch(subtitle);
      if (ym != null) year = ym.group(0);
      return MediaEntry(
        kind: kind,
        id: bid,
        title: title,
        subtitle: subtitle,
        thumbnail: thumb,
        browseId: bid,
        browseParams: be['params'] as String?,
        year: year,
      );
    }
    if (wpe is Map && wpe['playlistId'] is String) {
      final pid = wpe['playlistId'] as String;
      return MediaEntry(
        kind: MediaKind.playlist,
        id: 'VL$pid',
        title: title,
        subtitle: subtitle,
        thumbnail: thumb,
        browseId: 'VL$pid',
        browseParams: wpe['params'] as String?,
      );
    }
    return null;
  }

  HomeSection? _parseCarousel(Map<String, dynamic> car) {
    final header = at(car, ['header', 'musicCarouselShelfBasicHeaderRenderer']);
    final title = cleanText(runsText(at(header, ['title'])));
    final subtitle = cleanText(runsText(at(header, ['strapline'])));
    final contents = car['contents'];
    if (contents is! List) return null;
    final items = <MediaEntry>[];
    for (final c in contents) {
      final two = at(c, ['musicTwoRowItemRenderer']);
      if (two is Map) {
        final item = _parseTwoRow(Map<String, dynamic>.from(two));
        if (item != null) items.add(item);
        continue;
      }
      final resp = at(c, ['musicResponsiveListItemRenderer']);
      if (resp is Map) {
        final item = _parseResponsive(Map<String, dynamic>.from(resp));
        if (item != null) items.add(item);
      }
    }
    if (items.isEmpty) return null;
    return HomeSection(title: title.isEmpty ? 'Senin için' : title, subtitle: subtitle, items: items);
  }

  Track? _parsePanelTrack(Map<String, dynamic> p) {
    final videoId = p['videoId'] as String?;
    if (videoId == null || videoId.isEmpty) return null;
    final title = cleanText(runsText(at(p, ['title'])));
    if (title.isEmpty) return null;
    final artists = <ArtistRef>[];
    final bylineRuns = at(p, ['longBylineText', 'runs']);
    if (bylineRuns is List) {
      for (final run in bylineRuns) {
        final pt = pageTypeOf(run);
        final bid = browseIdOf(run);
        final txt = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
        if (pt == 'MUSIC_PAGE_TYPE_ARTIST' && bid != null && txt.isNotEmpty) {
          artists.add(ArtistRef(name: txt, browseId: bid));
        }
      }
      if (artists.isEmpty) {
        for (final run in bylineRuns) {
          final txt = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
          if (txt.isNotEmpty && txt != '•') {
            artists.add(ArtistRef(name: txt));
            break;
          }
        }
      }
    }
    final durText = cleanText(runsText(at(p, ['lengthText'])));
    return Track(
      videoId: videoId,
      title: title,
      artists: artists,
      duration: parseClock(durText),
      thumbnail: thumbFrom(p),
    );
  }

  static String? _durationText(Map<String, dynamic> r, List<List<dynamic>> colRuns) {
    final fixed = at(r, ['fixedColumns', 0, 'musicResponsiveListItemFixedColumnRenderer', 'text']);
    final fixedText = cleanText(runsText(fixed));
    if (parseClock(fixedText) != null) return fixedText;
    for (final runs in colRuns.skip(1)) {
      for (final run in runs) {
        final t = cleanText((run is Map ? run['text']?.toString() : null) ?? '');
        if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(t)) return t;
      }
    }
    return null;
  }

  static String? _continuationOf(Map<String, dynamic>? shelf) {
    if (shelf == null) return null;
    final conts = shelf['continuations'];
    if (conts is List) {
      for (final c in conts) {
        final token = at(c, ['nextContinuationData', 'continuation']) ??
            at(c, ['reloadContinuationData', 'continuation']) ??
            at(c, ['nextRadioContinuationData', 'continuation']);
        if (token is String && token.isNotEmpty) return token;
      }
    }
    return null;
  }
}

// -----------------------------------------------------------------------------
// Dynamic JSON helpers
// -----------------------------------------------------------------------------

/// Walks nested maps/lists. Returns null when any step is missing.
dynamic at(dynamic node, List<Object> path) {
  dynamic cur = node;
  for (final key in path) {
    if (cur == null) return null;
    if (key is int) {
      if (cur is List && key >= 0 && key < cur.length) {
        cur = cur[key];
      } else {
        return null;
      }
    } else {
      if (cur is Map && cur.containsKey(key)) {
        cur = cur[key];
      } else {
        return null;
      }
    }
  }
  return cur;
}

/// Concatenates `runs[].text` (or a text object) into a plain string.
String runsText(dynamic node) {
  if (node == null) return '';
  if (node is String) return node;
  if (node is Map) {
    final runs = node['runs'];
    if (runs is List) {
      return runs.map((r) => (r is Map ? (r['text']?.toString() ?? '') : '')).join();
    }
    if (node['simpleText'] != null) return node['simpleText'].toString();
    if (node['content'] != null) return node['content'].toString();
    return '';
  }
  if (node is List) {
    return node.map((r) => (r is Map ? (r['text']?.toString() ?? '') : '')).join();
  }
  return node.toString();
}

/// Collapses "A • B • C" separators and whitespace.
String cleanSubtitle(String input) {
  var s = cleanText(input);
  s = s.replaceAll(RegExp(r'\s*[•·]\s*'), ' • ');
  s = s.replaceAll(RegExp(r'^(\s*•\s*)+'), '');
  s = s.replaceAll(RegExp(r'(\s*•\s*)+$'), '');
  s = s.replaceAll(RegExp(r'(\s*•\s*){2,}'), ' • ');
  return s.trim();
}

String? pageTypeOf(dynamic run) => at(run, [
      'navigationEndpoint',
      'browseEndpoint',
      'browseEndpointContextSupportedConfigs',
      'browseEndpointContextMusicConfig',
      'pageType',
    ]) as String?;

String? browseIdOf(dynamic run) => at(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']) as String?;

/// Best (largest) thumbnail URL from any renderer that holds thumbnails.
String thumbFrom(dynamic node) {
  if (node == null) return '';
  final candidates = [
    at(node, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']),
    at(node, ['thumbnailRenderer', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']),
    at(node, ['thumbnail', 'thumbnails']),
    node is Map ? node['thumbnails'] : null,
  ];
  for (final t in candidates) {
    if (t is List && t.isNotEmpty) {
      final last = t.last;
      if (last is Map && last['url'] is String) return last['url'] as String;
    }
  }
  return '';
}

/// Depth-first search for the first map stored under [key].
Map<String, dynamic>? findMap(dynamic node, String key, [int depth = 0]) {
  if (node == null || depth > 22) return null;
  if (node is Map) {
    final v = node[key];
    if (v is Map) return Map<String, dynamic>.from(v);
    for (final e in node.values) {
      final r = findMap(e, key, depth + 1);
      if (r != null) return r;
    }
  } else if (node is List) {
    for (final e in node) {
      final r = findMap(e, key, depth + 1);
      if (r != null) return r;
    }
  }
  return null;
}
