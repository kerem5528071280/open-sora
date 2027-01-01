import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/music_api.dart';
import '../data/library_controller.dart';
import '../data/playlist_importer.dart';
import 'theme.dart';

/// Opens the playlist import dialog and resolves to the created local playlist
/// outcome, or null if the user dismissed it.
Future<PlaylistImportOutcome?> showPlaylistImportDialog(BuildContext context) {
  return showDialog<PlaylistImportOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _PlaylistImportDialog(),
  );
}

class _PlaylistImportDialog extends StatefulWidget {
  const _PlaylistImportDialog();

  @override
  State<_PlaylistImportDialog> createState() => _PlaylistImportDialogState();
}

class _PlaylistImportDialogState extends State<_PlaylistImportDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  bool _busy = false;
  bool _cancelled = false;
  String? _error;
  PlaylistImportProgress _progress = const PlaylistImportProgress(message: 'Bağlantı inceleniyor…');

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty || !mounted) return;
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
      setState(() => _error = null);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Pano okunamadı. Bağlantıyı elle yapıştırabilirsin.');
    }
  }

  Future<void> _startImport() async {
    if (_busy) return;
    final input = _controller.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Bir Spotify, YouTube Music veya Liner çalma listesi bağlantısı yapıştır.');
      _focusNode.requestFocus();
      return;
    }
    _focusNode.unfocus();
    setState(() {
      _busy = true;
      _cancelled = false;
      _error = null;
      _progress = const PlaylistImportProgress(message: 'Bağlantı inceleniyor…');
    });
    final importer = PlaylistImporter(api: context.read<MusicApi>());
    final library = context.read<LibraryController>();
    try {
      final outcome = await importer.importLink(
        input,
        library,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
        isCancelled: () => _cancelled,
      );
      if (!mounted) return;
      Navigator.of(context).pop(outcome);
    } on PlaylistImportCancelled {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _cancelled = false;
        _progress = const PlaylistImportProgress(message: 'Bağlantı inceleniyor…');
      });
    } on PlaylistImportException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _cancelled = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _cancelled = false;
        _error = 'Çalma listesi içe aktarılamadı. Bağlantıyı ve internet bağlantını kontrol et.';
      });
    } finally {
      importer.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = _progress.fraction;
    final countLabel = _progress.current == null
        ? ''
        : _progress.total == null
            ? ' • ${_progress.current}'
            : ' • ${_progress.current}/${_progress.total}';

    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
        actionsPadding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: brandGradientFor(context),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: brandAccentFor(context).withValues(alpha: isAdwaitaDesktop ? 0.22 : 0.35),
                    blurRadius: isAdwaitaDesktop ? 8 : 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(Icons.playlist_add_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Çalma listesi içe aktar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            ),
          ],
        ),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Spotify, YouTube Music veya Liner çalma listesi bağlantısını yapıştır; OpenSora şarkıları bulup Kitaplığına yerel bir liste olarak ekler.',
                  style: TextStyle(fontSize: 13, height: 1.4, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  enabled: !_busy,
                  minLines: 1,
                  maxLines: 3,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) {
                    if (!_busy) _startImport();
                  },
                  decoration: InputDecoration(
                    hintText: 'https://open.spotify.com/playlist/...\nhttps://music.youtube.com/playlist?list=...\nhttps://liner.wtf/p/...',
                    hintMaxLines: 2,
                    prefixIcon: const Icon(Icons.link_rounded),
                    suffixIcon: IconButton(
                      tooltip: 'Panodan yapıştır',
                      onPressed: _busy ? null : _paste,
                      icon: const Icon(Icons.content_paste_rounded),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.error_outline_rounded, size: 19, color: scheme.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurface, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 6,
                      backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_progress.message}$countLabel',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
                        ),
                      ),
                      if (fraction != null)
                        Text(
                          '%${(fraction * 100).round()}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.045),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nasıl çalışır?',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurface),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '• Spotify: herkese açık çalma listesi; ilk 100 şarkı başlık, sanatçı ve süreye göre YouTube Music ile eşleştirilir, bulunamayanlar atlanır.\n'
                        '• YouTube Music: herkese açık veya bağlantıya sahip liste; tüm sayfalar alınır. Özel listeler için Google girişi gerekir.\n'
                        '• Liner: herkese açık paylaşım bağlantısı (liner.wtf/p/...); şarkılar YouTube kimlikleriyle doğrudan alınır, YouTube dışı kaynaklar eşleştirilir.',
                        style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (_busy) ...[
            TextButton(
              onPressed: _cancelled
                  ? null
                  : () {
                      setState(() => _cancelled = true);
                    },
              child: Text(_cancelled ? 'İptal ediliyor…' : 'Vazgeç'),
            ),
            FilledButton.icon(
              onPressed: null,
              icon: const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)),
              label: const Text('İçe aktarılıyor…'),
            ),
          ] else ...[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Kapat'),
            ),
            FilledButton.icon(
              onPressed: _startImport,
              icon: const Icon(Icons.playlist_add_rounded, size: 19),
              label: const Text('İçe aktar'),
            ),
          ],
        ],
      ),
    );
  }
}
