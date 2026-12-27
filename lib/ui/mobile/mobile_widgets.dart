import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../player.dart';
import '../sidebar.dart';
import '../widgets.dart';
import 'mobile_search.dart';

/// Was beim Antippen passiert: Sender läuft oben im Player, Filme im Vollbild,
/// Serien öffnen ihre Episoden.
void openItem(BuildContext context, MediaItem item, {String? seriesName}) {
  final st = AppScope.read(context);
  if (item.isSeries) {
    st.showView(AppView.series);
    st.openSeriesDetail(item);
    return;
  }
  if (item.isLive) {
    if (st.current?.key == item.key && st.playerError == null) {
      enterFullscreen(st);
    } else {
      st.play(item);
    }
    return;
  }
  st.play(item, seriesName: seriesName);
  enterFullscreen(st);
}

class MobileHeader extends StatelessWidget {
  const MobileHeader({super.key, required this.title, this.actions = const [], this.onBack, this.search = true});
  final String title;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final bool search;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        child: Row(children: [
          if (onBack != null)
            IconButton(tooltip: 'Zurück', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded))
          else
            const SizedBox(width: 16),
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
          ),
          if (search) const SearchButton(),
          ...actions,
          const SizedBox(width: 6),
        ]),
      );
}

class SearchButton extends StatelessWidget {
  const SearchButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Suchen',
        icon: const Icon(Icons.search_rounded),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const MobileSearchPage()),
        ),
      );
}

class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.selected = false,
    this.leading,
    this.trailing,
    required this.onTap,
    this.onLongPress,
  });
  final String label;
  final bool selected;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Center(
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: selected ? const Color(0xFF13231F) : Colors.transparent,
              shape: StadiumBorder(side: BorderSide(color: selected ? C.accent : C.border2)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 7)],
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: selected ? C.text : C.text2,
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                          )),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 4), trailing!],
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

const _star = Icon(Icons.star_rounded, size: 17, color: C.star);

/// Wischbare Leiste: Quelle, Alle, Favoriten, Zuletzt und die Kategorien.
class CategoryPills extends StatelessWidget {
  const CategoryPills({super.key, required this.section});
  final Section section;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final src = st.currentSource;
    if (src == null) return const SizedBox();
    final ready = st.sectionState(src.id, section) == LoadState.ready;
    final cats = ready ? st.categoriesWithCount(section) : const <(MediaCategory, int)>[];
    final sel = st.selectedCategory[section];
    void pick(String? id) => st.selectCategory(section, id);

    final fixed = <Widget>[
      if (st.sources.length > 1)
        Pill(
          label: src.name,
          trailing: const Icon(Icons.expand_more_rounded, size: 18, color: C.muted),
          onTap: () => _pickSource(context, st),
        ),
      if (cats.length > 4)
        Pill(
          label: 'Kategorien',
          leading: const Icon(Icons.segment_rounded, size: 18, color: C.muted),
          onTap: () => _pickCategory(context, st, cats),
        ),
      Pill(label: 'Alle', selected: sel == null, onTap: () => pick(null)),
      Pill(label: 'Favoriten', leading: _star, selected: sel == '__fav__', onTap: () => pick('__fav__')),
      if (section == Section.live)
        Pill(label: 'Zuletzt', selected: sel == '__recent__', onTap: () => pick('__recent__')),
    ];
    return SizedBox(
      height: 56,
      child: ListView.builder(
        key: PageStorageKey('pills_${section.name}_${src.id}'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: 16, right: 8),
        itemCount: fixed.length + cats.length,
        itemBuilder: (_, i) {
          if (i < fixed.length) return fixed[i];
          final (c, _) = cats[i - fixed.length];
          return Pill(label: c.name, selected: sel == c.id, onTap: () => pick(c.id));
        },
      ),
    );
  }

  void _pickSource(BuildContext context, AppState st) => showSheet(context, [
        const SheetTitle('Quelle wählen'),
        for (final s in st.sources)
          SheetRow(
            icon: Icons.dns_outlined,
            label: s.name,
            checked: s.id == st.currentSourceId,
            onTap: () => st.selectSource(s.id),
          ),
      ]);

  void _pickCategory(BuildContext context, AppState st, List<(MediaCategory, int)> cats) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (ctx, ctrl) => ListView.builder(
            controller: ctrl,
            padding: EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(ctx).bottom),
            itemCount: cats.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) return const SheetTitle('Kategorien');
              final (c, n) = cats[i - 1];
              return SheetRow(
                label: c.name,
                trailing: fmtNum(n),
                checked: st.selectedCategory[section] == c.id,
                onTap: () => st.selectCategory(section, c.id),
              );
            },
          ),
        ),
      );
}

// --------------------------------------------------------- Auswahl von unten
Future<void> showSheet(BuildContext context, List<Widget> children) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.only(bottom: 12 + MediaQuery.paddingOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );

class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );
}

/// Zeile in einer Auswahl von unten. Schließt die Auswahl und führt [onTap] aus.
class SheetRow extends StatelessWidget {
  const SheetRow({
    super.key,
    this.icon,
    this.iconColor = C.text2,
    required this.label,
    this.trailing,
    this.checked = false,
    required this.onTap,
  });
  final IconData? icon;
  final Color iconColor;
  final String label;
  final String? trailing;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () {
          Navigator.of(context).pop();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(children: [
              if (icon != null) ...[Icon(icon, size: 23, color: iconColor), const SizedBox(width: 16)],
              Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
              if (trailing != null) Text(trailing!, style: const TextStyle(fontSize: 13, color: C.muted)),
              if (checked) const Padding(padding: EdgeInsets.only(left: 12), child: Icon(Icons.check_rounded, color: C.accent)),
            ]),
          ),
        ),
      );
}

/// Menü beim Gedrückthalten.
Future<void> showItemSheet(BuildContext context, MediaItem item, {List<Widget> extra = const []}) {
  HapticFeedback.mediumImpact();
  final st = AppScope.read(context);
  final fav = st.isFavorite(item);
  final src = st.sourceById(item.sourceId)?.name ?? '';
  final sub = [src, if (item.isLive) st.categoryName(item), if (item.meta != null) item.meta!]
      .where((e) => e.isNotEmpty)
      .join(' · ');
  return showSheet(context, [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Row(children: [
        LogoTile(name: item.name, url: item.logo, size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted)),
            ],
          ]),
        ),
      ]),
    ),
    const Divider(height: 1, color: C.border),
    const SizedBox(height: 6),
    SheetRow(
      icon: item.isSeries ? Icons.video_library_outlined : Icons.play_arrow_rounded,
      label: item.isSeries ? 'Episoden anzeigen' : 'Abspielen',
      onTap: () => openItem(context, item),
    ),
    SheetRow(
      icon: fav ? Icons.star_rounded : Icons.star_outline_rounded,
      iconColor: C.star,
      label: fav ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
      onTap: () => st.toggleFavorite(item),
    ),
    SheetRow(
      icon: Icons.playlist_add_rounded,
      label: 'Zu Liste hinzufügen',
      onTap: () => showListSheet(context, item),
    ),
    if (item.url != null)
      SheetRow(
        icon: Icons.link_rounded,
        label: 'Stream-URL kopieren',
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: item.url!));
          if (context.mounted) {
            showInfo(context, 'Kopiert. Die Adresse enthält deine Zugangsdaten, bitte nicht weitergeben.');
          }
        },
      ),
    ...extra,
  ]);
}

/// „Zu Liste hinzufügen“ von unten.
Future<void> showListSheet(BuildContext context, MediaItem item) {
  final st = AppScope.read(context);
  return showSheet(context, [
    const SheetTitle('Zu Liste hinzufügen'),
    for (final l in st.lists)
      SheetRow(
        icon: l.isFavorites ? Icons.star_rounded : Icons.circle,
        iconColor: l.isFavorites ? C.star : Color(l.color),
        label: l.name,
        checked: l.contains(item),
        onTap: () {
          final added = st.toggleInList(l, item);
          showInfo(context, added ? 'Zu „${l.name}“ hinzugefügt' : 'Aus „${l.name}“ entfernt');
        },
      ),
    SheetRow(
      icon: Icons.add_rounded,
      label: 'Neue Liste',
      onTap: () async {
        final l = await showListDialog(context);
        if (l != null) st.toggleInList(l, item);
      },
    ),
  ]);
}

// ------------------------------------------------------------------- Zeilen
class MobileItemRow extends StatelessWidget {
  const MobileItemRow({super.key, required this.item, this.showSource = false, this.trailing, this.onTap});
  final MediaItem item;
  final bool showSource;
  final Widget? trailing;
  final VoidCallback? onTap;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final on = st.current?.key == item.key;
    final sub = [
      if (showSource) st.sourceById(item.sourceId)?.name ?? '',
      if (!item.isLive) item.section.label,
      if (item.meta != null) item.meta!,
      if (item.isLive && !showSource) st.categoryName(item),
    ].where((e) => e.isNotEmpty).join(' · ');
    return Material(
      color: on ? C.surfaceSel : Colors.transparent,
      child: InkWell(
        onTap: onTap ?? () => openItem(context, item),
        onLongPress: () => showItemSheet(context, item),
        child: Container(
          height: height,
          decoration: on ? const BoxDecoration(border: Border(left: BorderSide(color: C.accent, width: 3))) : null,
          padding: EdgeInsets.fromLTRB(on ? 13 : 16, 0, trailing == null ? 20 : 4, 0),
          child: Row(children: [
            LogoTile(name: item.name, url: item.logo, size: 44, radius: 11),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    if (st.isFavorite(item))
                      const Padding(
                        padding: EdgeInsets.only(left: 5),
                        child: Icon(Icons.star_rounded, size: 15, color: C.star),
                      ),
                  ]),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: C.muted)),
                  ],
                ],
              ),
            ),
            if (on) const Icon(Icons.graphic_eq_rounded, size: 20, color: C.accent),
            if (item.isSeries) const Icon(Icons.chevron_right_rounded, color: C.faint),
            if (trailing != null) trailing!,
          ]),
        ),
      ),
    );
  }
}
