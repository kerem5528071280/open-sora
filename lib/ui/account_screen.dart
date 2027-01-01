import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/account_controller.dart';
import 'widgets/cover_art.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _server = TextEditingController();
  bool _register = false;
  bool _obscure = true;
  bool _startingPairing = false;

  @override
  void initState() {
    super.initState();
    final account = context.read<AccountController>();
    _server.text = account.baseUrl;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final account = context.read<AccountController>();
    final messenger = ScaffoldMessenger.of(context);
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.length < 6) {
      messenger.showSnackBar(const SnackBar(content: Text('Geçerli bir e-posta ve en az 6 karakterli şifre gir.')));
      return;
    }
    try {
      await account.setBaseUrl(_server.text);
      if (_register) {
        await account.register(email, password);
      } else {
        await account.login(email, password);
      }
    } on AccountException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(content: Text('Giriş yapılamadı.')));
    }
  }

  Future<void> _startPcPairing() async {
    if (_startingPairing) return;
    setState(() => _startingPairing = true);
    final account = context.read<AccountController>();
    try {
      await account.setBaseUrl(_server.text);
      final session = await account.startPairing();
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PcPairingDialog(session: session, account: account),
      );
      if (ok == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cihaz bağlandı ve senkron başlatıldı.')));
      }
    } on AccountException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşleştirme başlatılamadı.')));
    } finally {
      if (mounted) setState(() => _startingPairing = false);
    }
  }

  Future<void> _approveCode() async {
    final account = context.read<AccountController>();
    final controller = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            title: const Text('Bilgisayarı bağla'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Bilgisayarda OpenSora’da görünen 6 haneli kodu gir. Bilgisayar bu hesapla senkronlanır.',
                    style: TextStyle(fontSize: 13, height: 1.4, color: Theme.of(dialogContext).colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 8),
                    decoration: const InputDecoration(counterText: '', hintText: '000000'),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(error!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error, fontSize: 12.5)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Vazgeç')),
              FilledButton(
                onPressed: () async {
                  final code = controller.text.trim();
                  if (!RegExp(r'^\d{6}$').hasMatch(code)) {
                    setDialogState(() => error = '6 haneli kodu gir.');
                    return;
                  }
                  try {
                    await account.approvePairing(code);
                    if (dialogContext.mounted) Navigator.of(dialogContext).pop(true);
                  } on AccountException catch (e) {
                    setDialogState(() => error = e.message);
                  } catch (_) {
                    setDialogState(() => error = 'Kod onaylanamadı.');
                  }
                },
                child: const Text('Onayla'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bilgisayar hesabına bağlandı.')));
    }
  }

  Future<void> _showDevices() async {
    final account = context.read<AccountController>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bağlı cihazlar'),
        content: SizedBox(
          width: 420,
          height: 300,
          child: FutureBuilder<List<AccountDevice>>(
            future: account.fetchDevices(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
              }
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    snapshot.error is AccountException ? (snapshot.error as AccountException).message : 'Cihazlar alınamadı.',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                );
              }
              final devices = snapshot.data ?? const [];
              if (devices.isEmpty) return const Center(child: Text('Bağlı cihaz bulunamadı.'));
              return ListView(
                children: [
                  for (final device in devices)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(device.current ? Icons.computer_rounded : Icons.devices_other_rounded),
                      title: Text(device.deviceName.isEmpty ? 'OpenSora cihazı' : device.deviceName),
                      subtitle: Text('${device.platform.isEmpty ? 'bilinmiyor' : device.platform}${device.current ? ' • bu cihaz' : ''}'),
                      trailing: device.current
                          ? null
                          : IconButton(
                              tooltip: 'Cihazı kaldır',
                              icon: const Icon(Icons.link_off_rounded),
                              onPressed: () async {
                                try {
                                  await account.removeDevice(device.id);
                                  if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                                  if (mounted) _showDevices();
                                } catch (_) {}
                              },
                            ),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Kapat'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountController>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.cloud_sync_rounded, size: 23),
            SizedBox(width: 10),
            Text('Hesap ve senkron', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19, letterSpacing: -0.2)),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            children: [
              if (account.isLoggedIn)
                _buildSignedIn(context, account, scheme)
              else
                _buildSignedOut(context, account, scheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignedOut(BuildContext context, AccountController account, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [scheme.primary.withValues(alpha: 0.18), scheme.secondary.withValues(alpha: 0.10)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: scheme.primary.withValues(alpha: 0.18)),
          ),
          child: Row(
            children: [
              const BrandGlyph(size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('OpenSora hesabın', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                    const SizedBox(height: 3),
                    Text(
                      'Beğenilerin, çalma listelerin ve geçmişin telefonunla bilgisayarın arasında eşitlensin. Ses dosyaları yüklenmez.',
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'E-posta', prefixIcon: Icon(Icons.alternate_email_rounded)),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: _obscure,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Şifre',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: _obscure ? 'Şifreyi göster' : 'Şifreyi gizle',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 4),
            childrenPadding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
            title: Text('Sunucu adresi', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
            subtitle: Text(account.baseUrl, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant.withValues(alpha: 0.8))),
            children: [
              TextField(
                controller: _server,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Örn. https://sync.example.com', prefixIcon: Icon(Icons.dns_outlined)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: account.busy ? null : _submit,
          icon: account.busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Icon(_register ? Icons.person_add_alt_1_rounded : Icons.login_rounded, size: 19),
          label: Text(_register ? 'Hesap oluştur' : 'Giriş yap'),
        ),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: account.busy ? null : () => setState(() => _register = !_register),
            child: Text(_register ? 'Zaten hesabım var, giriş yap' : 'Hesabın yok mu? Hesap oluştur'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Divider(color: scheme.onSurface.withValues(alpha: 0.1))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('veya', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
            Expanded(child: Divider(color: scheme.onSurface.withValues(alpha: 0.1))),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: scheme.onSurface.withValues(alpha: 0.06)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, color: scheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text('Telefonundan bağlan', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: scheme.onSurface)),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                'Telefonunda OpenSora hesabına giriş yaptıysan bu bilgisayarı şifre yazmadan bağlayabilirsin.',
                style: TextStyle(fontSize: 12.5, height: 1.35, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _startingPairing ? null : _startPcPairing,
                icon: _startingPairing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('QR / kod ile bu bilgisayarı bağla'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignedIn(BuildContext context, AccountController account, ColorScheme scheme) {
    final user = account.user!;
    final lastSync = account.lastSync;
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
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: scheme.onSurface.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: scheme.primary.withValues(alpha: 0.18),
                child: Text(
                  user.email.isNotEmpty ? user.email.substring(0, 1).toUpperCase() : 'O',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.primary),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface)),
                    const SizedBox(height: 3),
                    Text(
                      account.syncing ? 'Senkronize ediliyor…' : lastLabel,
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                    ),
                    if (account.syncError != null) ...[
                      const SizedBox(height: 5),
                      Text(account.syncError!, style: TextStyle(fontSize: 12, color: scheme.error)),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Şimdi senkronize et',
                onPressed: account.syncing ? null : () => account.syncNow(),
                icon: account.syncing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                    : const Icon(Icons.sync_rounded),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Section(
          children: [
            ListTile(
              leading: Icon(Icons.devices_rounded, color: scheme.onSurfaceVariant),
              title: const Text('Bağlı cihazlar', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              subtitle: Text('Telefon ve bilgisayarlarını görüntüle, oturumları kaldır', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _showDevices,
            ),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              leading: Icon(Icons.qr_code_scanner_rounded, color: scheme.onSurfaceVariant),
              title: const Text('Bilgisayarı bağla', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              subtitle: Text('Bilgisayardaki kodu girerek onu bu hesaba bağla', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _approveCode,
            ),
            const Divider(indent: 16, endIndent: 16),
            ListTile(
              leading: Icon(Icons.logout_rounded, color: scheme.error),
              title: Text('Çıkış yap', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: scheme.error)),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Çıkış yap'),
                    content: const Text('Bu cihazda oturum kapatılacak. Yerel kitaplığın silinmez; tekrar giriş yaptığında senkron devam eder.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Vazgeç')),
                      FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Çıkış yap')),
                    ],
                  ),
                );
                if (ok == true && mounted) await account.logout();
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Senkron yalnızca beğeniler, çalma listeleri ve son çalınanları kapsar; indirdiğin ses dosyaları ve arama geçmişin cihazında kalır.',
          style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}

class _Section extends StatelessWidget {
  const _Section({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.05)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(color: Colors.transparent, child: Column(children: children)),
    );
  }
}

class _PcPairingDialog extends StatefulWidget {
  const _PcPairingDialog({required this.session, required this.account});

  final PairingSession session;
  final AccountController account;

  @override
  State<_PcPairingDialog> createState() => _PcPairingDialogState();
}

class _PcPairingDialogState extends State<_PcPairingDialog> {
  Timer? _timer;
  bool _checking = false;
  bool _finished = false;
  String? _status = 'Telefonun onayı bekleniyor…';
  bool _expired = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_checking || _finished) return;
    _checking = true;
    try {
      final ok = await widget.account.pollPairing(widget.session.secret);
      if (!mounted) return;
      if (ok) {
        _finished = true;
        _timer?.cancel();
        Navigator.of(context).pop(true);
      } else {
        setState(() {});
      }
    } on AccountException catch (e) {
      if (!mounted) return;
      _timer?.cancel();
      setState(() {
        _expired = true;
        _status = e.message;
      });
    } catch (_) {
      // Network hiccup: keep polling until expiry.
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _remaining {
    final diff = widget.session.expiresAt.difference(DateTime.now());
    if (diff.isNegative) return 'Süre doldu';
    final m = diff.inMinutes;
    final s = diff.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')} kaldı';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Bu bilgisayarı bağla'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Telefonunda OpenSora → Ayarlar → Hesap ve senkron → “Bilgisayarı bağla” bölümüne bu kodu gir.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.4, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              SelectableText(
                widget.session.code,
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 10, color: scheme.primary, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 4),
              Text(_remaining, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(
                  data: widget.session.deepLink,
                  size: 190,
                  backgroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: _expired ? Icon(Icons.error_outline_rounded, size: 15, color: scheme.error) : const CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Flexible(child: Text(_status ?? '', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: _expired ? scheme.error : scheme.onSurfaceVariant))),
                ],
              ),
              if (_expired) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Kapat ve yeni kod oluştur'),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Vazgeç')),
      ],
    );
  }
}
