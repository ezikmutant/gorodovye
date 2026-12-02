// Тяжёлый слой: скачать один раз, дальше из кэша, полуфайлов не оставлять.
//
// Настоящий HTTP-сервер на локальном порту, а не подмена клиента:
// проверяется ровно тот путь, по которому файл придёт на телефон.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/media.dart';

void main() {
  const clip = 'assets/snapshot/assets/pegas.sheet.3f9c21ab.mp4';
  late HttpServer server;
  late Directory dir;
  var hits = 0;

  setUp(() async {
    hits = 0;
    dir = await Directory.systemTemp.createTemp('media_test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      hits++;
      if (request.uri.path == '/assets/pegas.sheet.3f9c21ab.mp4') {
        request.response.add(List.filled(1000, 7));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  MediaStore store() =>
      MediaStore(base: Uri.parse('http://127.0.0.1:${server.port}/'), dir: dir);

  test('скачивает один раз, дальше берёт из кэша', () async {
    final media = store();
    final file = await media.fetch(clip);
    expect(file, isNotNull);
    expect(await file!.length(), 1000);
    expect(media.cached(clip), isNotNull);

    await media.fetch(clip);
    expect(hits, 1, reason: 'второй раз файл качался заново');
  });

  test('одновременные просьбы — одно скачивание', () async {
    final media = store();
    await Future.wait([media.fetch(clip), media.fetch(clip)]);
    expect(hits, 1);
  });

  test('файла нет на хостинге — null и никакого полуфайла', () async {
    final media = store();
    expect(await media.fetch('assets/snapshot/assets/missing.webp'), isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('без хостинга работает только кэш', () async {
    expect(await MediaStore(dir: dir).fetch(clip), isNull);
    expect(hits, 0);
  });
}
