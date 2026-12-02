// Фоновое обновление снапшота: новые городовые без новой версии приложения.
//
// Автор, 02.10.2026: «весь смысл, что мы можем добавлять мультяшек без
// скачивания новой версии, это крит». Устройство задумано 26.09.2026
// (`directive_content_admin.md`, «Обновление коллекции у людей»):
//
// 1. **Экранов загрузки нет.** При запуске сразу открывается то, что есть
//    на телефоне: снапшот из сборки или скачанный раньше, если он новее.
//    Проверка хостинга идёт после, тихо, и карта без сети открывается как
//    обычно.
// 2. **Находки, свои снимки и оттиски не трогаются никогда.** Меняется
//    только снапшот.
// 3. **Качается дельта.** `content.json` — десятки килобайт; из файлов —
//    только постеры тех, кого нет ни в сборке, ни в кэше. Клипы шторки,
//    фото и фигурки для камеры качаются как и раньше: когда понадобятся.
// 4. **Новый городовой появляется целиком.** Снапшот подменяется только
//    после того, как скачаны постеры всех его городовых: иначе на карте
//    встал бы пустой маркер.
//
// На хостинге рядом с `assets/` лежат `content.json` и `version.json`
// (`execution/upload_media.py` выкладывает их последними, после файлов).
// Номер версии растёт с каждой публикацией; больше, чем у нас, — качаем.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'content.dart';
import 'media.dart';

class SnapshotUpdate {
  SnapshotUpdate({MediaStore? store}) : store = store ?? MediaStore.instance;

  final MediaStore store;

  File get _content => File('${store.dir.path}/snapshot.content.json');
  File get _version => File('${store.dir.path}/snapshot.version.json');

  /// Снапшот для запуска: скачанный раньше, если он новее сборки и все
  /// его постеры на телефоне, иначе — из сборки. Сломанный кэш никогда
  /// не мешает запуску: вернётся сборка.
  ///
  /// Сборка новее кэша — значит, приложение обновили из магазина, и в нём
  /// уже всё, что было скачано; кэш просто перестаёт читаться.
  Future<Snapshot> loadBest([AssetBundle? bundle]) async {
    final bundled = await Snapshot.load(bundle);
    // Телеграм (веб): кэша на телефоне нет. Свежий снапшот приедет
    // [fetchNewer] сразу после запуска — при каждом открытии.
    if (kIsWeb) return bundled;
    try {
      if (!_content.existsSync() || !_version.existsSync()) return bundled;
      final cached = Snapshot.parse(
          await _content.readAsString(), await _version.readAsString(),
          bundled: bundled.bundled);
      if (cached.version <= bundled.version) return bundled;
      final ready = cached.gorodovye.every((g) =>
          cached.inBundle(g.posterUrl) || store.cached(g.posterUrl) != null);
      return ready ? cached : bundled;
    } catch (_) {
      return bundled;
    }
  }

  /// Спросить хостинг. Есть версия новее [current] — скачать её, докачать
  /// постеры, сохранить на телефоне и вернуть. Нет, нет сети, что-то не
  /// скачалось — `null`, и в следующий раз попробуем снова.
  Future<Snapshot?> fetchNewer(Snapshot current) async {
    final base = store.base;
    if (base == null) return null;
    try {
      final versionJson = await _get(base.resolve('version.json'));
      if (versionJson == null) return null;
      final version =
          ((jsonDecode(versionJson) as Map)['version'] as num).toInt();
      if (version <= current.version) return null;

      final contentJson = await _get(base.resolve('content.json'));
      if (contentJson == null) return null;
      final fresh =
          Snapshot.parse(contentJson, versionJson, bundled: current.bundled);

      // Телеграм (веб): постеры не качаются заранее — браузер возьмёт их
      // по адресу, когда маркер встанет на карту. Сохранять снапшот тоже
      // некуда, да и незачем: он спрашивается при каждом открытии.
      if (kIsWeb) return fresh;

      for (final g in fresh.gorodovye) {
        if (fresh.inBundle(g.posterUrl)) continue;
        if (await store.fetch(g.posterUrl) == null) return null;
      }

      // Сначала содержимое, потом номер: оборвись запись между ними —
      // в кэше останется прошлый номер, и снапшот просто скачается заново.
      await store.dir.create(recursive: true);
      await _write(_content, contentJson);
      await _write(_version, versionJson);
      return fresh;
    } catch (_) {
      return null;
    }
  }

  /// Текст с хостинга, мимо любых кэшей по дороге: метка времени в адресе
  /// делает каждый запрос новым. Не 200 — `null`.
  Future<String?> _get(Uri uri) async {
    if (kIsWeb) return _getWeb(uri);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final fresh = uri.replace(queryParameters: {
        't': '${DateTime.now().millisecondsSinceEpoch}',
      });
      final response = await (await client.getUrl(fresh))
          .close()
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 30));
    } finally {
      client.close(force: true);
    }
  }

  /// То же в браузере: `HttpClient` там нет.
  Future<String?> _getWeb(Uri uri) async {
    final fresh = uri.replace(queryParameters: {
      't': '${DateTime.now().millisecondsSinceEpoch}',
    });
    final response =
        await http.get(fresh).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) return null;
    return utf8.decode(response.bodyBytes);
  }

  static Future<void> _write(File file, String text) async {
    final part = File('${file.path}.part');
    await part.writeAsString(text, flush: true);
    await part.rename(file.path);
  }
}
