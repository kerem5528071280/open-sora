import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/drive_sync_controller.dart';
import 'theme.dart';
import 'widgets/cover_art.dart';

class DriveSyncScreen extends StatefulWidget {
  const DriveSyncScreen({super.key});

  @override
  State<DriveSyncScreen> createState() => _DriveSyncScreenState();
}

class _DriveSyncScreenState extends State<DriveSyncScreen> {
  String? _connectError;

  Future<void> _connect() async {
    setState(() => _connectError = null);
    final drive = context.read<DriveSyncController>();
    try {
      await drive.connect();
    } on DriveSyncException catch (e) {
      if (mounted) setState(() => _connectError = e.message);
    } catch (_) {
      if (mounted) setState(() => _connectError = 'Google Drive bağlantısı kurulamadı.');
    }
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bağlantıyı kes'),
        content: const Text(
          'Bu cihazda Google Drive bağlantısı kaldırılır. Drive\'ındaki OpenSora klasörü ve Excel dosyası silinmez; tekrar bağlandığında senkron devam eder.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Bağlantıyı kes')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await context.read<DriveSyncController>().disconnect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final drive = context.watch<DriveSyncController>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_sync_rounded, size: isAdwaitaDesktop ? 20 : 23),
            const SizedBox(width: 8),
            Text(
              'Google Drive senkronu',
              style: TextStyle(
                fontWeight: isAdwaitaDesktop ? FontWeight.w700 : FontWeight.w800,
                fontSize: isAdwaitaDesktop ? 15.5 : 19,
                letterSpacing: isAdwaitaDesktop ? 0 : -0.2,
              ),
            ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            children: [
              if (drive.isConnected) _buildConnected(context, drive, scheme) else _buildDisconnected(context, drive, scheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnected(BuildContext context, DriveSyncController drive, ColorScheme scheme) {
    final error = _connectError ?? drive.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [scheme.primary.withValues(alpha: isAdwaitaDesktop ? 0.12 : 0.18), scheme.secondary.withValues(alpha: isAdwaitaDesktop ? 0.05 : 0.10)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(isAdwaitaDesktop ? 12 : 22),
            border: Border.all(
              color: isAdwaitaDesktop ? scheme.outlineVariant.withValues(alpha: 0.8) : scheme.primary.withValues(alpha: 0.18),
            ),
          ),
          child: Row(
            children: [
              const BrandGlyph(size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Google Drive ile senkron', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                    const SizedBox(height: 3),
                    Text(
                      'Beğenilerin, çalma listelerin ve son çalınanlar kendi Google Drive\'ında saklanır. OpenSora sunucusu yoktur; telefon ve bilgisayarda aynı Google hesabına bağlanman yeterli.',
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _InfoCard(
          children: [
            _InfoRow(
              icon: Icons.folder_rounded,
              title: 'Drive\'ında OpenSora klasörü',
              subtitle: 'Uygulama yalnızca kendi oluşturduğu bu klasördeki dosyalara erişir (drive.file).',
              scheme: scheme,
            ),
            const Divider(indent: 16, endIndent: 16),
            _InfoRow(
              icon: Icons.sync_alt_rounded,
              title: 'Gizli senkron dosyası',
              subtitle: '.opensora-sync.json — cihazlar arasında çakışmasız birleştirme için kullanılır.',
              scheme: scheme,
            ),
            const Divider(indent: 16, endIndent: 16),
            _InfoRow(
              icon: Icons.table_chart_rounded,
              title: 'Excel kopyası',
              subtitle: 'OpenSora Çalma Listelerim.xlsx — Beğenilenler, Çalma Listeleri ve Son Çalınanlar sayfaları.',
              scheme: scheme,
            ),
          ],
        ),
        if (!drive.configured) ...[
          const SizedBox(height: 12),
          _ErrorBox(
            message: 'Bu derlemede GOOGLE_CLIENT_ID tanımlı değil. Google Cloud OAuth client id ile derlendiğinde bağlanabilirsin.',
            scheme: scheme,
          ),
        ],
        if (error != null && drive.configured) ...[
          const SizedBox(height: 12),
          _ErrorBox(message: error, scheme: scheme),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: drive.busy ? null : _connect,
          icon: drive.busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.login_rounded, size: 19),
          label: Text(drive.busy ? 'Google hesabı bekleniyor…' : 'Google hesabıyla bağlan'),
        ),
        const SizedBox(height: 10),
        Text(
          'Tarayıcıda Google hesabı seçilir ve yalnızca OpenSora\'nın oluşturduğu Drive dosyaları için izin istenir. Şifren uygulamaya girilmez.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11.5, height: 1.4, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildConnected(BuildContext context, DriveSyncController drive, ColorScheme scheme) {
    final lastSync = drive.lastSync;
    final lastLabel = lastSync == null
        ? 'Henüz senkronlanmadı'
        : 'Son senkron: ${_two(lastSync.day)}.${_two(lastSync.month)}.${lastSync.year} ${_two(lastSync.hour)}:${_two(lastSync.minute)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(isAdwaitaDesktop ? 12 : 22),
            border: Border.all(
              color: isAdwaitaDesktop ? scheme.outlineVariant.withValues(alpha: 0.8) : scheme.onSurface.withValues(alpha: 0.06),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.tertiary.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.cloud_done_rounded, color: scheme.tertiary, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Google Drive bağlı', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                    const SizedBox(height: 3),
                    Text(drive.syncing ? 'Senkronize ediliyor…' : lastLabel, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    if (drive.syncError != null) ...[
                      const SizedBox(height: 5),
                      Text(drive.syncError!, style: TextStyle(fontSize: 12, height: 1.35, color: scheme.error)),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Şimdi senkronize et',
                onPressed: drive.syncing ? null : () => drive.syncNow(),
                icon: drive.syncing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                    : const Icon(Icons.sync_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _InfoCard(
          children: [
            _InfoRow(
              icon: Icons.folder_rounded,
              title: 'Drive → OpenSora',
              subtitle: '.opensora-sync.json ve OpenSora Çalma Listelerim.xlsx bu klasörde tutulur.',
              scheme: scheme,
            ),
            const Divider(indent: 16, endIndent: 16),
            _InfoRow(
              icon: Icons.table_chart_rounded,
              title: DriveSyncController.excelFileName,
              subtitle: 'Her senkronda güncellenir. Drive\'dan indirip Excel veya Google Sheets ile açabilirsin.',
              scheme: scheme,
            ),
            const Divider(indent: 16, endIndent: 16),
            _InfoRow(
              icon: Icons.devices_rounded,
              title: 'Telefon ve bilgisayar',
              subtitle: 'Diğer cihazında da aynı Google hesabıyla bağlan; değişiklikler otomatik eşitlenir.',
              scheme: scheme,
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: drive.syncing ? null : () => drive.syncNow(),
          icon: drive.syncing
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.sync_rounded, size: 19),
          label: Text(drive.syncing ? 'Senkronize ediliyor…' : 'Şimdi senkronize et'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: drive.busy ? null : _disconnect,
          icon: const Icon(Icons.link_off_rounded, size: 18),
          label: const Text('Bağlantıyı kes'),
        ),
        const SizedBox(height: 12),
        Text(
          'Senkron yalnızca beğeniler, çalma listeleri ve son çalınanları kapsar. İndirilen ses dosyaları ve arama geçmişi cihazında kalır. Drive\'daki dosyaları istediğin zaman Google Drive üzerinden silebilirsin.',
          style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(isAdwaitaDesktop ? 12 : 20),
        border: Border.all(
          color: isAdwaitaDesktop ? scheme.outlineVariant.withValues(alpha: 0.8) : scheme.onSurface.withValues(alpha: 0.05),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(color: Colors.transparent, child: Column(children: children)),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.subtitle, required this.scheme});

  final IconData icon;
  final String title;
  final String subtitle;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.scheme});

  final String message;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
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
          Expanded(child: Text(message, style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurface))),
        ],
      ),
    );
  }
}
