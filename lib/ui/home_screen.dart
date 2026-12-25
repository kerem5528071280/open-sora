import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/music_api.dart';
import '../data/settings_controller.dart';
import 'widgets/cover_art.dart';
import 'widgets/media_carousel.dart';
import 'widgets/states.dart';

/// Personalized YouTube Music home feed with carousels.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<HomeSection>? _sections;
  bool _loading = true;
  String? _error;
  String? _localeKey;
  int _requestSeq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.watch<SettingsController>();
    final key = '${settings.hl}-${settings.gl}';
    if (key != _localeKey) {
      _localeKey = key;
      _load();
    }
  }

  Future<void> _load() async {
    final seq = ++_requestSeq;
    final api = context.read<MusicApi>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await api.getHome();
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _sections = data;
        _loading = false;
      });
    } on MusicApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _error = 'Ana sayfa yüklenemedi.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandWordmark(fontSize: 23),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'reklamsız',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: scheme.primary, letterSpacing: 0.2),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final sections = _sections;
    if (sections == null) {
      if (_error != null) {
        return MessageView(
          icon: Icons.cloud_off_rounded,
          title: 'Ana sayfa yüklenemedi',
          message: _error,
          actionLabel: 'Tekrar dene',
          onAction: _load,
        );
      }
      return const LoadingView(label: 'Senin için seçiliyor…');
    }
    if (sections.isEmpty) {
      return MessageView(
        icon: Icons.explore_off_rounded,
        title: 'Şimdilik içerik yok',
        message: 'Ana sayfa boş döndü. Biraz sonra tekrar dene veya arama yaparak keşfet.',
        actionLabel: 'Yenile',
        onAction: _load,
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 4, bottom: 28),
            itemCount: sections.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _HomeGreeting(loading: _loading, error: _error);
              }
              final section = sections[index - 1];
              return MediaCarousel(section: section, cardWidth: 154);
            },
          ),
        ),
      ),
    );
  }
}

class _HomeGreeting extends StatelessWidget {
  const _HomeGreeting({required this.loading, this.error});

  final bool loading;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hour = DateTime.now().hour;
    final greeting = hour < 6
        ? 'İyi geceler'
        : hour < 12
            ? 'Günaydın'
            : hour < 18
                ? 'İyi günler'
                : 'İyi akşamlar';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$greeting 👋',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: scheme.onSurface),
                ),
              ),
              if (loading)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 4),
          if (error != null && !loading)
            Text('Yeniler yüklenemedi: $error', style: TextStyle(fontSize: 12.5, color: scheme.error))
          else
            Text(
              'Bugün ne dinlemek istersin?',
              style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
