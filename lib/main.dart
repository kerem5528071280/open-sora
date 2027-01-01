import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/lyrics_service.dart';
import 'core/models.dart';
import 'core/music_api.dart';
import 'core/stream_resolver.dart';
import 'data/downloads_controller.dart';
import 'data/drive_sync_controller.dart';
import 'data/library_controller.dart';
import 'data/playlist_exporter.dart';
import 'data/settings_controller.dart';
import 'player/audio_handler.dart';
import 'player/linux_mpris.dart';
import 'player/media_keys.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';

bool _notificationAsked = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Desktop audio backend (media_kit / libmpv). Mobile uses just_audio's
  // native backends (ExoPlayer on Android, AVPlayer on iOS).
  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    JustAudioMediaKit.ensureInitialized(
      linux: Platform.isLinux,
      windows: Platform.isWindows,
      macOS: Platform.isMacOS,
    );
  }

  final prefs = await SharedPreferences.getInstance();
  final settings = SettingsController(prefs);

  final library = LibraryController();
  await library.init();

  final driveSync = DriveSyncController(library: library, prefs: prefs);
  await driveSync.init();
  final playlistExporter = PlaylistExporter();
  await playlistExporter.init();

  final api = MusicApi(hl: settings.hl, gl: settings.gl);
  final resolver = StreamResolver(api: api, library: library, settings: settings);
  final lyricsService = LyricsService(api: api);
  final downloads = DownloadsController(resolver: resolver, library: library);

  final handler = await createAudioHandler(
    resolver: resolver,
    api: api,
    settings: settings,
    onTrackStarted: (Track track) {
      library.addRecent(track);
      if (Platform.isAndroid && !_notificationAsked) {
        _notificationAsked = true;
        Permission.notification.request().catchError((_) => PermissionStatus.denied);
      }
    },
  );
  await handler.init();

  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    installMediaKeyHandler(handler);
  }
  if (Platform.isLinux) {
    await LinuxMprisService(handler).start();
  }

  if (Platform.isAndroid) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Color(0xFF0D0C13),
    ));
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<LibraryController>.value(value: library),
        ChangeNotifierProvider<DownloadsController>.value(value: downloads),
        ChangeNotifierProvider<AuraAudioHandler>.value(value: handler),
        ChangeNotifierProvider<DriveSyncController>.value(value: driveSync),
        Provider<PlaylistExporter>.value(value: playlistExporter),
        Provider<MusicApi>.value(value: api),
        Provider<LyricsService>.value(value: lyricsService),
        Provider<StreamResolver>.value(value: resolver),
      ],
      child: const OpenSoraApp(),
    ),
  );
}

class OpenSoraApp extends StatelessWidget {
  const OpenSoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'OpenSora',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: settings.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 320),
      themeAnimationCurve: Curves.easeOutCubic,
      home: const AppShell(),
    );
  }
}
