import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models.dart';
import '../services/device.dart';
import '../services/m3u.dart';
import '../services/net.dart';
import '../services/playlist_files.dart';
import '../services/storage.dart';
import '../services/update.dart';
import '../services/xtream.dart';

/// Was in der Hauptfläche angezeigt wird.
/// [more] gibt es nur auf dem Handy (Quellen, Einstellungen, Übertragen).
enum AppView { live, movie, series, resume, list, search, more }

enum LoadState { idle, loading, ready, error }

class SourceStatus {
  LoadState state = LoadState.idle;
  String? error;
  AccountInfo? account;
}

/// Wie Android das Bild ausgibt.
enum VideoOutput {
  standard('Standard', 'Für fast alle Geräte die beste Wahl'),
  direct('Direkt', 'Hardware zeichnet direkt – hilft bei schwarzem Bild'),
  software('Software', 'Ohne Hardware – braucht mehr Akku');

  const VideoOutput(this.label, this.hint);
  final String label;
  final String hint;
}

class AppState extends ChangeNotifier {
  AppState(this._storage, {this.appVersion = '', this.demo = false}) {
    sources = _storage.loadSources();
    lists = _storage.loadLists();
    if (!lists.any((l) => l.isFavorites)) {
      lists.insert(0, UserList(id: UserList.favoritesId, name: 'Favoriten', color: 0xFFF5B942));
    }
    for (final p in _storage.loadProgress()) {
      progress[p.item.key] = p;
    }
    if (demo && sources.isEmpty) {
      sources.add(Source(id: 'demo', name: 'Demo', type: SourceType.m3uUrl, url: demoPlaylistUrl));
    }
    final last = _storage.lastSourceId;
    currentSourceId = sources.any((s) => s.id == last)
        ? last
        : (sources.isNotEmpty ? sources.first.id : null);

    recent = _storage.loadRecent();
    // Auf dem Handy regeln Lautstärketasten und Wischgeste die Systemlautstärke.
    volume = isMobile ? 100 : _storage.volume;
    pipEnabled = _storage.pipEnabled;
    sidebarCollapsed = _storage.sidebarCollapsed;
    videoOutput = isAndroid
        ? VideoOutput.values.firstWhere((v) => v.name == _storage.videoOutput, orElse: () => VideoOutput.standard)
        : VideoOutput.standard;
    _createPlayer();

    for (final s in sources) {
      loadSection(s, Section.live);
    }
    Future.delayed(const Duration(seconds: 3), checkUpdate);
  }

  /// Legt Player und Bildausgabe an (auch erneut, wenn die Ausgabe wechselt).
  void _createPlayer() {
    player = Player(configuration: const PlayerConfiguration(title: 'noAd IPTV Player', logLevel: MPVLogLevel.warn));
    // Sicherheit: libmpv soll keine externen Programme (youtube-dl/yt-dlp) starten.
    final native = player.platform;
    if (native is NativePlayer) {
      native.setProperty('ytdl', 'no').catchError((_) {});
      // Gemerkte Sprachen für Tonspur/Untertitel automatisch wählen.
      final a = _storage.audioLang;
      if (a != null && a.isNotEmpty) native.setProperty('alang', a).catchError((_) {});
      final sl = _storage.subLang;
      if (sl != null && sl.isNotEmpty) native.setProperty('slang', sl).catchError((_) {});
    }
    video = VideoController(
      player,
      configuration: switch (videoOutput) {
        VideoOutput.standard => const VideoControllerConfiguration(),
        VideoOutput.direct => const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec'),
        VideoOutput.software => const VideoControllerConfiguration(hwdec: 'no'),
      },
    );
    player.setVolume(volume);
    _playerSubs.addAll([
      player.stream.playing.listen((_) => notifyListeners()),
      player.stream.buffering.listen((b) {
        buffering = b;
        notifyListeners();
      }),
      player.stream.error.listen((_) => _onPlayerError()),
      if (demo)
        player.stream.log.listen((l) => debugPrint('noAd mpv ${videoOutput.name} [${l.prefix}] ${l.level}: ${l.text}')),
      if (isAndroid && videoOutput == VideoOutput.standard)
        player.stream.log.listen((l) {
          // Grafikausgabe nicht verfügbar: Ton liefe, das Bild bliebe schwarz.
          if (l.prefix.startsWith('vo/gpu') && l.text.contains('Failed initializing any suitable GPU context')) {
            setVideoOutput(VideoOutput.direct);
          }
        }),
      player.stream.position.listen(_onPosition),
      player.stream.tracks.listen((_) => notifyListeners()),
      player.stream.track.listen((_) => notifyListeners()),
      player.stream.duration.listen(_onDuration),
      player.stream.completed.listen((done) {
        if (done && current != null && !current!.isLive) {
          progress.remove(current!.key);
          _saveProgressSoon();
        }
      }),
    ]);
  }

  late VideoOutput videoOutput;

  /// Wechselt die Bildausgabe und setzt die laufende Wiedergabe damit fort.
  void setVideoOutput(VideoOutput v) {
    if (v == videoOutput) return;
    videoOutput = v;
    _storage.videoOutput = v.name;
    final old = player;
    for (final s in _playerSubs) {
      s.cancel();
    }
    _playerSubs.clear();
    _createPlayer();
    final cur = current;
    notifyListeners();
    if (cur != null) play(cur, seriesName: currentSeriesName);
    // Nur anhalten statt freigeben: Das Freigeben kann die Oberfläche blockieren,
    // wenn der Stream gerade hängt. Gewechselt wird ohnehin höchstens ein-, zweimal.
    old.stop();
  }

  final String appVersion;

  /// Demo-Modus (für Screenshots): eigenes Profil mit Beispiel-Playlist.
  final bool demo;
  static const demoPlaylistUrl =
      'https://raw.githubusercontent.com/Baenji/noad-iptv-player/main/docs/demo.m3u';

  void _seedDemo() {
    if (!demo || _storage.demoSeeded) return;
    final live = catalog('demo', Section.live).items;
    if (live.isEmpty) return;
    List<MediaItem> cat(String c) => live.where((i) => i.categoryId == c).toList();
    favorites.items.addAll([...cat('Unterhaltung').take(2), ...cat('Sport').take(1), ...cat('Dokumentation').take(1)]);
    lists.add(UserList(id: 'demo_sport', name: 'Sport', color: 0xFF7AA7FF, items: cat('Sport')));
    lists.add(UserList(id: 'demo_kids', name: 'Kids', color: 0xFFF08BD0, items: cat('Kinder')));
    _storage.saveLists(lists);
    _storage.demoSeeded = true;
  }

  // ------------------------------------------------------------- Oberfläche
  late bool sidebarCollapsed;

  final Map<String, double> _paneWidths = {};

  double paneWidth(String id, double fallback) =>
      _paneWidths[id] ??= _storage.paneWidth(id) ?? fallback;

  void setPaneWidth(String id, double w, {bool save = true}) {
    _paneWidths[id] = w;
    if (save) _storage.setPaneWidth(id, w);
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarCollapsed = !sidebarCollapsed;
    _storage.sidebarCollapsed = sidebarCollapsed;
    notifyListeners();
  }

  // ---------------------------------------------------------------- Update
  UpdateInfo? update;

  Future<void> checkUpdate() async {
    if (appVersion.isEmpty) return;
    final u = await checkForUpdate(appVersion);
    if (u != null && u.version != _storage.dismissedUpdate) {
      update = u;
      notifyListeners();
    }
  }

  void dismissUpdate() {
    _storage.dismissedUpdate = update?.version;
    update = null;
    notifyListeners();
  }

  final Storage _storage;
  final _playerSubs = <StreamSubscription>[];

  // ---------------------------------------------------------------- Daten
  late List<Source> sources;
  late List<UserList> lists;
  final Map<String, Progress> progress = {};

  final Map<String, SourceStatus> status = {};
  final Map<String, Map<Section, Catalog>> _catalogs = {};
  final Map<String, LoadState> _sectionState = {};
  final Map<String, String> _sectionError = {};
  final Map<String, XtreamClient> _clients = {};

  // ----------------------------------------------------------- Navigation
  AppView view = AppView.live;
  String? currentSourceId;
  String? currentListId;
  final Map<Section, String?> selectedCategory = {};
  String search = '';

  MediaItem? openSeries;
  Map<int, List<MediaItem>>? seriesEpisodes;
  int? seriesSeason;
  bool seriesLoading = false;
  String? seriesError;

  // --------------------------------------------------------------- Player
  late Player player;
  late VideoController video;
  MediaItem? current;
  String? currentSeriesName;
  bool buffering = false;
  String? playerError;
  bool fullscreen = false;
  Duration? _pendingSeek;
  DateTime _lastProgressSave = DateTime.fromMillisecondsSinceEpoch(0);

  Source? get currentSource {
    for (final s in sources) {
      if (s.id == currentSourceId) return s;
    }
    return null;
  }

  Source? sourceById(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  UserList? get currentList {
    for (final l in lists) {
      if (l.id == currentListId) return l;
    }
    return null;
  }

  UserList get favorites => lists.firstWhere((l) => l.isFavorites);

  // ------------------------------------------------------------ Kataloge
  String _k(String sourceId, Section s) => '$sourceId/${s.name}';

  LoadState sectionState(String sourceId, Section s) =>
      _sectionState[_k(sourceId, s)] ?? LoadState.idle;

  String? sectionError(String sourceId, Section s) => _sectionError[_k(sourceId, s)];

  Catalog catalog(String sourceId, Section s) =>
      _catalogs[sourceId]?[s] ?? Catalog.empty;

  Future<void> loadSection(Source source, Section section, {bool force = false}) async {
    final key = _k(source.id, section);
    final st = _sectionState[key];
    if (!force && (st == LoadState.loading || st == LoadState.ready)) return;
    _sectionState[key] = LoadState.loading;
    final status = this.status.putIfAbsent(source.id, SourceStatus.new);
    if (section == Section.live) {
      status.state = LoadState.loading;
      status.error = null;
    }
    notifyListeners();
    try {
      if (source.type == SourceType.xtream) {
        var client = _clients[source.id];
        if (client == null || force) {
          client = XtreamClient(source);
          status.account = await client.login();
          _clients[source.id] = client;
        }
        final cat = await client.catalog(section);
        _catalogs.putIfAbsent(source.id, () => {})[section] = cat;
        _sectionState[key] = LoadState.ready;
      } else {
        // M3U: eine Datei enthält alle Bereiche.
        for (final s in Section.values) {
          _sectionState[_k(source.id, s)] = LoadState.loading;
        }
        final all = await loadM3u(source);
        _catalogs[source.id] = all;
        for (final s in Section.values) {
          _sectionState[_k(source.id, s)] = LoadState.ready;
        }
      }
      _sectionError.remove(key);
      if (status.state != LoadState.error) status.state = LoadState.ready;
      _seedDemo();
    } catch (e) {
      final msg = friendlyError(e);
      if (source.type == SourceType.xtream) {
        _sectionState[key] = LoadState.error;
        _sectionError[key] = msg;
      } else {
        for (final s in Section.values) {
          _sectionState[_k(source.id, s)] = LoadState.error;
          _sectionError[_k(source.id, s)] = msg;
        }
      }
      if (section == Section.live || source.type != SourceType.xtream) {
        status.state = LoadState.error;
        status.error = msg;
      }
    }
    notifyListeners();
  }

  void reloadSource(Source source) {
    _clients.remove(source.id);
    _catalogs.remove(source.id);
    _sectionState.removeWhere((k, _) => k.startsWith('${source.id}/'));
    _sectionError.removeWhere((k, _) => k.startsWith('${source.id}/'));
    loadSection(source, Section.live, force: true);
    final sec = sectionForView;
    if (sec != null && sec != Section.live && source.type == SourceType.xtream) {
      loadSection(source, sec, force: true);
    }
  }

  Section? get sectionForView => switch (view) {
        AppView.live => Section.live,
        AppView.movie => Section.movie,
        AppView.series => Section.series,
        _ => null,
      };

  /// Gefilterte Einträge des aktuellen Bereichs (Quelle + Kategorie).
  List<MediaItem> visibleItems(Section section) {
    final src = currentSource;
    if (src == null) return const [];
    final all = catalog(src.id, section).items;
    final cat = selectedCategory[section];
    if (cat == null) return all;
    if (cat == '__fav__') {
      return favorites.items.where((i) => i.section == section && i.sourceId == src.id).toList();
    }
    if (cat == '__recent__') {
      return recent.where((i) => i.section == section && sourceById(i.sourceId) != null).toList();
    }
    return all.where((i) => i.categoryId == cat).toList();
  }

  /// Kategorien mit Anzahl, in Server-Reihenfolge.
  List<(MediaCategory, int)> categoriesWithCount(Section section) {
    final src = currentSource;
    if (src == null) return const [];
    final c = catalog(src.id, section);
    final counts = <String, int>{};
    for (final i in c.items) {
      counts[i.categoryId] = (counts[i.categoryId] ?? 0) + 1;
    }
    final out = <(MediaCategory, int)>[];
    final known = <String>{};
    for (final cat in c.categories) {
      known.add(cat.id);
      final n = counts[cat.id] ?? 0;
      if (n > 0) out.add((cat, n));
    }
    for (final e in counts.entries) {
      if (!known.contains(e.key)) {
        final label = (e.key.isEmpty || e.key == 'null') ? 'Ohne Kategorie' : e.key;
        out.add((MediaCategory(e.key, label), e.value));
      }
    }
    return out;
  }

  String categoryName(MediaItem item) {
    final c = _catalogs[item.sourceId]?[item.section]?.categories;
    if (c != null) {
      for (final cat in c) {
        if (cat.id == item.categoryId) return cat.name;
      }
    }
    return item.categoryId;
  }

  // ----------------------------------------------------------- Navigation
  void showView(AppView v, {String? listId}) {
    view = v;
    if (listId != null) currentListId = listId;
    if (v != AppView.search) search = '';
    if (v != AppView.series) closeSeries();
    final sec = sectionForView;
    final src = currentSource;
    if (sec != null && src != null) loadSection(src, sec);
    notifyListeners();
  }

  void selectSource(String id) {
    currentSourceId = id;
    _storage.lastSourceId = id;
    selectedCategory.clear();
    closeSeries();
    if (view != AppView.movie && view != AppView.series) view = AppView.live;
    final src = currentSource!;
    loadSection(src, sectionForView ?? Section.live);
    notifyListeners();
  }

  void selectCategory(Section s, String? id) {
    selectedCategory[s] = id;
    notifyListeners();
  }

  void setSearch(String q) {
    search = q;
    if (q.trim().isNotEmpty) {
      if (view != AppView.search) {
        view = AppView.search;
        ensureAllLoaded();
      }
    } else if (view == AppView.search) {
      view = AppView.live;
    }
    notifyListeners();
  }

  void ensureAllLoaded() {
    for (final s in sources) {
      for (final sec in Section.values) {
        loadSection(s, sec);
      }
    }
  }

  /// Ergebnisse der globalen Suche, gruppiert nach Bereich.
  Map<Section, List<MediaItem>> searchResults({int limit = 200}) => searchFor(search, limit: limit);

  Map<Section, List<MediaItem>> searchFor(String query, {int limit = 200}) {
    final q = query.trim().toLowerCase();
    final out = <Section, List<MediaItem>>{for (final s in Section.values) s: []};
    if (q.isEmpty) return out;
    for (final src in sources) {
      for (final sec in Section.values) {
        final list = out[sec]!;
        if (list.length >= limit) continue;
        for (final i in catalog(src.id, sec).items) {
          if (i.name.toLowerCase().contains(q)) {
            list.add(i);
            if (list.length >= limit) break;
          }
        }
      }
    }
    return out;
  }

  bool get anyLoading => _sectionState.values.any((s) => s == LoadState.loading);

  // -------------------------------------------------------------- Serien
  Future<void> openSeriesDetail(MediaItem series) async {
    openSeries = series;
    seriesEpisodes = null;
    seriesSeason = null;
    seriesError = null;
    seriesLoading = true;
    notifyListeners();
    try {
      final src = sourceById(series.sourceId);
      if (src == null) throw const AppException('Quelle nicht mehr vorhanden.');
      var client = _clients[src.id];
      if (client == null) {
        client = XtreamClient(src);
        await client.login();
        _clients[src.id] = client;
      }
      final eps = await client.episodes(series);
      if (openSeries?.key != series.key) return;
      seriesEpisodes = eps;
      final resume = resumeEpisode(series);
      seriesSeason = resume != null
          ? _seasonOf(resume.item)
          : (eps.keys.isNotEmpty ? eps.keys.first : null);
    } catch (e) {
      seriesError = friendlyError(e);
    }
    seriesLoading = false;
    notifyListeners();
  }

  int? _seasonOf(MediaItem ep) {
    final m = RegExp(r'^S(\d+)').firstMatch(ep.meta ?? '');
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  void selectSeason(int s) {
    seriesSeason = s;
    notifyListeners();
  }

  void closeSeries() {
    openSeries = null;
    seriesEpisodes = null;
    seriesSeason = null;
    seriesError = null;
    seriesLoading = false;
  }

  /// Zuletzt angefangene Episode einer Serie.
  Progress? resumeEpisode(MediaItem series) {
    Progress? best;
    for (final p in progress.values) {
      if (p.item.seriesId == series.seriesId && p.item.sourceId == series.sourceId) {
        if (best == null || p.updated.isAfter(best.updated)) best = p;
      }
    }
    return best;
  }

  List<Progress> get resumeList {
    final l = progress.values.where((p) => p.fraction < 0.95).toList()
      ..sort((a, b) => b.updated.compareTo(a.updated));
    return l;
  }

  void removeProgress(MediaItem item) {
    progress.remove(item.key);
    _saveProgressSoon(force: true);
    notifyListeners();
  }

  // -------------------------------------------------------------- Player
  /// Nur Netzwerk-Protokolle abspielen. Verhindert, dass eine manipulierte
  /// Playlist lokale Dateien oder Spezial-Protokolle von libmpv öffnet.
  static const _allowedSchemes = {'http', 'https', 'rtmp', 'rtmps', 'rtsp', 'rtp', 'udp', 'mms', 'mmsh'};

  static bool isPlayableUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null && _allowedSchemes.contains(uri.scheme.toLowerCase()) && uri.host.isNotEmpty;
  }

  Future<void> play(MediaItem item, {String? seriesName}) async {
    if (item.url == null) return;
    if (!isPlayableUrl(item.url!)) {
      current = item;
      playerError = 'Diese Stream-Adresse wird aus Sicherheitsgründen nicht abgespielt.';
      notifyListeners();
      return;
    }
    _errorCheck?.cancel();
    _lastPos = Duration.zero;
    current = item;
    currentSeriesName = seriesName ?? (item.section == Section.series ? openSeries?.name : null);
    playerError = null;
    buffering = true; // sofort „lädt“ zeigen, bis der Player sich meldet
    _pendingSeek = null;
    if (!item.isLive) {
      final p = progress[item.key];
      if (p != null && p.fraction < 0.95 && p.position.inSeconds > 10) {
        _pendingSeek = p.position;
      }
    }
    _storage.lastItem = item;
    if (item.isLive) _remember(item);
    notifyListeners();
    final headers = <String, String>{'User-Agent': userAgent, ...?item.headers};
    await player.open(Media(item.url!, httpHeaders: headers));
  }

  // --------------------------------------------------- Zuletzt gesehen
  late List<MediaItem> recent;
  static const _recentMax = 15;

  void _remember(MediaItem item) {
    recent.removeWhere((e) => e.key == item.key);
    recent.insert(0, item);
    if (recent.length > _recentMax) recent.removeRange(_recentMax, recent.length);
    _storage.saveRecent(recent);
  }

  /// Zum vorher gesehenen Sender springen (wie „Zurück“ auf der Fernbedienung).
  void playPrevious() {
    for (final r in recent.skip(1)) {
      if (r.key != current?.key && sourceById(r.sourceId) != null) {
        play(r);
        return;
      }
    }
  }

  void clearRecent() {
    recent.clear();
    _storage.saveRecent(recent);
    notifyListeners();
  }

  // ------------------------------------------------ Tonspur / Untertitel
  List<AudioTrack> get audioTracks =>
      player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
  List<SubtitleTrack> get subtitleTracks =>
      player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();

  bool get hasTrackChoice => audioTracks.length > 1 || subtitleTracks.isNotEmpty;

  void selectAudio(AudioTrack t) {
    player.setAudioTrack(t);
    final lang = t.language;
    if (lang != null && lang.isNotEmpty) {
      _storage.audioLang = lang;
      final native = player.platform;
      if (native is NativePlayer) native.setProperty('alang', lang).catchError((_) {});
    }
    notifyListeners();
  }

  void selectSubtitle(SubtitleTrack t) {
    player.setSubtitleTrack(t);
    final native = player.platform;
    if (t.id == 'no') {
      _storage.subLang = '';
      if (native is NativePlayer) native.setProperty('slang', '').catchError((_) {});
    } else if ((t.language ?? '').isNotEmpty) {
      _storage.subLang = t.language;
      if (native is NativePlayer) native.setProperty('slang', t.language!).catchError((_) {});
    }
    notifyListeners();
  }

  void togglePlay() {
    if (current == null) return;
    player.playOrPause();
  }

  /// Ansichten mit eingebautem Player (dort läuft die Wiedergabe nach dem Vollbild weiter).
  bool get viewHasPlayer => view == AppView.live || view == AppView.list || view == AppView.search;

  Future<void> stop() async {
    final cur = current;
    if (cur != null && !cur.isLive) {
      // Position sichern, damit „Weiterschauen“ an der richtigen Stelle startet.
      final pos = player.state.position;
      final dur = player.state.duration;
      if (dur > Duration.zero && pos.inSeconds >= 10) {
        progress[cur.key] = Progress(
          item: cur,
          position: pos,
          duration: dur,
          updated: DateTime.now(),
          seriesName: currentSeriesName,
        );
      }
      _saveProgressSoon(force: true);
    }
    // Erst die Anzeige schließen: Bei hängenden Streams kann das Stoppen dauern.
    _errorCheck?.cancel();
    current = null;
    buffering = false;
    playerError = null;
    notifyListeners();
    await player.stop();
  }

  late double volume;
  double _volumeBeforeMute = 80;

  void setVolume(double v) {
    volume = v.clamp(0, 100).toDouble();
    player.setVolume(volume);
    _storage.volume = volume;
    notifyListeners();
  }

  void toggleMute() {
    if (volume > 0) {
      _volumeBeforeMute = volume;
      setVolume(0);
    } else {
      setVolume(_volumeBeforeMute > 0 ? _volumeBeforeMute : 80);
    }
  }

  void setFullscreen(bool v) {
    fullscreen = v;
    notifyListeners();
  }

  /// Liste, in der mit ↑/↓ umgeschaltet wird.
  List<MediaItem> get zapList {
    final cur = current;
    if (cur == null) return const [];
    if (view == AppView.list) {
      return currentList?.items.where((i) => i.url != null).toList() ?? const [];
    }
    if (cur.isLive) {
      final visible = visibleItems(Section.live);
      if (visible.any((i) => i.key == cur.key)) return visible;
      return catalog(cur.sourceId, Section.live).items;
    }
    if (cur.section == Section.series && seriesEpisodes != null) {
      return seriesEpisodes!.values.expand((e) => e).toList();
    }
    return const [];
  }

  void zap(int delta) {
    final list = zapList;
    final cur = current;
    if (list.isEmpty || cur == null) return;
    var i = list.indexWhere((e) => e.key == cur.key);
    i = (i + delta) % list.length;
    if (i < 0) i += list.length;
    play(list[i]);
  }

  void _onDuration(Duration d) {
    final seek = _pendingSeek;
    if (seek != null && d > Duration.zero && seek < d) {
      _pendingSeek = null;
      player.seek(seek);
    }
  }

  Timer? _errorCheck;
  Duration _lastPos = Duration.zero;

  /// libmpv meldet auch Harmloses als Fehler (z. B. wenn es von der Hardware-
  /// auf die Software-Dekodierung wechselt). Als Fehler gilt es deshalb erst,
  /// wenn die Wiedergabe danach wirklich nicht vorankommt.
  void _onPlayerError() {
    final cur = current;
    if (cur == null || playerError != null || (_errorCheck?.isActive ?? false)) return;
    final before = player.state.position;
    _errorCheck = Timer(const Duration(milliseconds: 2500), () {
      if (current?.key != cur.key || player.state.position > before) return;
      buffering = false;
      playerError = 'Stream konnte nicht abgespielt werden – Sender offline oder gesperrt.';
      notifyListeners();
    });
  }

  void _onPosition(Duration pos) {
    // Läuft das Bild doch noch an, verschwindet die Meldung von selbst.
    if (playerError != null && pos > _lastPos && pos > Duration.zero) {
      playerError = null;
      notifyListeners();
    }
    _lastPos = pos;
    final cur = current;
    if (cur == null || cur.isLive) return;
    final dur = player.state.duration;
    if (dur <= Duration.zero || pos.inSeconds < 10) return;
    progress[cur.key] = Progress(
      item: cur,
      position: pos,
      duration: dur,
      updated: DateTime.now(),
      seriesName: currentSeriesName,
    );
    _saveProgressSoon();
  }

  void _saveProgressSoon({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastProgressSave).inSeconds < 10) return;
    _lastProgressSave = now;
    _storage.saveProgress(progress.values);
  }

  // -------------------------------------------------------------- Quellen
  String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Source newSource() => Source(id: _newId(), name: '', type: SourceType.xtream);

  void addSource(Source s) {
    sources.add(s);
    _storage.saveSources(sources);
    selectSource(s.id);
  }

  void updateSource(Source s) {
    final i = sources.indexWhere((e) => e.id == s.id);
    if (i < 0) return;
    sources[i] = s;
    _storage.saveSources(sources);
    reloadSource(s);
    notifyListeners();
  }

  /// Entfernt eine Quelle; gibt eine Funktion zum Rückgängigmachen zurück.
  VoidCallback removeSource(Source s) {
    final index = sources.indexWhere((e) => e.id == s.id);
    sources.removeAt(index);
    _catalogs.remove(s.id);
    _clients.remove(s.id);
    status.remove(s.id);
    if (currentSourceId == s.id) {
      currentSourceId = sources.isNotEmpty ? sources.first.id : null;
      selectedCategory.clear();
    }
    _storage.saveSources(sources);
    notifyListeners();
    return () {
      sources.insert(index.clamp(0, sources.length), s);
      _storage.saveSources(sources);
      currentSourceId ??= s.id;
      loadSection(s, Section.live, force: true);
      notifyListeners();
    };
  }

  /// Prüft eine Quelle, ohne sie zu speichern. Gibt eine Zusammenfassung zurück.
  Future<String> testSource(Source s) async {
    if (s.type == SourceType.xtream) {
      final c = XtreamClient(s);
      final acc = await c.login();
      final live = await c.catalog(Section.live);
      final exp = acc.expires;
      return 'Verbunden · ${_fmtNum(live.items.length)} Sender'
          '${exp != null ? ' · gültig bis ${exp.day}.${exp.month}.${exp.year}' : ''}';
    }
    final all = await loadM3u(s);
    final n = all.values.fold<int>(0, (a, c) => a + c.items.length);
    return 'Playlist gelesen · ${_fmtNum(n)} Einträge';
  }

  // --------------------------------------------- Bild-in-Bild, Hintergrund
  late bool pipEnabled;

  /// Läuft die App gerade als kleines Bild-in-Bild-Fenster?
  bool pip = false;

  void setPipEnabled(bool v) {
    pipEnabled = v;
    _storage.pipEnabled = v;
    notifyListeners();
  }

  void setPip(bool v) {
    pip = v;
    notifyListeners();
  }

  MediaItem? _suspended;

  /// App ist nicht mehr sichtbar. Live-Streams werden beendet, damit sie nicht
  /// unbemerkt Daten verbrauchen und den Zugang belegen; Filme pausieren.
  Future<void> suspend() async {
    final cur = current;
    if (cur == null) return;
    if (cur.isLive) {
      _suspended = cur;
      await player.stop();
    } else {
      await player.pause();
      _saveProgressSoon(force: true);
    }
  }

  /// App ist wieder sichtbar: unterbrochenen Sender fortsetzen.
  void wake() {
    final s = _suspended;
    _suspended = null;
    if (s != null && current?.key == s.key) play(s);
  }

  // ------------------------------------------------- Sicherung übertragen
  /// Alles, was auf ein anderes Gerät mitkommen soll.
  Future<Map<String, dynamic>> exportData() async {
    final playlists = <String, String>{};
    for (final s in sources) {
      if (s.type != SourceType.m3uFile) continue;
      try {
        playlists[s.id] = base64Encode(await File(s.path).readAsBytes());
      } catch (_) {
        // Datei nicht mehr da: Quelle trotzdem mitnehmen.
      }
    }
    return {
      'version': 1,
      'created': DateTime.now().toIso8601String(),
      'sources': [for (final s in sources) s.toJson()],
      'playlists': playlists,
      'lists': [for (final l in lists) l.toJson()],
      'progress': [for (final p in progress.values) p.toJson()],
      'recent': [for (final r in recent) r.toJson()],
      if (_storage.audioLang != null) 'audioLang': _storage.audioLang,
      if (_storage.subLang != null) 'subLang': _storage.subLang,
    };
  }

  static bool _sameAccess(Source a, Source b) =>
      a.type == b.type &&
      switch (a.type) {
        SourceType.xtream => a.user == b.user &&
            XtreamClient.normalizeServer(a.server) == XtreamClient.normalizeServer(b.server),
        SourceType.m3uUrl => a.url == b.url,
        SourceType.m3uFile => false,
      };

  /// Fügt eine Sicherung zu den vorhandenen Daten hinzu, ohne etwas zu löschen.
  Future<String> importData(Map<String, dynamic> d) async {
    List<Map<String, dynamic>> maps(String key) => [
          for (final e in (d[key] as List? ?? const []))
            if (e is Map) Map<String, dynamic>.from(e),
        ];
    final playlists = d['playlists'] as Map? ?? const {};

    // Alles zuerst einlesen: Ist die Datei fehlerhaft, bleibt der Bestand unberührt.
    final inSources = maps('sources').map(Source.fromJson).toList();
    final inLists = maps('lists').map(UserList.fromJson).toList();
    final inProgress = maps('progress').map(Progress.fromJson).toList();
    final inRecent = maps('recent').map(MediaItem.fromJson).toList();

    final ids = <String, String>{};
    final changed = <Source>[];
    for (final s in inSources) {
      if (s.type == SourceType.m3uFile && playlists[s.id] is String) {
        s.path = await storePlaylist(s.id, base64Decode(playlists[s.id] as String));
      }
      final byId = sources.indexWhere((e) => e.id == s.id);
      final same = sources.indexWhere((e) => _sameAccess(e, s));
      if (byId >= 0) {
        sources[byId] = s;
        changed.add(s);
      } else if (same >= 0) {
        ids[s.id] = sources[same].id; // gleicher Zugang ist schon eingerichtet
      } else {
        sources.add(s);
        changed.add(s);
      }
    }
    MediaItem map(MediaItem i) => ids.containsKey(i.sourceId) ? i.withSource(ids[i.sourceId]!) : i;

    var added = 0;
    for (final l in inLists) {
      var target = lists.indexWhere((e) => e.id == l.id);
      if (target < 0) target = lists.indexWhere((e) => !e.isFavorites && e.name == l.name);
      if (target < 0) {
        lists.add(UserList(id: l.id, name: l.name, color: l.color));
        target = lists.length - 1;
      }
      for (final i in l.items.map(map)) {
        if (!lists[target].contains(i)) {
          lists[target].items.add(i);
          added++;
        }
      }
    }
    for (final p in inProgress) {
      final item = map(p.item);
      final old = progress[item.key];
      if (old == null || p.updated.isAfter(old.updated)) {
        progress[item.key] = Progress(
          item: item,
          position: p.position,
          duration: p.duration,
          updated: p.updated,
          seriesName: p.seriesName,
        );
      }
    }
    for (final r in inRecent.map(map)) {
      if (recent.length < _recentMax && recent.every((e) => e.key != r.key)) recent.add(r);
    }
    if (d['audioLang'] is String) _storage.audioLang ??= d['audioLang'] as String;
    if (d['subLang'] is String) _storage.subLang ??= d['subLang'] as String;

    await _storage.saveSources(sources);
    await _storage.saveLists(lists);
    await _storage.saveProgress(progress.values);
    await _storage.saveRecent(recent);

    if (currentSourceId == null && sources.isNotEmpty) {
      currentSourceId = sources.first.id;
      _storage.lastSourceId = currentSourceId;
    }
    for (final s in changed) {
      reloadSource(s);
    }
    notifyListeners();
    return '${changed.length} ${changed.length == 1 ? 'Quelle' : 'Quellen'} und '
        '$added ${added == 1 ? 'Listeneintrag' : 'Listeneinträge'} übernommen';
  }

  // -------------------------------------------------------------- Listen
  bool isFavorite(MediaItem item) => favorites.contains(item);

  /// Schaltet Favorit um; gibt true zurück, wenn jetzt Favorit.
  bool toggleFavorite(MediaItem item) => toggleInList(favorites, item);

  bool toggleInList(UserList list, MediaItem item) {
    final i = list.items.indexWhere((e) => e.key == item.key);
    final added = i < 0;
    if (added) {
      list.items.add(item);
    } else {
      list.items.removeAt(i);
    }
    _storage.saveLists(lists);
    notifyListeners();
    return added;
  }

  UserList createList(String name, int color) {
    final l = UserList(id: _newId(), name: name, color: color);
    lists.add(l);
    _storage.saveLists(lists);
    notifyListeners();
    return l;
  }

  void renameList(UserList l, String name, int color) {
    l.name = name;
    l.color = color;
    _storage.saveLists(lists);
    notifyListeners();
  }

  VoidCallback deleteList(UserList l) {
    final index = lists.indexOf(l);
    lists.remove(l);
    if (currentListId == l.id && view == AppView.list) view = AppView.live;
    _storage.saveLists(lists);
    notifyListeners();
    return () {
      lists.insert(index.clamp(0, lists.length), l);
      _storage.saveLists(lists);
      notifyListeners();
    };
  }

  void moveInList(UserList l, int from, int to) {
    if (to > from) to -= 1;
    final item = l.items.removeAt(from);
    l.items.insert(to, item);
    _storage.saveLists(lists);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _playerSubs) {
      s.cancel();
    }
    player.dispose();
    super.dispose();
  }
}

String _fmtNum(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

String fmtNum(int n) => _fmtNum(n);
