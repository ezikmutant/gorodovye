// Есть ли сеть — от Android, своим каналом, без пакета.
//
// Нужна ради двух плашек сервисного слоя (Figma `Service/Карта без сети`,
// `Service/Альбом без сети`): карта без сети показывает только то, что
// успела загрузить, и человек должен знать почему, а не гадать, сломалось ли.
//
// «Есть сеть» здесь — у сети по умолчанию есть выход в интернет. Проверку
// Android «интернет правда отвечает» не ждём: в сети, где она не проходит,
// а страницы открываются, красная плашка висела бы без причины, и это хуже,
// чем промолчать про Wi-Fi без интернета.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class Network {
  static const _channel = EventChannel('ru.gorodovye.app/network');

  /// Подмена для тестов: там канала нет, а плашку проверить надо.
  @visibleForTesting
  static Stream<bool>? debugSource;

  /// Подменена ли сеть — чтобы в тестах слушать только подменённую.
  static bool get substituted => debugSource != null;

  /// Первое значение — сразу при подписке, дальше — только перемены.
  ///
  /// В Телеграме (веб) канала Android нет — там сеть считается всегда
  /// доступной, и плашки «Нет сети» не бывает: без сети Телеграм не открыл
  /// бы приложение вовсе.
  static Stream<bool> changes() => (debugSource ??
          (kIsWeb
              ? Stream.value(true)
              : _channel.receiveBroadcastStream().map((v) => v == true)))
      .distinct();
}
