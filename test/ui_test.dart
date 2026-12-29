import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:noad_iptv/main.dart';
import 'package:noad_iptv/models.dart';
import 'package:noad_iptv/services/storage.dart';
import 'package:noad_iptv/state/app_state.dart';
import 'package:noad_iptv/ui/mobile/mobile_player.dart';
import 'package:noad_iptv/ui/player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_xtream.dart';

/// Mit NOAD_SHOTS=1 und --update-goldens entstehen Bildschirmfotos in test/shots/.
final _shots = Platform.environment['NOAD_SHOTS'] == '1';

Future<void> _fonts() async {
  final root = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async => ByteData.sublistView(await File('$root/$f').readAsBytes());
  // Auch unter den Namen der Systemschriften, die Flutter auf dem Desktop nutzt.
  for (final family in ['Roboto', '.AppleSystemUIFont', 'Segoe UI']) {
    final l = FontLoader(family);
    for (final w in ['Regular', 'Medium', 'Bold']) {
      l.addFont(read('Roboto-$w.ttf'));
    }
    await l.load();
  }
  await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
}

void main() {
  late FakeXtream server;
  final device = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    MediaKit.ensureInitialized();
    await _fonts();
    server = await FakeXtream.start();
  });
  tearDownAll(() => server.stop());

  Source src({String id = 's1', String name = 'Demo', String user = 'benutzer'}) =>
      Source(id: id, name: name, type: SourceType.xtream, server: server.url, user: user, pass: 'geheim');
  MediaItem live(int n, String name) => MediaItem(
      sourceId: 's1', section: Section.live, name: name, categoryId: '1', url: '${server.url}/live/benutzer/geheim/$n.ts');

  Future<AppState> start(WidgetTester t, {bool empty = false, Size size = const Size(412, 892)}) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = size * 2;
    t.view.padding = const FakeViewPadding(top: 72, bottom: 40);
    t.view.viewPadding = const FakeViewPadding(top: 72, bottom: 40);
    addTearDown(t.view.reset);
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('com.alexmercerind/media_kit_video'), (c) async {
      // Wie das echte Plugin eine Textur melden, sonst wartet der Player ewig.
      if (c.method == 'VideoOutputManager.Create') {
        unawaited(m.handlePlatformMessage(
          'com.alexmercerind/media_kit_video',
          const StandardMethodCodec().encodeMethodCall(MethodCall('VideoOutput.Resize', {
            'handle': int.parse(c.arguments['handle'] as String),
            'id': 1,
            'rect': {'left': 0, 'top': 0, 'width': 1, 'height': 1},
          })),
          (_) {},
        ));
      }
      return null;
    });
    m.setMockMethodCallHandler(const MethodChannel('noad/device'), (c) async {
      device.add('${c.method} ${c.arguments ?? ''}');
      return c.method.startsWith('get') ? 0.5 : null;
    });
    String enc(List<dynamic> l) => jsonEncode([for (final e in l) e.toJson()]);
    final ep = MediaItem(
        sourceId: 's1', section: Section.series, name: 'Nebelbank', categoryId: '1', seriesId: '7', meta: 'S02E04',
        url: '${server.url}/series/benutzer/geheim/204.mp4');
    final film = MediaItem(
        sourceId: 's1', section: Section.movie, name: 'Big Buck Bunny', categoryId: '1', meta: '2008',
        url: '${server.url}/movie/benutzer/geheim/100.mkv');
    Progress p(MediaItem i, int pos, int dur, [String? s]) => Progress(
        item: i, position: Duration(minutes: pos), duration: Duration(minutes: dur), updated: DateTime(2026, 12, 1), seriesName: s);
    SharedPreferences.setMockInitialValues(empty
        ? {}
        : {
            'sources': enc([src(), src(id: 's2', name: 'Sport-Paket', user: 'sport')]),
            'lists': enc([
              UserList(id: 'fav', name: 'Favoriten', color: 0xFFF5B942, items: [live(1, 'Nordlicht HD'), live(2, 'Filmabend')]),
              UserList(id: 'l1', name: 'Sport', color: 0xFF7AA7FF, items: [live(8, 'Sportfeld 1'), live(9, 'Sportfeld 2'), live(10, 'Boxengasse TV')]),
            ]),
            'progress': enc([p(film, 2, 10), p(ep, 30, 48, 'Hafenkommissar')]),
          });
    late AppState st;
    await t.runAsync(() async {
      st = AppState(await Storage.open(), appVersion: '');
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await t.pumpWidget(NoAdApp(state: st));
    await t.pump(const Duration(milliseconds: 400));
    return st;
  }

  /// Echte Zeit für Netzwerk, danach Bild aufbauen.
  Future<void> settle(WidgetTester t, [int ms = 500]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.pump(const Duration(milliseconds: 500));
  }

  Future<void> shot(WidgetTester t, String name) async {
    final e = t.takeException();
    if (e != null) {
      // ignore: avoid_print
      print('LAYOUT $name: $e');
      for (final f in t.allRenderObjects.whereType<RenderFlex>()) {
        if (f.direction != Axis.horizontal || !f.hasSize) continue;
        var w = 0.0;
        f.visitChildren((c) => w += (c as RenderBox).size.width);
        // ignore: avoid_print
        if (w > f.size.width + 1) print('LAYOUT zu breit: $w > ${f.size.width} ${f.debugCreator}');
      }
      fail('Layoutfehler in $name');
    }
    if (_shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  Future<void> close(WidgetTester t, AppState st) async {
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      unawaited(st.player.dispose());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    // Leerlauf-Timer offener Verbindungen ablaufen lassen
    await t.pump(const Duration(seconds: 30));
  }

  testWidgets('Handy: Durchlauf aller Ansichten', (t) async {
    final st = await start(t);
    expect(find.text('Südwelle'), findsOneWidget);
    await shot(t, '01_live_leer');

    // Sender starten
    await t.tap(find.text('Nordlicht HD'));
    await settle(t);
    expect(st.current?.name, 'Nordlicht HD');
    expect(find.byType(MobilePlayerBox), findsOneWidget);
    expect(device.any((d) => d.startsWith('updatePip') && d.contains('wanted: true')), isTrue);
    await shot(t, '02_live');

    // Kategorie über die Auswahl von unten
    await t.tap(find.text('Kategorien'));
    await settle(t, 50);
    await shot(t, '03_kategorien');
    await t.tap(find.text('Dokumentation').last);
    await settle(t, 50);
    expect(find.text('Doku Welt'), findsOneWidget);
    expect(find.text('Südwelle'), findsNothing);
    st.selectCategory(Section.live, null);
    await settle(t, 50);

    // Gedrückt halten → Favorit
    await t.longPress(find.text('Weitblick TV'));
    await settle(t, 50);
    await shot(t, '04_menue');
    await t.tap(find.text('Zu Favoriten'));
    await settle(t, 50);
    expect(st.favorites.items.any((i) => i.name == 'Weitblick TV'), isTrue);

    // Filme mit Mini-Player
    await t.tap(find.text('Filme'));
    await settle(t);
    expect(find.byType(MobileMiniPlayer), findsOneWidget);
    expect(find.text('Sintel'), findsWidgets);
    await shot(t, '05_filme');

    // Serie mit Episoden
    await t.tap(find.text('Serien'));
    await settle(t);
    await t.tap(find.text('Hafenkommissar').last);
    await settle(t);
    expect(find.text('S2 E4 fortsetzen'), findsOneWidget);
    expect(find.text('Leuchtfeuer'), findsOneWidget);
    await shot(t, '06_serie');
    // Zurück-Geste schließt die Serie, nicht die App
    await t.binding.handlePopRoute();
    await settle(t, 50);
    expect(st.openSeries, isNull);

    // Listen
    await t.tap(find.text('Listen'));
    await settle(t, 50);
    expect(find.byType(MobilePlayerBox), findsOneWidget);
    st.showView(AppView.list, listId: 'l1');
    await settle(t, 50);
    await shot(t, '07_liste_mit_player');
    unawaited(st.stop());
    await settle(t);
    await shot(t, '08_liste');

    // Mehr, Weiterschauen
    await t.tap(find.text('Mehr'));
    await settle(t, 50);
    expect(find.text('Exportieren'), findsOneWidget);
    expect(find.textContaining('Gültig bis'), findsWidgets);
    await shot(t, '09_mehr');
    await t.tap(find.text('Videoausgabe'));
    await settle(t, 50);
    await shot(t, '09b_videoausgabe');
    // Das Umschalten selbst prüft der Probelauf im Emulator.
    await t.tap(find.textContaining('Standard –'));
    await settle(t, 50);
    expect(st.videoOutput, VideoOutput.standard);
    await t.tap(find.text('Weiterschauen'));
    await settle(t, 50);
    await shot(t, '10_weiterschauen');

    // Suche
    st.showView(AppView.live);
    await settle(t, 50);
    await t.tap(find.byTooltip('Suchen'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'sp');
    await settle(t);
    expect(find.text('Sportfeld 1'), findsWidgets);
    expect(find.text('Spring'), findsWidgets);
    await shot(t, '11_suche');
    await t.tap(find.text('Sportfeld 1').first);
    await settle(t);
    expect(st.current?.name, 'Sportfeld 1');
    expect(find.byType(MobilePlayerBox), findsOneWidget);
    await close(t, st);
  });

  testWidgets('Handy: Vollbild, Gesten, Bild-in-Bild, Hintergrund', (t) async {
    final st = await start(t);
    await t.tap(find.text('Nordlicht HD'));
    await settle(t);
    await t.tap(find.byTooltip('Vollbild'));
    t.view.physicalSize = const Size(892, 412) * 2;
    await settle(t);
    expect(find.byType(MobileFullscreen), findsOneWidget);
    await shot(t, '12_vollbild');

    // Rechts hochwischen = lauter, links = heller
    device.clear();
    final g = await t.startGesture(const Offset(750, 300));
    await g.moveBy(const Offset(0, -30));
    await settle(t, 50);
    await g.moveBy(const Offset(0, -60));
    await t.pump();
    await shot(t, '13_lautstaerke');
    await g.up();
    expect(device.any((d) => d.startsWith('setVolume')), isTrue);
    device.clear();
    final b = await t.startGesture(const Offset(150, 300));
    await b.moveBy(const Offset(0, -30));
    await settle(t, 50);
    await b.moveBy(const Offset(0, -60));
    await b.up();
    expect(device.any((d) => d.startsWith('setBrightness')), isTrue);
    await settle(t, 50);

    // Senderliste
    await t.tap(find.byTooltip('Senderliste'));
    await settle(t, 50);
    await shot(t, '14_senderliste');

    // Zurück beendet das Vollbild, Live läuft weiter
    await t.binding.handlePopRoute();
    t.view.physicalSize = const Size(412, 892) * 2;
    await settle(t);
    expect(st.fullscreen, isFalse);
    expect(st.current?.name, 'Nordlicht HD');
    expect(device, contains('setBrightness {value: -1.0}'));

    // Android meldet Bild-in-Bild: nur noch das Video
    Future<void> native(String method, [Object? arg]) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'noad/device', const StandardMethodCodec().encodeMethodCall(MethodCall(method, arg)), (_) {});
    await native('pipChanged', true);
    t.view.physicalSize = const Size(264, 149) * 2;
    t.view.padding = FakeViewPadding.zero;
    await settle(t, 50);
    expect(st.pip, isTrue);
    expect(find.byType(VideoSurface), findsOneWidget);
    await shot(t, '15_bild_in_bild');
    await native('pipChanged', false);
    t.view.physicalSize = const Size(412, 892) * 2;
    await settle(t, 50);
    expect(st.pip, isFalse);

    // Hintergrund trennt Live-TV, Rückkehr startet es wieder
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle(t);
    expect(st.player.state.playlist.medias, isEmpty);
    expect(st.current, isNotNull);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(st.current?.name, 'Nordlicht HD');
    expect(st.buffering, isTrue); // wird neu verbunden

    // Film: Verlassen des Vollbilds beendet ihn
    final film = st.catalog('s1', Section.movie).items;
    st.showView(AppView.movie);
    await settle(t);
    expect(film, isEmpty); // war noch nicht geladen
    await t.tap(find.text('Sintel').last);
    t.view.physicalSize = const Size(892, 412) * 2;
    await settle(t);
    await shot(t, '16_film_vollbild');
    unawaited(exitFullscreen(st));
    t.view.physicalSize = const Size(412, 892) * 2;
    await settle(t);
    expect(st.current, isNull);
    await close(t, st);
  });

  testWidgets('Handy: erster Start, falsche und richtige Zugangsdaten', (t) async {
    final st = await start(t, empty: true);
    expect(find.text('Willkommen bei noAd'), findsOneWidget);
    await shot(t, '17_start');
    final f = find.byType(TextField);
    await t.enterText(f.at(1), server.url);
    await t.enterText(f.at(2), 'benutzer');
    await t.enterText(f.at(3), 'falsch');
    await t.ensureVisible(find.text('Testen und hinzufügen'));
    await t.tap(find.text('Testen und hinzufügen'));
    await settle(t);
    expect(find.textContaining('Anmeldung fehlgeschlagen'), findsOneWidget);
    expect(st.sources, isEmpty);
    await t.ensureVisible(find.text('Trotzdem speichern'));
    await t.pump(const Duration(milliseconds: 300));
    await shot(t, '18_start_fehler');
    await t.enterText(f.at(3), 'geheim');
    await t.ensureVisible(find.text('Testen und hinzufügen'));
    await t.tap(find.text('Testen und hinzufügen'));
    await settle(t, 900);
    expect(st.sources, hasLength(1));
    expect(find.text('Nordlicht HD'), findsOneWidget);
    await close(t, st);
  });

  testWidgets('Übertragen: Export von Gerät A, Import auf Gerät B', (t) async {
    final a = await start(t);
    final data = (await t.runAsync(a.exportData))!;
    final json = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
    await close(t, a);

    final b = await start(t, empty: true);
    await t.runAsync(() => b.importData(json));
    await settle(t);
    expect(b.sources.map((s) => s.name), ['Demo', 'Sport-Paket']);
    expect(b.sources.first.pass, 'geheim');
    expect(b.favorites.items, hasLength(2));
    expect(b.lists.firstWhere((l) => l.name == 'Sport').items, hasLength(3));
    expect(b.resumeList, hasLength(2));
    // Zweiter Import verdoppelt nichts
    await t.runAsync(() => b.importData(json));
    expect(b.sources, hasLength(2));
    expect(b.favorites.items, hasLength(2));
    expect(b.lists, hasLength(2));
    // Gleicher Zugang mit anderer Kennung wird erkannt und umgehängt
    final other = jsonDecode(jsonEncode(json).replaceAll('"s1"', '"x9"')) as Map<String, dynamic>;
    await t.runAsync(() => b.importData(other));
    expect(b.sources, hasLength(2));
    expect(b.favorites.items.every((i) => i.sourceId == 's1'), isTrue);
    await settle(t);
    await close(t, b);
  });

  testWidgets('Desktop: Ansicht unverändert, mit „Sichern & übertragen“', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final st = await start(t, size: const Size(1360, 860));
      expect(find.text('Meine Listen'.toUpperCase()), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await t.tap(find.text('Nordlicht HD'));
      await settle(t);
      await shot(t, '20_desktop_live');
      await t.tap(find.text('Sichern & übertragen'));
      await settle(t, 50);
      await shot(t, '21_desktop_uebertragen');
      await t.tap(find.text('Exportieren'));
      await settle(t, 50);
      await t.enterText(find.byType(TextField).at(1), 'kurz');
      await t.tap(find.text('Weiter'));
      await settle(t, 50);
      expect(find.textContaining('Mindestens 8 Zeichen'), findsOneWidget);
      await t.tap(find.text('Abbrechen'));
      await settle(t, 50);
      // Vollbild und zurück lässt Live-TV im Mini-Player weiterlaufen
      st.showView(AppView.movie);
      await settle(t);
      unawaited(enterFullscreen(st));
      await settle(t, 50);
      unawaited(exitFullscreen(st));
      await settle(t);
      expect(st.current?.name, 'Nordlicht HD');
      await shot(t, '22_desktop_filme');
      await close(t, st);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    testWidgets('Suche (${platform.name}): Weitertippen, während Treffer erscheinen', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final st = await start(t, size: const Size(1360, 860));
        EditableTextState field() => t.state<EditableTextState>(find.byType(EditableText).first);

        // Tippt wie eine echte Tastatur (enterText würde das Feld neu aktivieren).
        Future<void> type(String text) async {
          for (final c in text.split('')) {
            expect(t.testTextInput.hasAnyClients, isTrue, reason: 'Suchfeld nimmt „$c“ nicht an');
            final v = field().textEditingValue;
            expect(v.selection.isValid, isTrue);
            t.testTextInput.updateEditingValue(TextEditingValue(
              text: v.text.replaceRange(v.selection.start, v.selection.end, c),
              selection: TextSelection.collapsed(offset: v.selection.start + 1),
            ));
            await settle(t, 50);
          }
        }

        final box = t.getCenter(find.byType(TextField).first);
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: box);
        await mouse.down(box);
        await mouse.up();
        await settle(t, 50);
        await type('spo');
        expect(st.view, AppView.search);
        expect(t.getCenter(find.byType(TextField).first), box, reason: 'Suchfeld darf nicht verrutschen');
        await mouse.moveTo(box + const Offset(100, 300));
        await settle(t, 50);
        await type('rtfeld');
        expect(st.search, 'sportfeld');
        expect(field().textEditingValue.text, 'sportfeld');
        expect(find.text('Sportfeld 1'), findsWidgets);
        await shot(t, '23_desktop_suche');

        // Leeren führt zurück, und es lässt sich direkt weitertippen.
        await t.tap(find.byTooltip('Suche leeren'));
        await settle(t, 50);
        expect(st.view, AppView.live);
        await t.tap(find.byType(TextField).first);
        await settle(t, 50);
        await type('nord');
        expect(st.search, 'nord');

        // Ein anderer Bereich beendet die Suche und leert das Feld.
        await t.tap(find.text('Filme').first);
        await settle(t);
        expect(st.view, AppView.movie);
        expect(field().textEditingValue.text, isEmpty);
        await t.tap(find.byType(TextField).first);
        await settle(t, 50);
        await type('big');
        expect(st.search, 'big');
        expect(t.takeException(), isNull);
        await close(t, st);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
