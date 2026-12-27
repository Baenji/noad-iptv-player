import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart' show Video, NoVideoControls;

import '../../models.dart';
import '../../services/device.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../player.dart';
import '../widgets.dart';
import 'mobile_widgets.dart';

/// Player oben in Live-TV und Listen, samt Name und Favorit darunter.
class MobilePlayerBox extends StatefulWidget {
  const MobilePlayerBox({super.key});

  @override
  State<MobilePlayerBox> createState() => _MobilePlayerBoxState();
}

class _MobilePlayerBoxState extends State<MobilePlayerBox> {
  bool _visible = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _arm() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _toggle() {
    setState(() => _visible = !_visible);
    if (_visible) _arm();
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final cur = st.current!;
    final src = st.sourceById(cur.sourceId)?.name ?? '';
    final sub = [src, st.categoryName(cur)].where((e) => e.isNotEmpty).join(' · ');
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ColoredBox(
        color: Colors.black,
        child: SafeArea(
          bottom: false,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            // Gesten liegen unter den Knöpfen, sonst warten diese auf einen Doppeltipp.
            child: Stack(fit: StackFit.expand, children: [
                if (!st.fullscreen && !st.pip) const VideoSurface() else const ColoredBox(color: Colors.black),
                if (st.playerError == null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggle,
                    onDoubleTap: () => enterFullscreen(st),
                  ),
                AnimatedOpacity(
                  opacity: _visible || !st.player.state.playing ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: IgnorePointer(
                    ignoring: !_visible && st.player.state.playing,
                    child: Stack(children: [
                      if (cur.isLive) const Positioned(top: 12, left: 12, child: LiveBadge()),
                      if (st.playerError == null)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Row(children: [
                            if (st.hasTrackChoice) ...[const TrackButton(size: 44), const SizedBox(width: 8)],
                            OverlayButton(
                              icon: st.player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              tooltip: st.player.state.playing ? 'Pause' : 'Weiter',
                              size: 44,
                              onTap: st.togglePlay,
                            ),
                            const SizedBox(width: 8),
                            OverlayButton(
                              icon: Icons.fullscreen_rounded,
                              tooltip: 'Vollbild',
                              size: 44,
                              onTap: () => enterFullscreen(st),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                ),
              ]),
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.border))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cur.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.2)),
              const SizedBox(height: 2),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: C.muted)),
            ]),
          ),
          IconButton(
            tooltip: st.isFavorite(cur) ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
            onPressed: () => st.toggleFavorite(cur),
            icon: Icon(st.isFavorite(cur) ? Icons.star_rounded : Icons.star_outline_rounded, color: C.star, size: 26),
          ),
          IconButton(
            tooltip: 'Zu Liste hinzufügen',
            onPressed: () => showListSheet(context, cur),
            icon: const Icon(Icons.playlist_add_rounded, size: 26),
          ),
          const SearchButton(),
        ]),
      ),
    ]);
  }
}

/// Schmale Leiste über der Navigation, wenn ein Sender nebenher läuft.
class MobileMiniPlayer extends StatelessWidget {
  const MobileMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final cur = st.current!;
    return Material(
      color: C.surface,
      child: InkWell(
        onTap: () => st.showView(AppView.live),
        child: Container(
          height: 64,
          padding: const EdgeInsets.fromLTRB(10, 0, 4, 0),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.border))),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: SizedBox(
                width: 80,
                height: 45,
                child: st.pip || st.fullscreen
                    ? const ColoredBox(color: Colors.black)
                    : Video(key: ObjectKey(st.video), controller: st.video, controls: NoVideoControls, fill: Colors.black),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(color: C.live, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(cur.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    st.playerError != null
                        ? 'Nicht erreichbar'
                        : st.buffering
                            ? 'Lädt…'
                            : (st.player.state.playing ? 'Läuft weiter' : 'Pausiert'),
                    style: const TextStyle(fontSize: 12, color: C.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: st.player.state.playing ? 'Pause' : 'Weiter',
              onPressed: st.togglePlay,
              icon: Icon(st.player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 26),
            ),
            IconButton(
              tooltip: 'Wiedergabe beenden',
              onPressed: st.stop,
              icon: const Icon(Icons.close_rounded, color: C.muted),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Vollbild im Querformat mit Wischgesten.
class MobileFullscreen extends StatefulWidget {
  const MobileFullscreen({super.key});

  @override
  State<MobileFullscreen> createState() => _MobileFullscreenState();
}

enum _Drag { none, brightness, volume }

class _MobileFullscreenState extends State<MobileFullscreen> {
  bool _visible = true;
  bool _list = false;
  Timer? _hide;

  _Drag _drag = _Drag.none;
  double _level = 0;
  bool _levelReady = false;

  String? _skip; // kurzer Hinweis beim Doppeltippen
  Timer? _skipTimer;
  Offset _tapPos = Offset.zero;

  @override
  void initState() {
    super.initState();
    _poke();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _skipTimer?.cancel();
    Device.setBrightness(-1);
    super.dispose();
  }

  void _poke() {
    _hide?.cancel();
    if (!_visible) setState(() => _visible = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !_list) setState(() => _visible = false);
    });
  }

  void _tap() {
    if (_list) {
      setState(() => _list = false);
      _poke();
    } else if (_visible) {
      _hide?.cancel();
      setState(() => _visible = false);
    } else {
      _poke();
    }
  }

  Future<void> _dragStart(DragStartDetails d, Size size) async {
    // Ränder frei lassen: dort gehören Wischgesten dem System.
    if (d.localPosition.dy < 40 || d.localPosition.dy > size.height - 40) return;
    final kind = d.localPosition.dx < size.width / 2 ? _Drag.brightness : _Drag.volume;
    _drag = kind;
    _levelReady = false;
    final v = kind == _Drag.brightness ? await Device.brightness() : await Device.volume();
    if (!mounted || _drag != kind) return;
    setState(() {
      _level = v;
      _levelReady = true;
    });
  }

  void _dragUpdate(DragUpdateDetails d, Size size) {
    if (_drag == _Drag.none || !_levelReady) return;
    setState(() => _level = (_level - d.delta.dy / (size.height * 0.7)).clamp(0.0, 1.0));
    _drag == _Drag.brightness ? Device.setBrightness(_level) : Device.setVolume(_level);
  }

  void _dragEnd() => setState(() {
        _drag = _Drag.none;
        _levelReady = false;
      });

  void _doubleTap(AppState st, Size size) {
    final back = _tapPos.dx < size.width / 2;
    final dur = st.player.state.duration;
    var to = st.player.state.position + Duration(seconds: back ? -10 : 10);
    if (to < Duration.zero) to = Duration.zero;
    if (dur > Duration.zero && to > dur) to = dur;
    st.player.seek(to);
    setState(() => _skip = back ? '−10 s' : '+10 s');
    _skipTimer?.cancel();
    _skipTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _skip = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final cur = st.current;
    if (cur == null) return const ColoredBox(color: Colors.black);
    final vod = !cur.isLive;
    final zap = st.zapList.length > 1;
    final sub = cur.section == Section.series
        ? [st.currentSeriesName ?? '', cur.meta ?? ''].where((e) => e.isNotEmpty).join(' · ')
        : (st.sourceById(cur.sourceId)?.name ?? '');

    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      return Material(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
            const VideoSurface(),
            if (st.playerError == null || _list)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _tap,
                onDoubleTapDown: vod ? (d) => _tapPos = d.localPosition : null,
                onDoubleTap: vod ? () => _doubleTap(st, size) : null,
                onVerticalDragStart: (d) => _dragStart(d, size),
                onVerticalDragUpdate: (d) => _dragUpdate(d, size),
                onVerticalDragEnd: (_) => _dragEnd(),
                onVerticalDragCancel: _dragEnd,
              ),
            AnimatedOpacity(
              opacity: _visible || st.playerError != null ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_visible && st.playerError == null,
                child: Stack(children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: _Shade(
                      top: true,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        OverlayButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Zurück',
                          size: 44,
                          onTap: () => exitFullscreen(st),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              if (cur.isLive) ...[const LiveBadge(solid: true), const SizedBox(width: 10)],
                              Flexible(
                                child: Text(sub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, color: C.text2)),
                              ),
                            ]),
                            const SizedBox(height: 2),
                            Text(cur.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                          ]),
                        ),
                        if (st.hasTrackChoice) ...[TrackButton(size: 44, onOpen: _poke), const SizedBox(width: 8)],
                        OverlayButton(
                          icon: Icons.picture_in_picture_alt_rounded,
                          tooltip: 'Bild-in-Bild',
                          size: 44,
                          onTap: () async {
                            if (!await Device.enterPip() && context.mounted) {
                              showInfo(context, 'Bild-in-Bild ist auf diesem Gerät nicht verfügbar oder ausgeschaltet.');
                            }
                          },
                        ),
                        if (zap) ...[
                          const SizedBox(width: 8),
                          OverlayButton(
                            icon: Icons.format_list_bulleted_rounded,
                            tooltip: cur.isLive ? 'Senderliste' : 'Episoden',
                            size: 44,
                            onTap: () {
                              setState(() => _list = !_list);
                              _poke();
                            },
                          ),
                        ],
                      ]),
                    ),
                  ),
                  if (st.playerError == null)
                    Center(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (zap)
                          OverlayButton(
                            icon: cur.isLive ? Icons.keyboard_arrow_up_rounded : Icons.skip_previous_rounded,
                            tooltip: 'Vorheriger',
                            size: 52,
                            onTap: () {
                              st.zap(-1);
                              _poke();
                            },
                          ),
                        const SizedBox(width: 36),
                        Tooltip(
                          message: st.player.state.playing ? 'Pause' : 'Weiter',
                          child: Material(
                            color: C.text,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () {
                                st.togglePlay();
                                _poke();
                              },
                              child: SizedBox(
                                width: 72,
                                height: 72,
                                child: Icon(st.player.state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    size: 36, color: C.bg),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 36),
                        if (zap)
                          OverlayButton(
                            icon: cur.isLive ? Icons.keyboard_arrow_down_rounded : Icons.skip_next_rounded,
                            tooltip: 'Nächster',
                            size: 52,
                            onTap: () {
                              st.zap(1);
                              _poke();
                            },
                          ),
                      ]),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Shade(
                      top: false,
                      child: Row(children: [
                        Expanded(child: vod ? const SeekBar(light: true) : const SizedBox()),
                        const SizedBox(width: 8),
                        OverlayButton(
                          icon: st.isFavorite(cur) ? Icons.star_rounded : Icons.star_outline_rounded,
                          color: C.star,
                          tooltip: st.isFavorite(cur) ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
                          size: 44,
                          onTap: () {
                            st.toggleFavorite(cur);
                            _poke();
                          },
                        ),
                        const SizedBox(width: 8),
                        OverlayButton(
                          icon: Icons.fullscreen_exit_rounded,
                          tooltip: 'Vollbild beenden',
                          size: 44,
                          onTap: () => exitFullscreen(st),
                        ),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
            if (_list)
              Positioned(right: 20, top: 12, bottom: 12, child: SafeArea(child: ZapPanel(onPick: _poke))),
            if (_drag != _Drag.none && _levelReady)
              Align(
                alignment: _drag == _Drag.brightness ? const Alignment(-0.86, 0) : const Alignment(0.86, 0),
                child: _LevelBar(
                  value: _level,
                  icon: _drag == _Drag.brightness ? Icons.light_mode_outlined : Icons.volume_up_rounded,
                  label: _drag == _Drag.brightness ? 'Helligkeit' : 'Lautstärke',
                ),
              ),
            if (_skip != null)
              Align(
                alignment: Alignment(_skip!.startsWith('+') ? 0.55 : -0.55, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(color: C.overlay, borderRadius: BorderRadius.circular(24)),
                  child: Text(_skip!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
        ]),
      );
    });
  }
}

class _Shade extends StatelessWidget {
  const _Shade({required this.top, required this.child});
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(24, top ? 14 : 32, 24, top ? 32 : 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Color(0xCC000000), Color(0x00000000)],
          ),
        ),
        child: SafeArea(top: false, bottom: false, child: child),
      );
}

class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.value, required this.icon, required this.label});
  final double value;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(color: C.overlay, borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 20),
          const SizedBox(height: 10),
          Container(
            width: 5,
            height: 120,
            alignment: Alignment.bottomCenter,
            decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(3)),
            child: Container(
              width: 5,
              height: 120 * value,
              decoration: BoxDecoration(color: C.text, borderRadius: BorderRadius.circular(3)),
            ),
          ),
          const SizedBox(height: 10),
          Text(label, style: const TextStyle(fontSize: 12)),
        ]),
      );
}
