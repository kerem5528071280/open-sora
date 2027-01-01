import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_config.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/music_api.dart';
import '../core/stream_resolver.dart';
import '../data/downloads_controller.dart';
import '../data/drive_sync_controller.dart';
import '../data/library_controller.dart';
import '../data/settings_controller.dart';
import 'drive_sync_screen.dart';
import 'theme.dart';
import 'track_actions.dart';
import 'widgets/cover_art.dart';

/// Settings: playback quality, radio, locale, appearance, storage and about.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final library = context.watch<LibraryController>();
    final drive = context.watch<DriveSyncController>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.settings_rounded, size: isAdwaitaDesktop ? 20 : 24),
            const SizedBox(width: 8),
            Text(
              'Ayarlar',
              style: TextStyle(
                fontWeight: isAdwaitaDesktop ? FontWeight.w700 : FontWeight.w800,
                fontSize: isAdwaitaDesktop ? 15.5 : 21,
                letterSpacing: isAdwaitaDesktop ? 0 : -0.3,
              ),
            ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 36),
            children: [
              _Group(
                title: 'Çalma',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ses kalitesi', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: scheme.onSurface)),
                        const SizedBox(height: 2),
                        Text(
                          'Mobil veride daha düşük kalite seçerek veriden tasarruf edebilirsin. Değişiklik bir sonraki şarkıda geçerli olur.',
                          style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<AudioQuality>(
                            showSelectedIcon: false,
                            segments: [
                              for (final q in AudioQuality.values)
                                ButtonSegment<AudioQuality>(value: q, label: Text(q.shortLabel, maxLines: 1)),
                            ],
                            selected: {settings.quality},
                            onSelectionChanged: (selection) {
                              settings.setQuality(selection.first);
                              context.read<StreamResolver>().clearCache();
                            },
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(settings.quality.label, style: TextStyle(fontSize: 12, color: scheme.primary, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  SwitchListTile(
                    title: const Text('Otomatik radyo', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      'Sıradaki şarkılar azalınca benzer parçalarla devam et',
                      style: TextStyle(fontSize: 12.5, height: 1.3, color: scheme.onSurfaceVariant),
                    ),
                    value: settings.autoplayRadio,
                    onChanged: settings.setAutoplayRadio,
                  ),
                  if (settings.isDesktop) ...[
                    const Divider(indent: 16, endIndent: 16),
                    SwitchListTile(
                      title: const Text('yt-dlp yedeği', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        'Doğrudan akış adresi alınamazsa bilgisayarda kurulu yt-dlp ile denenir',
                        style: TextStyle(fontSize: 12.5, height: 1.3, color: scheme.onSurfaceVariant),
                      ),
                      value: settings.useYtDlp,
                      onChanged: settings.setUseYtDlp,
                    ),
                  ],
                ],
              ),
              _Group(
                title: 'Dil ve bölge',
                children: [
                  ListTile(
                    title: const Text('Arayüz / içerik dili', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    trailing: DropdownButton<String>(
                      value: SettingsController.languages.containsKey(settings.hl) ? settings.hl : 'tr',
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(14),
                      items: [
                        for (final e in SettingsController.languages.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 14))),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        context.read<MusicApi>().updateLocale(value, settings.gl);
                        settings.setHl(value);
                      },
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    title: const Text('Bölge', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('Keşfet ve ana sayfa içeriklerini etkiler', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    trailing: DropdownButton<String>(
                      value: SettingsController.regions.containsKey(settings.gl) ? settings.gl : 'TR',
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(14),
                      items: [
                        for (final e in SettingsController.regions.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 14))),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        context.read<MusicApi>().updateLocale(settings.hl, value);
                        settings.setGl(value);
                      },
                    ),
                  ),
                ],
              ),
              _Group(
                title: 'Google Drive senkronu',
                children: [
                  ListTile(
                    leading: Icon(
                      drive.isConnected ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                      color: drive.isConnected ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    title: Text(
                      drive.isConnected ? 'Google Drive bağlı' : 'Google Drive ile bağlan',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      drive.isConnected
                          ? (drive.syncing
                              ? 'Senkronize ediliyor…'
                              : drive.syncError ?? 'Beğeniler, listeler ve geçmiş Drive\'ındaki OpenSora klasöründe eşitleniyor')
                          : 'Telefon ve bilgisayar arasında kitaplığını Drive ile eşitle',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: drive.syncError != null && drive.isConnected ? scheme.error : scheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const DriveSyncScreen()),
                    ),
                  ),
                ],
              ),
              _Group(
                title: 'Görünüm',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tema', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: scheme.onSurface)),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_rounded, size: 18), label: Text('Sistem')),
                              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded, size: 18), label: Text('Koyu')),
                              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded, size: 18), label: Text('Açık')),
                            ],
                            selected: {settings.themeMode},
                            onSelectionChanged: (selection) => settings.setThemeMode(selection.first),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  SwitchListTile(
                    title: const Text('Canlı efektler', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      settings.hasDesktopMotion
                          ? 'İmlece tepki veren arka plan, 3B kart eğimi, parlama, parçacık ve dalga efektleri'
                          : 'Oynatıcıda hareketli arka plan, parlama, parçacık ve dalga efektleri',
                      style: TextStyle(fontSize: 12.5, height: 1.3, color: scheme.onSurfaceVariant),
                    ),
                    value: settings.visualEffects,
                    onChanged: settings.setVisualEffects,
                  ),
                ],
              ),
              _Group(
                title: 'Veriler ve depolama',
                children: [
                  ListTile(
                    leading: Icon(Icons.download_done_rounded, color: scheme.onSurfaceVariant),
                    title: const Text('İndirilenler', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${library.downloads.length} şarkı • ${formatBytes(library.totalDownloadBytes)}',
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                    ),
                    trailing: TextButton(
                      onPressed: library.downloads.isEmpty
                          ? null
                          : () async {
                              final ok = await showConfirmDialog(
                                context,
                                title: 'İndirmeleri sil',
                                message: 'Tüm indirilen şarkılar cihazdan silinecek. Emin misin?',
                                confirmLabel: 'Tümünü sil',
                              );
                              if (ok && context.mounted) {
                                final messenger = ScaffoldMessenger.of(context);
                                await context.read<DownloadsController>().deleteAll();
                                showAppSnack(messenger, 'Tüm indirmeler silindi');
                              }
                            },
                      child: const Text('Temizle'),
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    leading: Icon(Icons.history_rounded, color: scheme.onSurfaceVariant),
                    title: const Text('Arama geçmişi', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('${library.searchHistory.length} kayıt', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    trailing: TextButton(
                      onPressed: library.searchHistory.isEmpty
                          ? null
                          : () {
                              library.clearSearchHistory();
                              showAppSnack(ScaffoldMessenger.of(context), 'Arama geçmişi temizlendi');
                            },
                      child: const Text('Temizle'),
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    leading: Icon(Icons.restore_rounded, color: scheme.onSurfaceVariant),
                    title: const Text('Son çalınanlar', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('${library.recent.length} kayıt', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    trailing: TextButton(
                      onPressed: library.recent.isEmpty
                          ? null
                          : () {
                              library.clearRecent();
                              showAppSnack(ScaffoldMessenger.of(context), 'Geçmiş temizlendi');
                            },
                      child: const Text('Temizle'),
                    ),
                  ),
                ],
              ),
              _Group(
                title: 'Hakkında',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const BrandGlyph(size: 38),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('OpenSora', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                                Text('Sürüm ${AppConfig.appVersion} • GPL-3.0 lisansı', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'OpenSora, reklamsız müzik dinlemek için yapılmış açık kaynaklı, resmi olmayan bir istemcidir. YouTube Music veya Google ile herhangi bir bağlantısı yoktur.',
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Şarkı verileri YouTube Music\'in genel (resmi olmayan) arayüzlerinden alınır, ses akışları doğrudan cihaza çözülür. Kullanım YouTube Hizmet Şartları\'na tabidir; bu uygulama yalnızca kişisel kullanım içindir. Şarkı sözleri için LRCLIB ve YouTube Music kullanılır.',
                          style: TextStyle(fontSize: 12.5, height: 1.45, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  'OpenSora • reklamsız, açık kaynak müzik',
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = isAdwaitaDesktop;
    return Padding(
      padding: EdgeInsets.only(bottom: desktop ? 18 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(desktop ? 6 : 10, desktop ? 10 : 8, 10, desktop ? 6 : 8),
            child: Text(
              desktop ? title : title.toUpperCase(),
              style: desktop
                  ? TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: scheme.onSurface)
                  : TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: scheme.primary),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(desktop ? 12 : 20),
              border: Border.all(
                color: desktop ? scheme.outlineVariant.withValues(alpha: 0.8) : scheme.onSurface.withValues(alpha: 0.05),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: Column(children: children),
            ),
          ),
        ],
      ),
    );
  }
}
