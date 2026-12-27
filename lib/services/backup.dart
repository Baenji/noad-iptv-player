import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'net.dart';

/// Verschlüsselte Sicherungsdatei (.noad).
///
/// Aufbau: JSON mit den Angaben zur Schlüsselableitung und den Nutzdaten.
/// Der Schlüssel entsteht per PBKDF2-HMAC-SHA256 aus dem Passwort, verschlüsselt
/// wird mit AES-256-GCM. Ein falsches Passwort und jede Änderung an der Datei
/// fallen beim Entschlüsseln auf.
class BackupFile {
  static const extension = 'noad';
  static const minPasswordLength = 8;
  static const defaultIterations = 600000;
  static const _maxIterations = 5000000;

  /// Größer wird keine echte Sicherung; schützt vor versehentlich gewählten Filmen.
  static const maxBytes = 64 * 1024 * 1024;

  static Future<String> encrypt(
    Map<String, dynamic> data,
    String password, {
    int iterations = defaultIterations,
  }) =>
      Isolate.run(() async {
        final rnd = Random.secure();
        final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
        final aes = AesGcm.with256bits();
        final box = await aes.encrypt(
          utf8.encode(jsonEncode(data)),
          secretKey: await _key(password, salt, iterations),
          nonce: aes.newNonce(),
        );
        return jsonEncode({
          'app': 'noAd IPTV Player',
          'format': 1,
          'kdf': 'pbkdf2-hmac-sha256',
          'iterations': iterations,
          'cipher': 'aes-256-gcm',
          'salt': base64Encode(salt),
          'data': base64Encode(box.concatenation()),
        });
      });

  static Future<Map<String, dynamic>> decrypt(String text, String password) =>
      Isolate.run(() async {
        final (salt, iterations, data) = _parse(text);
        final box = SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16);
        final List<int> clear;
        try {
          clear = await AesGcm.with256bits().decrypt(
            box,
            secretKey: await _key(password, salt, iterations),
          );
        } on SecretBoxAuthenticationError {
          throw const AppException('Falsches Passwort oder beschädigte Datei.');
        }
        return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
      });

  /// Wirft eine verständliche Meldung, wenn [text] keine noAd-Sicherung ist.
  static void check(String text) => _parse(text);

  static (List<int>, int, List<int>) _parse(String text) {
    try {
      final j = jsonDecode(text) as Map;
      if (j['format'] != 1) {
        throw const AppException('Die Datei stammt aus einer neueren Version von noAd. Bitte zuerst die App aktualisieren.');
      }
      final n = j['iterations'] as int;
      final data = base64Decode(j['data'] as String);
      if (n < 1 || n > _maxIterations || data.length < 29) throw const FormatException();
      return (base64Decode(j['salt'] as String), n, data);
    } on AppException {
      rethrow;
    } catch (_) {
      throw const AppException('Das ist keine noAd-Sicherungsdatei.');
    }
  }

  static Future<SecretKey> _key(String password, List<int> salt, int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);
}
