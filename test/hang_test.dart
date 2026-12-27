import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'fake_xtream.dart';

void main() {
  test('Umschalten von einem hängenden Sender', () async {
    HttpOverrides.global = null;
    MediaKit.ensureInitialized();
    final server = await FakeXtream.start();
    final p = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v));
    final w = Stopwatch()..start();
    void say(String s) => print('HANG ${w.elapsedMilliseconds} ms: $s');
    p.stream.log.listen((l) {
      if (!l.text.startsWith('Set property')) say('[${l.prefix}] ${l.text}');
    });
    Future<void> timed(String n, Future<void> f) => f
        .then((_) => say('$n fertig'))
        .timeout(const Duration(seconds: 15), onTimeout: () => say('$n HÄNGT'));
    await timed('open 1', p.open(Media('${server.url}/live/a/b/1.ts')));
    await Future<void>.delayed(const Duration(seconds: 2));
    say('Anfragen ${server.streams}');
    await timed('open 2', p.open(Media('${server.url}/live/a/b/2.ts')));
    await Future<void>.delayed(const Duration(seconds: 2));
    say('Anfragen ${server.streams}');
    await timed('stop', p.stop());
    await timed('open 3', p.open(Media('${server.url}/live/a/b/3.ts')));
    await Future<void>.delayed(const Duration(seconds: 1));
    say('Anfragen ${server.streams}');
    expect(server.streams, contains('3.ts'));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
