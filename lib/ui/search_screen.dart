import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/music_api.dart';
import '../data/library_controller.dart';
import '../player/audio_handler.dart';
import 'track_actions.dart';
import 'widgets/media_carousel.dart';
import 'widgets/states.dart';
import 'widgets/track_tile.dart';

/// Search across songs, albums, artists, playlists and videos with filters,
/// debounced live search and local search history.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;

  String _text = '';
  SearchFilter _filter = SearchFilter.songs;
  List<MediaEntry>? _items;
  bool _loading = false;
  String? _error;
  String _searchedQuery = '';
  SearchFilter _searchedFilter = SearchFilter.songs;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _text = value);
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      _seq++;
      setState(() {
        _items = null;
        _loading = false;
        _error = null;
        _searchedQuery = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 420), () => _run(value));
  }

  void _submit(String value) {
    final q = value.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    context.read<LibraryController>().addSearch(q);
    _focusNode.unfocus();
    _run(q, recordHistory: false);
  }

  void _selectFilter(SearchFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    if (_text.trim().isNotEmpty) {
      _debounce?.cancel();
      _run(_text);
    }
  }

  Future<void> _run(String raw, {bool recordHistory = false}) async {
    final query = raw.trim();
    if (query.isEmpty) return;
    if (recordHistory) context.read<LibraryController>().addSearch(query);
    final filter = _filter;
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await context.read<MusicApi>().search(query, filter: filter);
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = results;
        _searchedQuery = query;
        _searchedFilter = filter;
        _loading = false;
      });
    } on MusicApiException catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = 'Arama sırasında bir hata oluştu.';
        _loading = false;
      });
    }
  }

  void _useHistory(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    setState(() => _text = query);
    _debounce?.cancel();
    context.read<LibraryController>().addSearch(query);
    _focusNode.unfocus();
    _run(query, recordHistory: false);
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    _seq++;
    setState(() {
      _text = '';
      _items = null;
      _error = null;
      _loading = false;
      _searchedQuery = '';
    });
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: TextField(
          controller: _controller,
          focusNode: _focusNode,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _submit,
          style: TextStyle(fontSize: 15, color: scheme.onSurface),
          decoration: InputDecoration(
            hintText: 'Şarkı, sanatçı, albüm ara',
            prefixIcon: Icon(Icons.search_rounded, color: scheme.onSurfaceVariant, size: 22),
            suffixIcon: _text.isNotEmpty
                ? IconButton(
                    tooltip: 'Temizle',
                    onPressed: _clear,
                    icon: Icon(Icons.close_rounded, size: 20, color: scheme.onSurfaceVariant),
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            isDense: true,
          ),
        ),
        actions: const [SizedBox(width: 12)],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              itemCount: SearchFilter.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final f = SearchFilter.values[i];
                return ChoiceChip(
                  label: Text(f.label),
                  selected: _filter == f,
                  onSelected: (_) => _selectFilter(f),
                  visualDensity: VisualDensity.compact,
                );
              },
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final scheme = Theme.of(context).colorScheme;
    if (_error != null && !_loading) {
      return MessageView(
        icon: Icons.cloud_off_rounded,
        title: 'Arama yapılamadı',
        message: _error,
        actionLabel: 'Tekrar dene',
        onAction: () => _run(_text.trim()),
      );
    }

    final items = _items;
    if (items == null) {
      if (_loading) return const LoadingView(label: 'Aranıyor…');
      return _SearchHistory(onPick: _useHistory);
    }

    final playable = items.where((i) => i.track != null).map((i) => i.track!).toList();
    final handler = context.watch<AuraAudioHandler>();

    Widget rowFor(int i) {
      final item = items[i];
      if (item.track != null) {
        final track = item.track!;
        final playIndex = playable.indexWhere((t) => t.videoId == track.videoId);
        final current = handler.current?.videoId == track.videoId;
        return TrackRow(
          track: track,
          showAlbum: true,
          isCurrent: current,
          isPlaying: current && handler.isPlaying,
          subtitleOverride: item.kind == MediaKind.video
              ? 'Video • ${item.subtitle.isNotEmpty ? item.subtitle : track.artistLine}'
              : null,
          onTap: () => playTrackList(context, playable.length > 1 ? playable : [track], startIndex: playIndex < 0 ? 0 : playIndex),
          onMore: () => showTrackMenu(context, track),
        );
      }
      return MediaListTile(item: item);
    }

    if (items.isEmpty && !_loading) {
      return MessageView(
        icon: Icons.search_off_rounded,
        title: 'Sonuç bulunamadı',
        message: '"$_searchedQuery" için ${_searchedFilter.label.toLowerCase()} kategorisinde bir şey yok. Başka bir filtre veya yazım dene.',
      );
    }

    return Stack(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 28),
              itemCount: items.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '"$_searchedQuery" için ${items.length} sonuç',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final i = index - 1;
                return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: rowFor(i));
              },
            ),
          ),
        ),
        if (_loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2, color: scheme.primary),
          ),
      ],
    );
  }
}

class _SearchHistory extends StatelessWidget {
  const _SearchHistory({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryController>();
    final scheme = Theme.of(context).colorScheme;
    final history = library.searchHistory;
    if (history.isEmpty) {
      return const MessageView(
        icon: Icons.travel_explore_rounded,
        title: 'Ne dinlemek istersin?',
        message: 'Şarkı, sanatçı, albüm veya çalma listesi ara.\nSon aramaların burada saklanır.',
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Son aramalar',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: scheme.onSurface),
                    ),
                  ),
                  TextButton(
                    onPressed: library.clearSearchHistory,
                    child: Text('Temizle', style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
            for (final q in history)
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Icon(Icons.history_rounded, color: scheme.onSurfaceVariant),
                title: Text(q, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14.5)),
                trailing: IconButton(
                  tooltip: 'Geçmişten kaldır',
                  onPressed: () => library.removeSearch(q),
                  icon: Icon(Icons.close_rounded, size: 20, color: scheme.onSurfaceVariant),
                ),
                onTap: () => onPick(q),
              ),
          ],
        ),
      ),
    );
  }
}
