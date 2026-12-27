import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models.dart';
import '../../services/device.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../backup_dialogs.dart';
import '../live_view.dart' show SectionBody;
import '../sidebar.dart';
import '../source_dialog.dart';
import '../widgets.dart';
import 'mobile_player.dart';
import 'mobile_widgets.dart';

class MobileLivePage extends StatelessWidget {
  const MobileLivePage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final sel = st.selectedCategory[Section.live];
    return Column(children: [
      if (st.current != null)
        const MobilePlayerBox()
      else
        const SafeArea(bottom: false, child: MobileHeader(title: 'Live-TV')),
      const CategoryPills(section: Section.live),
      Expanded(
        child: SectionBody(
          section: Section.live,
          builder: (items) => items.isEmpty
              ? EmptyState(
                  icon: Icons.inbox_outlined,
                  title: sel == '__fav__' ? 'Noch keine Favoriten' : 'Keine Sender',
                  text: switch (sel) {
                    '__fav__' => 'Halte einen Sender gedrückt und wähle „Zu Favoriten“.',
                    '__recent__' => 'Hier erscheinen die Sender, die du zuletzt geschaut hast.',
                    _ => null,
                  },
                )
              : ScrollArea(
                  key: ValueKey('live_${st.currentSourceId}_$sel'),
                  builder: (ctrl) => ListView.builder(
                    controller: ctrl,
                    padding: EdgeInsets.zero,
                    itemCount: items.length,
                    itemExtent: MobileItemRow.height,
                    itemBuilder: (_, i) => MobileItemRow(item: items[i], showSource: sel == '__recent__'),
                  ),
                ),
        ),
      ),
    ]);
  }
}

class MobileVodPage extends StatelessWidget {
  const MobileVodPage({super.key, required this.section});
  final Section section;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: Stack(children: [
        Column(children: [
          MobileHeader(title: section.label),
          CategoryPills(section: section),
          Expanded(
            child: SectionBody(section: section, builder: (items) => _VodGrid(section: section, items: items)),
          ),
        ]),
        if (section == Section.series && st.openSeries != null)
          const Positioned.fill(child: MobileSeriesPage()),
      ]),
    );
  }
}

class _VodGrid extends StatelessWidget {
  const _VodGrid({required this.section, required this.items});
  final Section section;
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final sel = st.selectedCategory[section];
    if (items.isEmpty) {
      return EmptyState(
        icon: Icons.inbox_outlined,
        title: sel == '__fav__' ? 'Noch keine Favoriten' : 'Keine Einträge',
        text: sel == '__fav__' ? 'Halte ein Poster gedrückt und wähle „Zu Favoriten“.' : null,
      );
    }
    final resume = sel != null
        ? const <Progress>[]
        : st.resumeList
            .where((p) => p.item.sourceId == st.currentSourceId && p.item.section == section)
            .take(8)
            .toList();
    const h2 = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
    return ScrollArea(
      key: ValueKey('grid_${section.name}_${st.currentSourceId}_$sel'),
      builder: (ctrl) => CustomScrollView(controller: ctrl, slivers: [
        if (resume.isNotEmpty) ...[
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
            sliver: SliverToBoxAdapter(child: Text('Weiterschauen', style: h2)),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 168,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: resume.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => SizedBox(width: 196, child: MobileResumeCard(progress: resume[i])),
              ),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Text('${fmtNum(items.length)} ${section.label}', style: h2),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          sliver: SliverLayoutBuilder(builder: (_, c) {
            final cols = (c.crossAxisExtent / 130).round().clamp(3, 8);
            final w = (c.crossAxisExtent - 11 * (cols - 1)) / cols;
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 11,
                mainAxisSpacing: 14,
                mainAxisExtent: w * 1.5 + 54,
              ),
              itemCount: items.length,
              itemBuilder: (_, i) => _PosterTile(item: items[i]),
            );
          }),
        ),
      ]),
    );
  }
}

class _PosterTile extends StatelessWidget {
  const _PosterTile({required this.item});
  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final fav = AppScope.of(context).isFavorite(item);
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => openItem(context, item),
      onLongPress: () => showItemSheet(context, item),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          Poster(name: item.name, url: item.logo, radius: 11),
          if (fav)
            const Positioned(
              top: 6,
              right: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: C.overlay, shape: BoxShape.circle),
                child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.star_rounded, size: 14, color: C.star)),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (item.meta != null) TextSpan(text: '  ${item.meta}', style: const TextStyle(color: C.muted)),
            ]),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, height: 1.25),
          ),
        ),
      ]),
    );
  }
}

class MobileResumeCard extends StatelessWidget {
  const MobileResumeCard({super.key, required this.progress});
  final Progress progress;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.read(context);
    final item = progress.item;
    final left = progress.remaining.inMinutes;
    final sub = [
      if (progress.seriesName != null && item.meta != null) item.meta!,
      left < 1 ? 'fast fertig' : 'noch $left Min.',
    ].join(' · ');
    final art = item.logo != null && item.logo!.startsWith('http');
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => openItem(context, item, seriesName: progress.seriesName),
      onLongPress: () => showItemSheet(context, item, extra: [
        SheetRow(
          icon: Icons.delete_outline_rounded,
          label: 'Aus „Weiterschauen“ entfernen',
          onTap: () => st.removeProgress(item),
        ),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Color(0xFF2B3A55)),
              if (art)
                Image.network(item.logo!,
                    fit: BoxFit.cover, cacheWidth: 480, errorBuilder: (_, __, ___) => const SizedBox()),
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: C.overlay, shape: BoxShape.circle),
                  child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.play_arrow_rounded)),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                  value: progress.fraction,
                  minHeight: 4,
                  backgroundColor: C.overlay,
                  color: C.accent,
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Text(progress.seriesName ?? item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 1),
        Text(sub,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
      ]),
    );
  }
}

/// Serie mit Staffeln und Episoden.
class MobileSeriesPage extends StatelessWidget {
  const MobileSeriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final s = st.openSeries!;
    final eps = st.seriesEpisodes;
    final season = st.seriesSeason;
    final list = (eps != null && season != null) ? eps[season] ?? const <MediaItem>[] : const <MediaItem>[];
    final resume = st.resumeEpisode(s);
    final facts = [
      if (s.meta != null) s.meta!,
      st.categoryName(s),
      if (eps != null && eps.isNotEmpty) '${eps.length} ${eps.length == 1 ? 'Staffel' : 'Staffeln'}',
    ].where((e) => e.isNotEmpty).join(' · ');

    return ColoredBox(
      color: C.bg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 56,
          child: Row(children: [
            IconButton(
              tooltip: 'Zurück',
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () {
                st.closeSeries();
                st.showView(AppView.series);
              },
            ),
            const Spacer(),
            IconButton(
              tooltip: st.isFavorite(s) ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
              icon: Icon(st.isFavorite(s) ? Icons.star_rounded : Icons.star_outline_rounded, color: C.star),
              onPressed: () => st.toggleFavorite(s),
            ),
            IconButton(
              tooltip: 'Zu Liste hinzufügen',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () => showListSheet(context, s),
            ),
            const SizedBox(width: 6),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: SizedBox(
            height: 156,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 104, child: Poster(name: s.name, url: s.logo, radius: 12)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Flexible(
                    child: Text(s.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.15)),
                  ),
                  const SizedBox(height: 5),
                  Text(facts,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: C.muted)),
                  const Spacer(),
                  if (eps != null && eps.isNotEmpty)
                    PrimaryButton(
                      icon: Icons.play_arrow_rounded,
                      label: resume != null ? '${_short(resume.item.meta)} fortsetzen' : 'Abspielen',
                      onPressed: () => openItem(context, resume?.item ?? eps.values.first.first, seriesName: s.name),
                    ),
                ]),
              ),
            ]),
          ),
        ),
        if (st.seriesLoading) const Expanded(child: SkeletonList(rows: 7, rowHeight: 56)),
        if (st.seriesError != null)
          Expanded(child: ErrorPanel(message: st.seriesError!, onRetry: () => st.openSeriesDetail(s))),
        if (eps != null && eps.isEmpty)
          const Expanded(child: EmptyState(icon: Icons.inbox_outlined, title: 'Keine Episoden gefunden')),
        if (eps != null && eps.isNotEmpty) ...[
          if (eps.length > 1)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 16, right: 8),
                children: [
                  for (final n in eps.keys)
                    Pill(label: 'Staffel $n', selected: n == season, onTap: () => st.selectSeason(n)),
                ],
              ),
            ),
          Expanded(
            child: ScrollArea(
              key: ValueKey('eps_${s.key}_$season'),
              builder: (ctrl) => ListView.builder(
                controller: ctrl,
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                itemCount: list.length,
                itemBuilder: (_, i) => _EpisodeRow(
                  ep: list[i],
                  number: i + 1,
                  progress: st.progress[list[i].key],
                  current: resume?.item.key == list[i].key,
                  series: s.name,
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  /// „S02E04“ → „S2 E4“
  static String _short(String? meta) {
    final m = RegExp(r'^S(\d+)E(\d+)$').firstMatch(meta ?? '');
    return m == null ? (meta ?? '') : 'S${int.parse(m.group(1)!)} E${int.parse(m.group(2)!)}';
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.ep,
    required this.number,
    required this.progress,
    required this.current,
    required this.series,
  });
  final MediaItem ep;
  final int number;
  final Progress? progress;
  final bool current;
  final String series;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final watched = p != null && p.fraction >= 0.95;
    final n = RegExp(r'E(\d+)').firstMatch(ep.meta ?? '')?.group(1);
    final color = watched ? C.muted : C.text;
    return Material(
      color: current ? C.surfaceSel : Colors.transparent,
      child: InkWell(
        onTap: () => openItem(context, ep, seriesName: series),
        onLongPress: () => showItemSheet(context, ep),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          decoration: current ? const BoxDecoration(border: Border(left: BorderSide(color: C.accent, width: 3))) : null,
          padding: EdgeInsets.fromLTRB(current ? 13 : 16, 8, 20, 8),
          child: Row(children: [
            SizedBox(
              width: 34,
              child: Text('${n == null ? number : int.parse(n)}', style: const TextStyle(fontSize: 15, color: C.muted)),
            ),
            Expanded(
              child: Text(ep.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: color, fontWeight: current ? FontWeight.w600 : null)),
            ),
            if (p != null) ...[
              const SizedBox(width: 10),
              Text(watched ? 'gesehen' : 'noch ${p.remaining.inMinutes} Min.',
                  style: const TextStyle(fontSize: 13, color: C.muted)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Favoriten und eigene Listen.
class MobileListPage extends StatelessWidget {
  const MobileListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final l = st.currentList ?? st.favorites;
    return Column(children: [
      if (st.current != null)
        const MobilePlayerBox()
      else
        SafeArea(
          bottom: false,
          child: MobileHeader(title: 'Listen', actions: [
            IconButton(
              tooltip: 'Neue Liste',
              icon: const Icon(Icons.add_rounded, size: 27),
              onPressed: () => _create(context, st),
            ),
          ]),
        ),
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 16, right: 8),
          children: [
            for (final e in st.lists)
              Pill(
                label: e.name,
                selected: e.id == l.id,
                leading: e.isFavorites
                    ? const Icon(Icons.star_rounded, size: 17, color: C.star)
                    : Icon(Icons.circle, size: 10, color: Color(e.color)),
                onTap: () => st.showView(AppView.list, listId: e.id),
                onLongPress: e.isFavorites ? null : () => _edit(context, st, e),
              ),
            Pill(
              label: 'Neue Liste',
              leading: const Icon(Icons.add_rounded, size: 18, color: C.muted),
              onTap: () => _create(context, st),
            ),
          ],
        ),
      ),
      if (l.items.isEmpty)
        Expanded(
          child: EmptyState(
            icon: Icons.playlist_add_rounded,
            title: l.isFavorites ? 'Noch keine Favoriten' : 'Diese Liste ist leer',
            text: l.isFavorites
                ? 'Halte einen Sender, Film oder eine Serie gedrückt und wähle „Zu Favoriten“.'
                : 'Halte einen Eintrag gedrückt und wähle „Zu Liste hinzufügen“.',
          ),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
          child: Row(children: [
            Expanded(
              child: Text(
                '${l.items.length} ${l.items.length == 1 ? 'Eintrag' : 'Einträge'} · am Griff ziehen zum Sortieren',
                style: const TextStyle(fontSize: 13, color: C.muted),
              ),
            ),
            if (l.isFavorites)
              const SizedBox(height: 40)
            else
              IconButton(
                tooltip: 'Liste bearbeiten',
                icon: const Icon(Icons.more_vert_rounded, color: C.muted),
                onPressed: () => _edit(context, st, l),
              ),
          ]),
        ),
        Expanded(
          child: ReorderableListView.builder(
            key: PageStorageKey('list_${l.id}'),
            padding: EdgeInsets.zero,
            buildDefaultDragHandles: false,
            itemCount: l.items.length,
            onReorder: (a, b) => st.moveInList(l, a, b),
            itemBuilder: (_, i) => MobileItemRow(
              key: ValueKey(l.items[i].key),
              item: l.items[i],
              showSource: true,
              trailing: ReorderableDragStartListener(
                index: i,
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.drag_handle_rounded, color: C.muted, semanticLabel: 'Verschieben'),
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  Future<void> _create(BuildContext context, AppState st) async {
    final l = await showListDialog(context);
    if (l != null) st.showView(AppView.list, listId: l.id);
  }

  void _edit(BuildContext context, AppState st, UserList l) => showSheet(context, [
        SheetTitle(l.name),
        SheetRow(
          icon: Icons.edit_outlined,
          label: 'Name und Farbe ändern',
          onTap: () => showListDialog(context, existing: l),
        ),
        SheetRow(
          icon: Icons.delete_outline_rounded,
          label: 'Liste löschen',
          onTap: () {
            final undo = st.deleteList(l);
            st.showView(AppView.list, listId: UserList.favoritesId);
            showUndo(context, 'Liste „${l.name}“ gelöscht', undo);
          },
        ),
      ]);
}

class MobileResumePage extends StatelessWidget {
  const MobileResumePage({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final list = st.resumeList;
    return SafeArea(
      bottom: false,
      child: Column(children: [
        MobileHeader(title: 'Weiterschauen', search: false, onBack: () => st.showView(AppView.more)),
        Expanded(
          child: list.isEmpty
              ? const EmptyState(
                  icon: Icons.history_rounded,
                  title: 'Noch nichts angefangen',
                  text: 'Filme und Episoden, die du nicht zu Ende schaust, erscheinen hier mit der Stelle, an der du aufgehört hast.',
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 230,
                    mainAxisExtent: 164,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) => MobileResumeCard(progress: list[i]),
                ),
        ),
      ]),
    );
  }
}

/// Quellen, Bild-in-Bild und Übertragen.
class MobileMorePage extends StatelessWidget {
  const MobileMorePage({super.key});

  void _pickOutput(BuildContext context, AppState st) => showSheet(context, [
        const SheetTitle('Videoausgabe'),
        for (final v in VideoOutput.values)
          SheetRow(
            icon: switch (v) {
              VideoOutput.standard => Icons.auto_awesome_outlined,
              VideoOutput.direct => Icons.memory_rounded,
              VideoOutput.software => Icons.code_rounded,
            },
            label: '${v.label} – ${v.hint}',
            checked: v == st.videoOutput,
            onTap: () => st.setVideoOutput(v),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final n = st.resumeList.length;
    return SafeArea(
      bottom: false,
      child: Column(children: [
        const MobileHeader(title: 'Mehr', search: false),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            _Row(
              icon: Icons.history_rounded,
              title: 'Weiterschauen',
              sub: n == 0 ? 'Noch nichts angefangen' : '$n ${n == 1 ? 'Titel' : 'Titel'}',
              trailing: const Icon(Icons.chevron_right_rounded, color: C.faint),
              onTap: () => st.showView(AppView.resume),
            ),
            const _Label('Quellen'),
            for (final s in st.sources) _SourceRow(source: s),
            _Row(
              icon: Icons.add_rounded,
              title: 'Quelle hinzufügen',
              onTap: () => showSourceDialog(context),
            ),
            const _Label('Wiedergabe'),
            _Row(
              icon: Icons.picture_in_picture_alt_rounded,
              title: 'Bild-in-Bild',
              sub: 'Läuft klein weiter, wenn du die App verlässt',
              trailing: Switch(value: st.pipEnabled, onChanged: st.setPipEnabled),
              onTap: () => st.setPipEnabled(!st.pipEnabled),
            ),
            if (isAndroid)
              _Row(
                icon: Icons.tv_rounded,
                title: 'Videoausgabe',
                sub: '${st.videoOutput.label} · bei schwarzem Bild umstellen',
                onTap: () => _pickOutput(context, st),
              ),
            const _Label('Übertragen'),
            _Row(
              icon: Icons.file_upload_outlined,
              title: 'Exportieren',
              sub: 'Quellen, Favoriten und Listen als Datei',
              onTap: () => startExport(context),
            ),
            _Row(
              icon: Icons.file_download_outlined,
              title: 'Importieren',
              sub: 'Datei vom Mac, PC oder Handy einlesen',
              onTap: () => startImport(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              child: Text('noAd IPTV Player ${st.appVersion}', style: const TextStyle(fontSize: 13, color: C.faint)),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted)),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.sub,
    this.trailing,
    this.iconColor = C.text2,
    this.onTap,
    this.onLongPress,
  });
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final Color iconColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: [
              Icon(icon, size: 23, color: iconColor),
              const SizedBox(width: 15),
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  if (sub != null) ...[
                    const SizedBox(height: 2),
                    Text(sub!, style: const TextStyle(fontSize: 13, color: C.muted)),
                  ],
                ]),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ]),
          ),
        ),
      );
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source});
  final Source source;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final s = st.status[source.id];
    final exp = s?.account?.expires;
    String two(int n) => n.toString().padLeft(2, '0');
    final (color, sub) = switch (s?.state) {
      LoadState.loading => (C.warn, 'Wird geladen…'),
      LoadState.error => (C.live, s!.error ?? 'Fehler'),
      LoadState.ready => (
          C.ok,
          exp != null
              ? 'Gültig bis ${two(exp.day)}.${two(exp.month)}.${exp.year}'
              : '${fmtNum(st.catalog(source.id, Section.live).items.length)} Sender',
        ),
      _ => (C.faint, ''),
    };
    return _Row(
      icon: Icons.dns_outlined,
      iconColor: color,
      title: source.name,
      sub: sub.isEmpty ? null : sub,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        TypeBadge(source.typeLabel),
        const SizedBox(width: 4),
        const Icon(Icons.more_vert_rounded, color: C.faint),
      ]),
      onTap: () => _menu(context, st),
      onLongPress: () => _menu(context, st),
    );
  }

  void _menu(BuildContext context, AppState st) => showSheet(context, [
        SheetTitle(source.name),
        SheetRow(icon: Icons.live_tv_rounded, label: 'Sender anzeigen', onTap: () => st.selectSource(source.id)),
        SheetRow(icon: Icons.refresh_rounded, label: 'Aktualisieren', onTap: () => st.reloadSource(source)),
        SheetRow(
          icon: Icons.edit_outlined,
          label: 'Bearbeiten',
          onTap: () => showSourceDialog(context, existing: source),
        ),
        SheetRow(
          icon: Icons.delete_outline_rounded,
          label: 'Entfernen',
          onTap: () {
            final undo = st.removeSource(source);
            showUndo(context, 'Quelle „${source.name}“ entfernt', undo);
          },
        ),
      ]);
}

/// Erster Start: importieren oder neu eintragen.
class MobileStartPage extends StatelessWidget {
  const MobileStartPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Align(alignment: Alignment.centerLeft, child: AppLogo(size: 52)),
              const SizedBox(height: 18),
              const Text('Willkommen bei noAd',
                  style: TextStyle(fontSize: 29, fontWeight: FontWeight.w700, letterSpacing: -0.6)),
              const SizedBox(height: 8),
              const Text('Füge deine erste Quelle hinzu oder übernimm alles vom Mac oder PC.',
                  style: TextStyle(fontSize: 15, height: 1.5, color: C.muted)),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () => startImport(context),
                  icon: const Icon(Icons.file_download_outlined, color: C.accent),
                  label: const Text('Aus Datei importieren', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: C.text,
                    backgroundColor: const Color(0xFF13231F),
                    side: const BorderSide(color: C.accent),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Row(children: [
                  Expanded(child: Divider(color: C.border)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('oder neu eintragen', style: TextStyle(fontSize: 13, color: C.muted)),
                  ),
                  Expanded(child: Divider(color: C.border)),
                ]),
              ),
              const SourceDialog(embedded: true),
            ]),
          ),
        ),
      );
}

/// Hinweis auf eine neue Version.
class MobileUpdateBar extends StatelessWidget {
  const MobileUpdateBar({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final u = st.update!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      color: const Color(0xFF12231E),
      child: Row(children: [
        Expanded(child: Text('Version ${u.version} ist da', style: const TextStyle(fontSize: 14))),
        TextButton(
          onPressed: () => launchUrl(Uri.parse(u.downloadUrl), mode: LaunchMode.externalApplication),
          child: const Text('Herunterladen', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        IconButton(
          tooltip: 'Ausblenden',
          onPressed: st.dismissUpdate,
          icon: const Icon(Icons.close_rounded, size: 20, color: C.muted),
        ),
      ]),
    );
  }
}
