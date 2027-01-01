import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/oauth_loopback.dart';
import '../data/playlist_exporter.dart';
import 'theme.dart';

enum _ExportPlatform { spotify, youtubeMusic }

Future<void> showPlaylistExportDialog(BuildContext context, LocalPlaylist playlist) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PlaylistExportDialog(playlist: playlist),
  );
}

class _PlaylistExportDialog extends StatefulWidget {
  const _PlaylistExportDialog({required this.playlist});

  final LocalPlaylist playlist;

  @override
  State<_PlaylistExportDialog> createState() => _PlaylistExportDialogState();
}

class _PlaylistExportDialogState extends State<_PlaylistExportDialog> {
  bool _busy = false;
  PlaylistExportProgress _progress = const PlaylistExportProgress(message: 'Hazırlanıyor…');
  String? _error;
  PlaylistExportOutcome? _outcome;

  Future<void> _export(_ExportPlatform platform) async {
    if (_busy) return;
    final exporter = context.read<PlaylistExporter>();
    setState(() {
      _busy = true;
      _error = null;
      _outcome = null;
      _progress = PlaylistExportProgress(
        message: platform == _ExportPlatform.spotify ? 'Spotify\'a bağlanılıyor…' : 'YouTube Music\'e bağlanılıyor…',
        current: 0,
        total: widget.playlist.tracks.length,
      );
    });
    try {
      final outcome = platform == _ExportPlatform.spotify
          ? await exporter.exportToSpotify(
              widget.playlist,
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
            )
          : await exporter.exportToYouTubeMusic(
              widget.playlist,
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
            );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _outcome = outcome;
      });
    } on PlaylistExportException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on OAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Dışa aktarma tamamlanamadı. Bağlantını ve hesabını kontrol et.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final exporter = context.read<PlaylistExporter>();
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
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
              child: const Icon(Icons.ios_share_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Çalma listesini dışa aktar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            ),
          ],
        ),
        content: SizedBox(
          width: 470,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '“${widget.playlist.name}” • ${widget.playlist.tracks.length} şarkı',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  'OpenSora listeyi resmi hesabına yeni ve özel bir çalma listesi olarak aktarır. Şarkılar platformda aranır; eşleşmeyenler raporda gösterilir.',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                if (_outcome != null)
                  _OutcomeView(outcome: _outcome!)
                else if (_busy)
                  _ProgressView(progress: _progress)
                else ...[
                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: scheme.error.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline_rounded, size: 19, color: scheme.error),
                          const SizedBox(width: 9),
                          Expanded(child: Text(_error!, style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurface))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _ExportOption(
                    icon: Icons.graphic_eq_rounded,
                    color: const Color(0xFF1DB954),
                    title: 'Spotify',
                    subtitle: exporter.spotifyConfigured
                        ? 'Spotify hesabınla bağlan, listeyi özel bir Spotify listesi olarak oluştur.'
                        : 'SPOTIFY_CLIENT_ID tanımlı değil; bu derlemede Spotify bağlantısı kapalı.',
                    configured: exporter.spotifyConfigured,
                    onTap: () => _export(_ExportPlatform.spotify),
                  ),
                  const SizedBox(height: 10),
                  _ExportOption(
                    icon: Icons.smart_display_rounded,
                    color: const Color(0xFFFF0033),
                    title: 'YouTube Music',
                    subtitle: exporter.youtubeConfigured
                        ? 'Google hesabınla bağlan, listeyi özel bir YouTube Music listesi olarak oluştur. (API kotası geçerlidir.)'
                        : 'GOOGLE_CLIENT_ID tanımlı değil; bu derlemede YouTube Music bağlantısı kapalı.',
                    configured: exporter.youtubeConfigured,
                    onTap: () => _export(_ExportPlatform.youtubeMusic),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Bağlantı sırasında tarayıcı açılır; şifren OpenSora’ya hiçbir zaman girilmez. Yalnızca oluşturduğun listeye erişim izni verilir.',
                    style: TextStyle(fontSize: 11.5, height: 1.35, color: scheme.onSurfaceVariant.withValues(alpha: 0.85)),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!_busy)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(_outcome != null ? 'Kapat' : 'Vazgeç'),
            ),
        ],
      ),
    );
  }
}

class _ExportOption extends StatelessWidget {
  const _ExportOption({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.configured,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool configured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: configured ? 0.18 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: configured ? color : scheme.onSurfaceVariant.withValues(alpha: 0.55), size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: configured ? scheme.onSurface : scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, height: 1.35, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.arrow_forward_rounded, size: 19, color: configured ? scheme.primary : scheme.onSurfaceVariant.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressView extends StatelessWidget {
  const _ProgressView({required this.progress});

  final PlaylistExportProgress progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = progress.fraction;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: fraction, minHeight: 5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  progress.message,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
                ),
              ),
              if (progress.current != null)
                Text(
                  progress.total != null ? '${progress.current}/${progress.total}' : '${progress.current}',
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Tarayıcıda açılan sayfada giriş yapıp izin verdiğinden emin ol. Bu pencere işlem bitene kadar kapanmaz.',
            style: TextStyle(fontSize: 11.5, height: 1.35, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _OutcomeView extends StatelessWidget {
  const _OutcomeView({required this.outcome});

  final PlaylistExportOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final partial = outcome.added < outcome.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(partial ? Icons.check_circle_outline_rounded : Icons.check_circle_rounded, color: partial ? scheme.tertiary : const Color(0xFF36C98F), size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${outcome.platformLabel} listesi oluşturuldu',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: scheme.onSurface),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '“${outcome.playlistName}” • ${outcome.added}/${outcome.total} şarkı eklendi',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
        ),
        const SizedBox(height: 4),
        Text(
          'Liste varsayılan olarak özel oluşturuldu; istersen ${outcome.platformLabel} üzerinden herkese açabilirsin.',
          style: TextStyle(fontSize: 12, height: 1.35, color: scheme.onSurfaceVariant),
        ),
        if (outcome.warning != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.tertiaryContainer.withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(outcome.warning!, style: TextStyle(fontSize: 12, height: 1.35, color: scheme.onSurface)),
          ),
        ],
        if (outcome.unmatched.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            outcome.platformLabel == 'Spotify'
                ? 'Eşleşmeyen ${outcome.unmatched.length} şarkı:'
                : 'Eklenemeyen ${outcome.unmatched.length} şarkı:',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
          ),
          const SizedBox(height: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 130),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in outcome.unmatched.take(40))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Text('• $item', style: TextStyle(fontSize: 12, height: 1.3, color: scheme.onSurfaceVariant)),
                    ),
                  if (outcome.unmatched.length > 40)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('… ve ${outcome.unmatched.length - 40} şarkı daha', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
