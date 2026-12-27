import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noad_iptv/services/backup.dart';
import 'package:noad_iptv/services/net.dart';
import 'package:noad_iptv/services/update.dart';

void main() {
  const pw = 'Süßes Passwort 1';
  final data = {
    'sources': [
      {'id': 'a', 'name': 'Anbieter', 'pass': 'ganz-geheim'},
    ],
  };

  test('Export und Import ergeben dieselben Daten', () async {
    final sw = Stopwatch()..start();
    final file = await BackupFile.encrypt(data, pw);
    // ignore: avoid_print
    print('Schlüsselableitung (${BackupFile.defaultIterations} Runden): ${sw.elapsedMilliseconds} ms');
    expect(file, isNot(contains('geheim')));
    expect(file, isNot(contains('Anbieter')));
    expect(await BackupFile.decrypt(file, pw), data);
  });

  test('Zweimal exportiert ergibt verschiedene Dateien', () async {
    expect(await BackupFile.encrypt(data, pw, iterations: 10), isNot(await BackupFile.encrypt(data, pw, iterations: 10)));
  });

  test('Falsches Passwort und veränderte Datei werden erkannt', () async {
    final file = await BackupFile.encrypt(data, pw, iterations: 1000);
    final wrong = throwsA(isA<AppException>().having((e) => e.message, 'Meldung', contains('Falsches Passwort')));
    await expectLater(BackupFile.decrypt(file, 'falsch'), wrong);
    final j = jsonDecode(file) as Map<String, dynamic>;
    final bytes = base64Decode(j['data'] as String);
    bytes[20] ^= 1;
    j['data'] = base64Encode(bytes);
    await expectLater(BackupFile.decrypt(jsonEncode(j), pw), wrong);
  });

  test('Fremde Dateien werden abgelehnt', () {
    for (final t in ['', '#EXTM3U', '{}', '[]', '{"format":1,"iterations":999999999,"salt":"","data":""}']) {
      expect(() => BackupFile.check(t), throwsA(isA<AppException>()), reason: t);
    }
    expect(() => BackupFile.check('{"format":2}'),
        throwsA(isA<AppException>().having((e) => e.message, 'Meldung', contains('neueren Version'))));
  });

  test('Versionsvergleich', () {
    expect(isNewerVersion('0.4.0', '0.3.0'), isTrue);
    expect(isNewerVersion('0.10.0', '0.9.9'), isTrue);
    expect(isNewerVersion('0.4.0', '0.4.0'), isFalse);
    expect(isNewerVersion('0.3.9', '0.4.0'), isFalse);
  });
}
