import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models.dart';
import '../../services/device.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../player.dart';
import '../widgets.dart';
import 'mobile_pages.dart';
import 'mobile_player.dart';

/// Liegt über allen Seiten: Bild-in-Bild, App-Wechsel und Schriftgröße.
class MobileHost extends StatefulWidget {
  const MobileHost({super.key, required this.child});
  final Widget child;

  @override
  State<MobileHost> createState() => _MobileHostState();
}

class _MobileHostState extends State<MobileHost> {
  late final AppLifecycleListener _life;
  String _sent = '';

  AppState get _st => AppScope.read(context);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: () => _st.suspend(), onShow: () => _st.wake());
    Device.listen(onPip: (v) => _st.setPip(v), onTogglePlay: () => _st.togglePlay());
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// Teilt Android mit, ob und in welchem Format Bild-in-Bild starten soll.
  void _syncPip(AppState st) {
    final wanted = st.pipEnabled && st.current != null && st.playerError == null;
    final playing = st.player.state.playing;
    final w = st.player.state.width ?? 16;
    final h = st.player.state.height ?? 9;
    final key = '$wanted $playing $w $h';
    if (key == _sent) return;
    _sent = key;
    Device.updatePip(wanted: wanted, playing: playing, width: w, height: h);
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    _syncPip(st);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Stack(fit: StackFit.expand, children: [
          _FreezeSize(active: st.pip, child: widget.child),
          if (st.pip) const Positioned.fill(child: VideoSurface()),
        ]),
      ),
    );
  }
}

/// Behält die letzte Größe bei, solange etwas anderes darüberliegt. So bleiben
/// Scrollpositionen erhalten und nichts wird für ein Mini-Fenster neu umbrochen.
class _FreezeSize extends StatefulWidget {
  const _FreezeSize({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_FreezeSize> createState() => _FreezeSizeState();
}

class _FreezeSizeState extends State<_FreezeSize> {
  Size? _size;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        if (!widget.active || _size == null) _size = box.biggest;
        final s = _size!;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: s.width,
            maxWidth: s.width,
            minHeight: s.height,
            maxHeight: s.height,
            child: widget.child,
          ),
        );
      });
}

/// Hauptgerüst auf dem Handy: Inhalt, Mini-Player und Navigation unten.
class MobileShell extends StatelessWidget {
  const MobileShell({super.key});

  static int _tab(AppView v) => switch (v) {
        AppView.live || AppView.search => 0,
        AppView.movie => 1,
        AppView.series => 2,
        AppView.list => 3,
        AppView.resume || AppView.more => 4,
      };

  void _go(AppState st, int i) {
    switch (i) {
      case 0:
        st.showView(AppView.live);
      case 1:
        st.showView(AppView.movie);
      case 2:
        // Erneutes Antippen schließt die geöffnete Serie.
        if (st.view == AppView.series) st.closeSeries();
        st.showView(AppView.series);
      case 3:
        st.showView(AppView.list, listId: st.currentList?.id ?? UserList.favoritesId);
      default:
        st.showView(AppView.more);
    }
  }

  void _back(AppState st) {
    if (st.fullscreen) {
      exitFullscreen(st);
    } else if (st.openSeries != null) {
      st.closeSeries();
      st.showView(AppView.series);
    } else if (st.view == AppView.resume) {
      st.showView(AppView.more);
    } else {
      st.showView(AppView.live);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    if (st.sources.isEmpty) return const MobileStartPage();

    final Widget page = switch (st.view) {
      AppView.live || AppView.search => const MobileLivePage(),
      AppView.movie => const MobileVodPage(key: ValueKey('movie'), section: Section.movie),
      AppView.series => const MobileVodPage(key: ValueKey('series'), section: Section.series),
      AppView.list => const MobileListPage(),
      AppView.resume => const MobileResumePage(),
      AppView.more => const MobileMorePage(),
    };
    final playerOnPage = st.view == AppView.live || st.view == AppView.search || st.view == AppView.list;
    final mini = st.current != null && st.current!.isLive && !playerOnPage;

    return PopScope(
      canPop: !st.fullscreen && st.view == AppView.live,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back(st);
      },
      child: Stack(fit: StackFit.expand, children: [
        _FreezeSize(
          active: st.fullscreen,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: page,
            bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
              if (st.update != null) const MobileUpdateBar(),
              if (mini) const MobileMiniPlayer(),
              NavigationBar(
                height: 66,
                backgroundColor: C.sidebar,
                indicatorColor: const Color(0xFF1B3A32),
                selectedIndex: _tab(st.view),
                onDestinationSelected: (i) => _go(st, i),
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.live_tv_rounded), label: 'Live-TV'),
                  NavigationDestination(icon: Icon(Icons.movie_outlined), label: 'Filme'),
                  NavigationDestination(icon: Icon(Icons.video_library_outlined), label: 'Serien'),
                  NavigationDestination(icon: Icon(Icons.format_list_bulleted_rounded), label: 'Listen'),
                  NavigationDestination(icon: Icon(Icons.menu_rounded), label: 'Mehr'),
                ],
              ),
            ]),
          ),
        ),
        if (st.fullscreen) const Positioned.fill(child: MobileFullscreen()),
      ]),
    );
  }
}
