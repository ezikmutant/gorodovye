// Тяжёлый слой снапшота: клипы шторки, фото «Как выглядит», фигурки
// для камеры.
//
// В сборке лежит только лёгкий слой — тексты и постеры. Тяжёлое живёт
// на хостинге, скачивается один раз и остаётся на телефоне
// (`directives/directive_content_admin.md`, «Два слоя»).
//
// Порядок поиска: сборка → кэш на телефоне → сеть. Первый шаг решают
// экраны сами: если снапшот говорит, что тяжёлый слой в сборке
// (`Snapshot.heavyBundled`), сюда вообще не обращаются.
//
// Без плагинов: папка и скачивание — средствами `dart:io`. Пакет
// `path_provider` не ставился; личная папка приложения на Android —
// родитель системной временной.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'app_dirs.dart';

class MediaStore {
  MediaStore({this.base, Directory? dir}) : _dir = dir;

  /// Адрес хостинга. Приезжает через `--dart-define=MEDIA_BASE=https://…/`.
  /// Пусто — хостинга нет, и скачивать неоткуда: работает только кэш.
  static const _define = String.fromEnvironment('MEDIA_BASE');

  static final instance =
      MediaStore(base: _define.isEmpty ? null : Uri.parse(_define));

  final Uri? base;
  Directory? _dir;

  /// Идущие скачивания. Шторка, фоновая докачка и камера могут попросить
  /// один файл одновременно — качается он всё равно один раз.
  final _pending = <String, Future<File?>>{};

  // Лениво: в Телеграме (веб) `HttpClient` нет вовсе, и созданный сразу
  // клиент ронял запуск ещё до первого кадра.
  late final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);

  static const _bundleRoot = 'assets/snapshot/';

  /// Путь внутри снапшота (`assets/pegas.sheet.3f9c21ab.mp4`) из пути
  /// внутри сборки. Он же путь на хостинге.
  static String key(String bundlePath) => bundlePath.startsWith(_bundleRoot)
      ? bundlePath.substring(_bundleRoot.length)
      : bundlePath;

  /// Личная папка приложения `media` (`app_dirs.dart`): система её
  /// не чистит сама, в отличие от кэша.
  Directory get _root => _dir ??= appDir('media');

  /// Папка кэша — для скачанного снапшота (`snapshot_update.dart`).
  Directory get dir => _root;

  File _fileFor(String key) =>
      File('${_root.path}/${key.replaceAll('/', '_')}');

  /// Адрес файла на хостинге.
  ///
  /// Нужен Телеграм-версии: в браузере своей папки на телефоне нет, и всё
  /// тяжёлое берётся прямо по адресу — браузер кэширует его сам. Поэтому
  /// в вебе [cached] и [fetch] всегда пусты, а экраны идут сюда.
  Uri? url(String bundlePath) => base?.resolve(key(bundlePath));

  /// Уже скачанный файл — без ожидания. Нужен, чтобы при повторном
  /// открытии шторки клип не мигал заглушкой ни одного кадра.
  File? cached(String bundlePath) {
    if (kIsWeb) return null;
    final file = _fileFor(key(bundlePath));
    return file.existsSync() ? file : null;
  }

  /// Файл на телефоне: из кэша, а нет — скачать. `null` — нет ни там,
  /// ни в сети (нет хостинга, нет связи, файла нет на хостинге).
  Future<File?> fetch(String bundlePath) {
    if (kIsWeb) return Future.value();
    final k = key(bundlePath);
    // Колбэк без возврата значения. `_pending.remove(k)` вернул бы тот же
    // `Future`, `whenComplete` стал бы его ждать — и скачивание ждало бы
    // само себя вечно (поймано тестом 11.09.2026).
    return _pending[k] ??= _fetch(k).whenComplete(() {
      _pending.remove(k);
    });
  }

  /// iOS: папка кэша — мимо копии iCloud. Всё в ней скачивается заново;
  /// Apple просит не класть такое в резервную копию. На Android то же
  /// задают правила копии (`res/xml/data_extraction_rules.xml`).
  bool _noBackupAsked = false;

  Future<void> _keepOutOfBackup() async {
    if (_noBackupAsked || !Platform.isIOS) return;
    _noBackupAsked = true;
    try {
      await const MethodChannel('ru.gorodovye.app/gallery')
          .invokeMethod<bool>('noBackup', {'path': _root.path});
    } catch (_) {}
  }

  Future<File?> _fetch(String key) async {
    final file = _fileFor(key);
    if (await file.exists()) return file;
    final base = this.base;
    if (base == null) return null;
    await _root.create(recursive: true);
    await _keepOutOfBackup();
    // Качаем во временный файл и переименовываем в конце. Оборванная
    // загрузка иначе оставила бы полфайла под настоящим именем, и кэш
    // считал бы его готовым навсегда.
    final part = File('${file.path}.part');
    try {
      await _root.create(recursive: true);
      final request = await _client.getUrl(base.resolve(key));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      await response.pipe(part.openWrite());
      return await part.rename(file.path);
    } catch (_) {
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      return null;
    }
  }

  /// Скачать заранее. По одному файлу, а не разом: фоновая докачка
  /// не должна забивать канал, пока человек смотрит шторку.
  Future<void> prefetch(Iterable<String> bundlePaths) async {
    // В вебе докачивать некуда: браузер возьмёт файл, когда его покажут.
    if (base == null || kIsWeb) return;
    for (final path in bundlePaths) {
      await fetch(path);
    }
  }
}
