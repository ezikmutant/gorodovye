// Галерея телефона — только для копий.
//
// Свои снимки живут в приложении и привязаны к городовому (`MyPhoto`):
// чистка галереи телефона не должна их стирать (автор, 11.09.2026).
// В галерею, в «Картинки/Городовые», снимок попадает копией — кнопкой
// «скачать» в просмотре или когда в кадре никого не было.
//
// Канал к Android — `android/app/src/main/kotlin/.../MainActivity.kt`.
// Сбой здесь не роняет экран: не вышло — значит `null` или `false`.

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../ds/tokens/strings.dart';

abstract final class PhoneGallery {
  static const _channel = MethodChannel('ru.gorodovye.app/gallery');

  /// PNG → JPEG. Flutter сам JPEG не кодирует, а PNG кадра весит в разы
  /// больше. Не вышло — `null`, и снимок остаётся PNG.
  static Future<Uint8List?> jpeg(Uint8List png) async {
    try {
      return await _channel.invokeMethod<Uint8List>('jpeg', {'png': png});
    } on Exception {
      return null;
    }
  }

  /// Сырые пиксели RGBA → JPEG, на фоновом потоке Android. Не вышло —
  /// `null`, и снимок уходит PNG.
  static Future<Uint8List?> jpegFromRgba(
      Uint8List rgba, int width, int height) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
          'jpegRgba', {'rgba': rgba, 'width': width, 'height': height});
    } on Exception {
      return null;
    }
  }

  /// Положить копию в галерею. Возвращает её адрес (`content://…`).
  static Future<String?> save(Uint8List image, String name) async {
    Future<String?> once() =>
        _channel.invokeMethod<String>('save', {'image': image, 'name': name});
    try {
      return await once();
    } on PlatformException catch (e) {
      // Android 8–9: без разрешения на запись в общую галерею не пустят.
      if (e.code != 'permission') return null;
      if (!(await Permission.storage.request()).isGranted) return null;
      try {
        return await once();
      } on PlatformException {
        return null;
      }
    } on Exception {
      return null;
    }
  }

  /// Подпись к отправленным снимкам (автор, 23.10.2026). Ссылки — адресом,
  /// а не словом: в простом тексте мессенджеры ссылку под словом не прячут,
  /// зато адрес сами делают кликабельным.
  static const shareText =
      'Городовые — здесь оживают скульптуры и барельефы Москвы. '
      'Приложение для тех, кто любит гулять, город и хочет открыть его '
      'для себя с другой стороны.\n'
      '\n'
      'RuStore: https://www.rustore.ru/catalog/app/ru.gorodovye.app\n'
      'Телеграм-апп: https://t.me/gorodovye_bot';

  /// Отправить снимки через системное меню, с подписью [shareText].
  /// Мессенджер открывается своей задачей, а не внутри приложения
  /// (`MainActivity.share`): отправив снимок, человек не путает мессенджер
  /// с «Городовыми». Снимков несколько — подпись ещё и ложится в буфер
  /// обмена, с сообщением [M.shareCaptionCopied].
  static Future<bool> share(List<String> paths) async {
    try {
      return await _channel.invokeMethod<bool>('share', {
            'paths': paths,
            'text': shareText,
            'copiedHint': M.shareCaptionCopied,
          }) ??
          false;
    } on Exception {
      return false;
    }
  }

  /// Открыть снимок в галерее телефона, а без снимка — саму галерею.
  static Future<bool> open([String? uri]) async {
    try {
      return await _channel.invokeMethod<bool>('open', {'uri': uri}) ?? false;
    } on Exception {
      return false;
    }
  }
}
