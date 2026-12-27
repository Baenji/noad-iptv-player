import 'dart:convert';
import 'dart:io';

/// Kleiner Xtream-Server für Tests. Alle Namen sind erfunden.
class FakeXtream {
  FakeXtream._(this._server);
  final HttpServer _server;

  /// Bisher angefragte Streams.
  final streams = <String>[];
  String get url => 'http://127.0.0.1:${_server.port}';

  static const live = [
    ('Nordlicht HD', '1'), ('Filmabend', '1'), ('Weitblick TV', '1'), ('Südwelle', '1'),
    ('Nachrichten Aktuell', '2'), ('Infokanal', '2'), ('Wetter Live', '2'),
    ('Sportfeld 1', '3'), ('Sportfeld 2', '3'), ('Boxengasse TV', '3'), ('Bergsport HD', '3'),
    ('Doku Welt', '4'), ('Planet Natur', '4'), ('Kids Kanal', '5'), ('Klangraum', '6'),
  ];

  static Future<FakeXtream> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final f = FakeXtream._(s);
    s.listen(f._handle);
    return f;
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _handle(HttpRequest r) async {
    // Streams bleiben offen, ohne Daten zu liefern: die App zeigt „lädt“.
    if (r.uri.path != '/player_api.php') {
      streams.add(r.uri.pathSegments.last);
      return;
    }
    final q = r.uri.queryParameters;
    Object body;
    if (!const ['benutzer', 'sport'].contains(q['username']) || q['password'] != 'geheim') {
      body = {'user_info': {'auth': 0}};
    } else {
      List<Map<String, String>> cats(List<String> names) =>
          [for (final (i, n) in names.indexed) {'category_id': '${i + 1}', 'category_name': n}];
      body = switch (q['action']) {
        null => {
            'user_info': {'auth': 1, 'status': 'Active', 'exp_date': '1812412800', 'max_connections': '1'},
          },
        'get_live_categories' => cats(['Unterhaltung', 'Nachrichten', 'Sport', 'Dokumentation', 'Kinder', 'Musik']),
        'get_live_streams' => [
            for (final (i, (n, c)) in live.indexed) {'name': n, 'stream_id': i + 1, 'category_id': c},
          ],
        'get_vod_categories' => cats(['Animation', 'Science-Fiction']),
        'get_vod_streams' => [
            for (final (i, (n, y)) in const [
              ('Big Buck Bunny', '2008'), ('Sintel', '2010'), ('Tears of Steel', '2012'), ('Elephants Dream', '2006'),
              ('Cosmos Laundromat', '2015'), ('Spring', '2019'), ('Agent 327', '2017'), ('Caminandes', '2013'),
              ('Sprite Fright', '2021'), ('Charge', '2022'),
            ].indexed)
              {'name': n, 'year': y, 'stream_id': 100 + i, 'category_id': i % 4 == 2 ? '2' : '1', 'container_extension': 'mkv'},
          ],
        'get_series_categories' => cats(['Krimi']),
        'get_series' => [
            {'name': 'Hafenkommissar', 'series_id': 7, 'category_id': '1', 'releaseDate': '2019-01-01'},
            {'name': 'Spurensuche', 'series_id': 8, 'category_id': '1', 'releaseDate': '2022-01-01'},
          ],
        'get_series_info' => {
            'episodes': {
              for (final s in [1, 2, 3])
                '$s': [
                  for (final (i, t) in const [
                    'Tiefe Wasser', 'Der Lotse', 'Ebbe', 'Nebelbank', 'Leuchtfeuer', 'Sturmflut', 'Der letzte Hafen',
                  ].indexed)
                    {'id': '${s * 100 + i + 1}', 'episode_num': i + 1, 'season': s, 'title': t, 'container_extension': 'mp4'},
                ],
            },
          },
        _ => <Object>[],
      };
    }
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(body));
    await r.response.close();
  }
}
