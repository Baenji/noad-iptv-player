import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/backup.dart';
import '../services/device.dart';
import '../services/net.dart';
import '../theme.dart';
import 'widgets.dart';

/// Auswahl „Exportieren / Importieren“ (Desktop).
Future<void> showTransferDialog(BuildContext context) async {
  final v = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sichern & übertragen', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      content: const SizedBox(
        width: 400,
        child: Text(
          'Quellen, Favoriten, Listen und „Weiterschauen“ in eine Datei speichern und auf einem anderen '
          'Gerät wieder einlesen. Die Datei ist mit einem Passwort verschlüsselt.',
          style: TextStyle(color: C.text2, height: 1.5),
        ),
      ),
      actions: [
        SecondaryButton(
          label: 'Importieren',
          icon: Icons.file_download_outlined,
          onPressed: () => Navigator.pop(ctx, 'import'),
        ),
        PrimaryButton(
          label: 'Exportieren',
          icon: Icons.file_upload_outlined,
          onPressed: () => Navigator.pop(ctx, 'export'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (v == 'export') await startExport(context);
  if (v == 'import') await startImport(context);
}

Future<void> startExport(BuildContext context) async {
  final st = AppScope.read(context);
  final text = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PasswordDialog(
      title: 'Exportieren',
      info: 'Die Datei enthält deine Zugangsdaten und wird deshalb verschlüsselt. '
          'Ohne dieses Passwort lässt sie sich nicht mehr öffnen.',
      action: 'Weiter',
      confirm: true,
      run: (pw) async => BackupFile.encrypt(await st.exportData(), pw),
    ),
  );
  if (text == null || !context.mounted) return;
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name = 'noAd-Sicherung-${d.year}-${two(d.month)}-${two(d.day)}.${BackupFile.extension}';
  final bytes = utf8.encode(text);
  try {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Sicherung speichern',
      fileName: name,
      bytes: bytes,
    );
    if (path == null) return;
    // Auf dem Handy schreibt die Dateiauswahl selbst, am Desktop wir.
    if (!isMobile) await File(path).writeAsBytes(bytes, flush: true);
    if (context.mounted) showInfo(context, 'Sicherung gespeichert');
  } catch (e) {
    if (context.mounted) showInfo(context, 'Speichern fehlgeschlagen: ${friendlyError(e)}');
  }
}

Future<void> startImport(BuildContext context) async {
  final st = AppScope.read(context);
  final String text;
  try {
    final r = await FilePicker.platform.pickFiles(dialogTitle: 'Sicherung auswählen');
    final f = r?.files.single;
    if (f == null) return;
    if (f.size > BackupFile.maxBytes || f.path == null) {
      throw const AppException('Das ist keine noAd-Sicherungsdatei.');
    }
    text = utf8.decode(await File(f.path!).readAsBytes(), allowMalformed: true);
    BackupFile.check(text);
  } catch (e) {
    if (context.mounted) showInfo(context, friendlyError(e));
    return;
  }
  if (!context.mounted) return;
  final done = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PasswordDialog(
      title: 'Importieren',
      info: 'Gib das Passwort ein, das du beim Exportieren vergeben hast. '
          'Vorhandene Quellen und Listen bleiben erhalten.',
      action: 'Importieren',
      run: (pw) async => st.importData(await BackupFile.decrypt(text, pw)),
    ),
  );
  if (done != null && context.mounted) showInfo(context, done);
}

/// Fragt ein Passwort ab und führt [run] damit aus; Fehler erscheinen im Dialog.
class PasswordDialog extends StatefulWidget {
  const PasswordDialog({
    super.key,
    required this.title,
    required this.info,
    required this.action,
    required this.run,
    this.confirm = false,
  });

  final String title;
  final String info;
  final String action;
  final bool confirm;
  final Future<String> Function(String password) run;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    String? err;
    if (_a.text.isEmpty) err = 'Bitte ein Passwort eingeben.';
    if (widget.confirm) {
      if (_a.text.length < BackupFile.minPasswordLength) {
        err = 'Mindestens ${BackupFile.minPasswordLength} Zeichen.';
      } else if (_a.text != _b.text) {
        err = 'Die Passwörter stimmen nicht überein.';
      }
    }
    setState(() {
      _error = err;
      _busy = err == null;
    });
    if (err != null) return;
    try {
      final r = await widget.run(_a.text);
      if (mounted) Navigator.of(context).pop(r);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  Widget _field(TextEditingController c, String hint, {bool last = false}) => TextField(
        controller: c,
        autofocus: c == _a,
        enabled: !_busy,
        obscureText: !_show,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _go() : null,
        decoration: InputDecoration(
          hintText: hint,
          suffixIcon: c == _a
              ? IconButton(
                  tooltip: _show ? 'Passwort verbergen' : 'Passwort anzeigen',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 20, color: C.muted),
                  onPressed: () => setState(() => _show = !_show),
                )
              : null,
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.info, style: const TextStyle(fontSize: 14, color: C.text2, height: 1.45)),
              const SizedBox(height: 18),
              _field(_a, 'Passwort', last: !widget.confirm),
              if (widget.confirm) ...[const SizedBox(height: 10), _field(_b, 'Passwort wiederholen', last: true)],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(fontSize: 13, color: Color(0xFFFF8A8E))),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Abbrechen', style: TextStyle(color: C.text2)),
          ),
          PrimaryButton(label: widget.action, busy: _busy, onPressed: _go),
        ],
      );
}
