import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'fake_xtream.dart';

void main() {
  test('Ein Sender ohne Daten blockiert das Umschalten nicht', () async {
    HttpOverrides.global = null;
    MediaKit.ensureInitialized();
    final server = await FakeXtream.start();
    final p = Player();
    Future<void> wait() => Future<void>.delayed(const Duration(seconds: 2));
    await p.open(Media('${server.url}/live/a/b/1.ts')).timeout(const Duration(seconds: 10));
    await wait();
    await p.open(Media('${server.url}/live/a/b/2.ts')).timeout(const Duration(seconds: 10));
    await wait();
    await p.stop().timeout(const Duration(seconds: 10));
    await p.open(Media('${server.url}/live/a/b/3.ts')).timeout(const Duration(seconds: 10));
    await wait();
    expect(server.streams, ['1.ts', '2.ts', '3.ts']);
  });
}
