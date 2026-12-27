import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Ablage für M3U-Dateien im Datenordner der App.
///
/// Auf dem Handy liefert die Dateiauswahl nur eine temporäre Kopie, die Android
/// jederzeit löschen darf. Deshalb kopieren wir die Playlist zu uns.
Future<String> storePlaylist(String sourceId, List<int> bytes) async {
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/playlists');
  await dir.create(recursive: true);
  final safe = sourceId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final file = File('${dir.path}/$safe.m3u');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
