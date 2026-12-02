// Фоновое обновление снапшота: новые городовые без новой версии приложения
// (автор, 02.10.2026: «это крит»). Хостинг — локальный сервер в тесте.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/content.dart';
import 'package:gorodovye/data/media.dart';
import 'package:gorodovye/data/snapshot_update.dart';

/// Сборка в тесте: только `content.json` и `version.json`.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw FlutterError('нет $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

void main() {
  // Два настоящих городовых из снапшота: первый «в сборке», второй
  // приезжает обновлением со своим постером.
  final real = jsonDecode(
          File('assets/snapshot/content.json').readAsStringSync())
      as Map<String, dynamic>;
  final one = Map<String, dynamic>.from(real['gorodovye'][0] as Map);
  final two = Map<String, dynamic>.from(real['gorodovye'][1] as Map)
    ..['id'] = 'novyy'
    ..['posterUrl'] = 'assets/novyy.poster.webp';
  String content(List<Map<String, dynamic>> who) =>
      jsonEncode({'gorodovye': who, 'sets': []});
  String version(int n) => jsonEncode({'version': n});

  late HttpServer server;
  late Directory dir;
  late Map<String, List<int>> hosted;
  late MediaStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('snapshot_update');
    hosted = {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = hosted[request.uri.path.substring(1)];
      if (body == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        request.response.add(body);
      }
      await request.response.close();
    });
    store = MediaStore(
        base: Uri.parse('http://127.0.0.1:${server.port}/'), dir: dir);
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Snapshot current() => Snapshot.parse(content([one]), version(1),
      bundled: {'assets/snapshot/${one['posterUrl']}'});

  test('есть версия новее — скачивается вместе с постером нового', () async {
    hosted['version.json'] = utf8.encode(version(2));
    hosted['content.json'] = utf8.encode(content([one, two]));
    hosted['assets/novyy.poster.webp'] = [1, 2, 3];

    final fresh = await SnapshotUpdate(store: store).fetchNewer(current());

    expect(fresh?.version, 2);
    expect(fresh?.gorodovye.map((g) => g.id), [one['id'], 'novyy']);
    expect(store.cached('assets/snapshot/assets/novyy.poster.webp'), isNotNull);
  });

  test('скачанный снапшот читается при следующем запуске', () async {
    hosted['version.json'] = utf8.encode(version(2));
    hosted['content.json'] = utf8.encode(content([one, two]));
    hosted['assets/novyy.poster.webp'] = [1, 2, 3];
    await SnapshotUpdate(store: store).fetchNewer(current());

    final bundle = _Bundle({
      'assets/snapshot/content.json': content([one]),
      'assets/snapshot/version.json': version(1),
    });
    final best = await SnapshotUpdate(store: store).loadBest(bundle);
    expect(best.version, 2);
    expect(best.byId('novyy'), isNotNull);
  });

  test('сборка новее скачанного — читается сборка', () async {
    hosted['version.json'] = utf8.encode(version(2));
    hosted['content.json'] = utf8.encode(content([one, two]));
    hosted['assets/novyy.poster.webp'] = [1, 2, 3];
    await SnapshotUpdate(store: store).fetchNewer(current());

    final bundle = _Bundle({
      'assets/snapshot/content.json': content([one]),
      'assets/snapshot/version.json': version(3),
    });
    final best = await SnapshotUpdate(store: store).loadBest(bundle);
    expect(best.version, 3);
  });

  test('на хостинге та же версия — ничего не качаем', () async {
    hosted['version.json'] = utf8.encode(version(1));
    expect(await SnapshotUpdate(store: store).fetchNewer(current()), isNull);
  });

  test('постер не скачался — снапшот не подменяется и не сохраняется',
      () async {
    hosted['version.json'] = utf8.encode(version(2));
    hosted['content.json'] = utf8.encode(content([one, two]));

    expect(await SnapshotUpdate(store: store).fetchNewer(current()), isNull);
    expect(File('${dir.path}/snapshot.version.json').existsSync(), isFalse);
  });

  test('хостинга нет — тихо ничего', () async {
    final offline = MediaStore(base: null, dir: dir);
    expect(await SnapshotUpdate(store: offline).fetchNewer(current()), isNull);
  });
}
