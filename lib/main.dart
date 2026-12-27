import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'services/device.dart';
import 'services/storage.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'ui/mobile/mobile_shell.dart';
import 'ui/shell.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    await windowManager.ensureInitialized();

    // Fenstergröße an den Bildschirm anpassen, damit die Titelleiste mit
    // Minimieren/Maximieren/Schließen nie über den Rand ragt (z. B. Laptop mit 150 % Skalierung).
    var size = const Size(1360, 860);
    var minSize = const Size(960, 600);
    var maximize = false;
    try {
      final d = await screenRetriever.getPrimaryDisplay();
      final screen = d.visibleSize ?? d.size;
      if (screen.width > 0 && screen.height > 0) {
        size = Size(
          size.width.clamp(0, screen.width * 0.92).toDouble(),
          size.height.clamp(0, screen.height * 0.9).toDouble(),
        );
        minSize = Size(
          minSize.width.clamp(0, screen.width * 0.8).toDouble(),
          minSize.height.clamp(0, screen.height * 0.8).toDouble(),
        );
        // Kleine Bildschirme: gleich maximiert starten.
        maximize = screen.width < 1300 || screen.height < 760;
      }
    } catch (_) {}

    final options = WindowOptions(
      title: 'noAd IPTV Player',
      size: size,
      minimumSize: minSize,
      center: true,
      backgroundColor: C.bg,
      titleBarStyle: TitleBarStyle.normal,
    );
    windowManager.waitUntilReadyToShow(options, () async {
      if (maximize) await windowManager.maximize();
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // Demo-Modus: flutter run -d macos --dart-define=NOAD_DEMO=true
  const demo = bool.fromEnvironment('NOAD_DEMO');
  final storage = await Storage.open(profile: demo ? 'demo2' : null);
  var version = '';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  runApp(NoAdApp(state: AppState(storage, appVersion: version, demo: demo)));
}

class NoAdApp extends StatelessWidget {
  const NoAdApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'noAd IPTV Player',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        builder: isMobile ? (_, child) => MobileHost(child: child!) : null,
        home: isMobile ? const MobileShell() : const Scaffold(body: Shell()),
      ),
    );
  }
}
