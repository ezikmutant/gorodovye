// Телеграм в браузере: вызовы `window.gorodovye` из `web/gorodovye.js`.
// См. `telegram.dart`.

import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';

@JS('gorodovye.inside')
external bool _inside();

@JS('gorodovye.setBack')
external void _setBack(bool visible, JSFunction onTap);

@JS('gorodovye.openLink')
external bool _openLink(String url);

@JS('gorodovye.cloudReady')
external bool _cloudReady();

@JS('gorodovye.cloudReadAll')
external JSPromise<JSString?> _cloudReadAll();

@JS('gorodovye.cloudSet')
external JSPromise<JSBoolean> _cloudSet(String key, String value);

@JS('gorodovye.cloudRemove')
external JSPromise<JSBoolean> _cloudRemove(String key);

@JS('gorodovye.locationState')
external JSPromise<JSString> _locationState();

@JS('gorodovye.locationGet')
external JSPromise<JSString?> _locationGet();

@JS('gorodovye.locationSettings')
external void _locationSettings();

abstract final class Telegram {
  /// Открыто ли приложение внутри Телеграма. Та же страница в обычном
  /// браузере — `false`: так её проверяют на компьютере.
  static bool get inside {
    try {
      return _inside();
    } catch (_) {
      // Мост не загрузился — считаем, что Телеграма нет.
      return false;
    }
  }

  /// Кнопка «назад» в шапке Телеграма. Своей системной «назад» у веба
  /// нет, и без неё из шторки выходили бы только крестиком.
  static void setBack(bool visible, VoidCallback onTap) {
    if (!inside) return;
    _setBack(visible, (() => onTap()).toJS);
  }

  /// Открыть ссылку средствами Телеграма. `false` — Телеграма нет,
  /// открывать должен вызывающий.
  static bool openLink(Uri uri) => inside && _openLink(uri.toString());

  /// Есть ли облако: у Телеграма старше 6.9 его нет.
  static bool get cloudReady => inside && _cloudReady();

  /// Всё облако. `null` — не прочиталось.
  static Future<Map<String, String>?> cloudReadAll() async {
    final raw = (await _cloudReadAll().toDart)?.toDart;
    if (raw == null) return null;
    return (jsonDecode(raw) as Map).cast<String, String>();
  }

  static Future<bool> cloudSet(String key, String value) async =>
      (await _cloudSet(key, value).toDart).toDart;

  static Future<bool> cloudRemove(String key) async =>
      (await _cloudRemove(key).toDart).toDart;

  /// Геолокация Телеграма: 'none' (её нет — берём браузерную), 'off',
  /// 'granted', 'refused', 'ask'.
  static Future<String> locationState() async {
    if (!inside) return 'none';
    return (await _locationState().toDart).toDart;
  }

  /// Широта, долгота и радиус неуверенности. `null` — доступа нет.
  static Future<(double, double, double)?> locationGet() async {
    final raw = (await _locationGet().toDart)?.toDart;
    if (raw == null) return null;
    final d = jsonDecode(raw) as Map;
    return (
      (d['lat'] as num).toDouble(),
      (d['lon'] as num).toDouble(),
      (d['acc'] as num).toDouble(),
    );
  }

  static void locationSettings() => _locationSettings();
}
