import 'dart:async';

import 'package:flutter/material.dart';

import '../../models.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../widgets.dart';
import 'mobile_widgets.dart';

/// Suche über alle Quellen als eigene Seite.
class MobileSearchPage extends StatefulWidget {
  const MobileSearchPage({super.key});

  @override
  State<MobileSearchPage> createState() => _MobileSearchPageState();
}

class _MobileSearchPageState extends State<MobileSearchPage> {
  final _ctrl = TextEditingController();
  Timer? _wait;
  String _query = '';

  @override
  void initState() {
    super.initState();
    // Alle Bereiche laden, damit auch Filme und Serien gefunden werden.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).ensureAllLoaded();
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  void _open(MediaItem item) {
    final st = AppScope.read(context);
    Navigator.of(context).pop();
    if (item.isLive) {
      if (st.currentSourceId != item.sourceId) st.selectSource(item.sourceId);
      st.showView(AppView.live);
    }
    openItem(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final rows = <Object>[];
    if (_query.isNotEmpty) {
      final res = st.searchFor(_query);
      for (final s in Section.values) {
        final l = res[s]!;
        if (l.isEmpty) continue;
        rows.add('${s.label} · ${l.length >= 200 ? '200+' : l.length}');
        rows.addAll(l);
      }
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
            child: Row(children: [
              IconButton(
                tooltip: 'Zurück',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  onChanged: _changed,
                  decoration: InputDecoration(
                    hintText: 'Alle Quellen durchsuchen',
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Suche leeren',
                            icon: const Icon(Icons.close_rounded, size: 20, color: C.muted),
                            onPressed: () {
                              _ctrl.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
            ]),
          ),
          if (st.anyLoading) const LinearProgressIndicator(minHeight: 2, color: C.accent, backgroundColor: C.bg),
          Expanded(
            child: rows.isEmpty
                ? EmptyState(
                    icon: _query.isEmpty ? Icons.search_rounded : Icons.search_off_rounded,
                    title: _query.isEmpty
                        ? 'Sender, Filme und Serien'
                        : (st.anyLoading ? 'Quellen werden noch geladen…' : 'Nichts gefunden'),
                    text: _query.isEmpty ? 'Durchsucht alle deine Quellen gleichzeitig.' : null,
                  )
                : ListView.builder(
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final r = rows[i];
                      if (r is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                          child: Text(r,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted)),
                        );
                      }
                      final item = r as MediaItem;
                      return MobileItemRow(item: item, showSource: true, onTap: () => _open(item));
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
