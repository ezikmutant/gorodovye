// Картинка снапшота — постер, первый кадр клипа — откуда бы она ни пришла.
//
// Раньше постеры брались `AssetImage`: они лежали в сборке всегда. С фоновым
// обновлением (`snapshot_update.dart`) городовой может приехать с хостинга,
// и его постера в сборке нет. Этот источник ищет файл по порядку: сборка →
// кэш на телефоне → сеть (`directive_content_admin.md`, «Обновление коллекции
// у людей»). Имена файлов несут хэш содержимого, поэтому файл из сборки
// и файл из кэша под одним именем — одно и то же.
//
// Постеры новых городовых обновление скачивает **до** того, как показать
// их на карте, — так что «сеть» здесь запасной путь, а не обычный.

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'media.dart';

class SnapshotImage extends ImageProvider<SnapshotImageKey> {
  const SnapshotImage(this.path, {this.store});

  /// Путь как в снапшоте: `assets/snapshot/assets/<имя>`.
  final String path;

  /// Кэш и хостинг. Пусто — общий (`MediaStore.instance`); тесты дают свой.
  final MediaStore? store;

  @override
  Future<SnapshotImageKey> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(SnapshotImageKey(configuration.bundle ?? rootBundle,
          path, store ?? MediaStore.instance));

  @override
  ImageStreamCompleter loadImage(
          SnapshotImageKey key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(key, decode),
        scale: 1,
        debugLabel: key.path,
      );

  static Future<ui.Codec> _load(
      SnapshotImageKey key, ImageDecoderCallback decode) async {
    // В Телеграме (веб) файлов на телефоне нет: чего нет в сборке — сразу
    // с хостинга. Есть ли файл в сборке, смотрим по её списку, а не
    // попыткой загрузки: в вебе промах — лишний запрос и ошибка в консоли
    // на каждого нового городового.
    if (kIsWeb && !(await _webBundled(key.bundle)).contains(key.path)) {
      final url = key.store.url(key.path);
      final response = url == null ? null : await http.get(url);
      if (response == null || response.statusCode != 200) {
        throw StateError('Нет файла ни в сборке, ни на хостинге: ${key.path}');
      }
      return decode(await ui.ImmutableBuffer.fromUint8List(response.bodyBytes));
    }
    Uint8List? bytes;
    try {
      bytes = (await key.bundle.load(key.path)).buffer.asUint8List();
    } catch (_) {
      // В сборке нет — значит городовой приехал обновлением.
      final file =
          key.store.cached(key.path) ?? await key.store.fetch(key.path);
      bytes = await file?.readAsBytes();
    }
    if (bytes == null) {
      throw StateError('Нет файла ни в сборке, ни на телефоне: ${key.path}');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  /// Список файлов сборки — один раз за запуск.
  static Future<Set<String>>? _bundledList;

  static Future<Set<String>> _webBundled(AssetBundle bundle) =>
      _bundledList ??= AssetManifest.loadFromAssetBundle(bundle)
          .then((m) => m.listAssets().toSet(), onError: (Object _) => <String>{});

  @override
  bool operator ==(Object other) =>
      other is SnapshotImage && other.path == path && other.store == store;

  @override
  int get hashCode => Object.hash(path, store);
}

@immutable
class SnapshotImageKey {
  const SnapshotImageKey(this.bundle, this.path, this.store);

  final AssetBundle bundle;
  final String path;
  final MediaStore store;

  @override
  bool operator ==(Object other) =>
      other is SnapshotImageKey &&
      other.bundle == bundle &&
      other.path == path &&
      other.store == store;

  @override
  int get hashCode => Object.hash(bundle, path, store);
}
