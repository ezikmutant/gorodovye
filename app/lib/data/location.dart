// Где сейчас человек.
//
// Нужно ровно для одного решения: какую кнопку показать в шторке.
// Стоит внутри радиуса городового — «Нашёл!». Не стоит или телефон не знает,
// где он, — «Я нашел, поверить мне» с подзаголовком «По GPS городовой
// далеко» (`ds/patterns.md`, «Кнопки взаимоисключающие»).
//
// **Нет доступа — не поломка.** Человек мог отказать, GPS мог не поймать
// спутники во дворе-колодце. Продукт в этом случае не запирается: он верит
// на слово, просто честно говорит, что проверить не смог.

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';

import '../telegram/telegram.dart';

/// Чем кончилась просьба о доступе к геолокации.
enum LocationAccess {
  granted,

  /// Отказал только что: окно системы было, человек ответил «нет».
  refusedNow,

  /// Отказано раньше — окна больше не будет, вернуть можно только
  /// в настройках.
  refused,

  /// Геолокация выключена на телефоне целиком.
  off,
}

/// Точка, где стоит человек.
class Here {
  const Here(this.lat, this.lon, this.accuracyM);

  final double lat;
  final double lon;

  /// Радиус неуверенности, метры. Во дворах бывает и сто.
  final double accuracyM;
}

abstract final class Location {
  /// Попросить доступ к геолокации и сказать, чем кончилось.
  ///
  /// Спрашивает систему один раз: если человек уже ответил «нет навсегда»,
  /// повторного окна не будет, и это правильно — выпрашивать приложение
  /// не должно (`ds/screens/service.md`, «Гео запрещено»). [ask] `false` —
  /// только проверить, без окна: так смотрят после возврата из настроек.
  static Future<LocationAccess> ensure({bool ask = true}) async {
    // В Телеграме — его собственная геолокация, если она есть (с версии
    // 8.0): браузерная внутри Телеграма на части телефонов не спрашивает
    // доступ вовсе. Нет её — ниже обычная браузерная.
    final tg = await Telegram.locationState();
    if (tg != 'none') {
      _telegram = true;
      switch (tg) {
        case 'granted':
          return LocationAccess.granted;
        case 'off':
          return LocationAccess.off;
        case 'refused':
          return LocationAccess.refused;
      }
      if (!ask) return LocationAccess.refused;
      // Первый запрос координат сам показывает окно доступа.
      return await Telegram.locationGet() != null
          ? LocationAccess.granted
          : LocationAccess.refusedNow;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationAccess.off;
      }
      final permission = await Geolocator.checkPermission();
      if (_granted(permission)) return LocationAccess.granted;
      if (permission == LocationPermission.denied && ask) {
        return _granted(await Geolocator.requestPermission())
            ? LocationAccess.granted
            : LocationAccess.refusedNow;
      }
      return LocationAccess.refused;
    } catch (_) {
      // Плагина нет (тесты, веб) — считаем, что доступа нет.
      return LocationAccess.refused;
    }
  }

  static bool _granted(LocationPermission p) =>
      p == LocationPermission.always || p == LocationPermission.whileInUse;

  /// Открыть настройки, откуда доступ возвращается: геолокация выключена
  /// на телефоне целиком — системные, отказано приложению — его страницу.
  static Future<void> openSettings() async {
    if (_telegram) {
      Telegram.locationSettings();
      return;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Geolocator.openLocationSettings();
        return;
      }
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  /// Поток координат. Шаг пять метров: чаще дёргать экран незачем,
  /// радиус находки у самых тесных городовых — сорок.
  static Stream<Here> watch() => _telegram ? _watchTelegram() : _watchDevice();

  /// Геолокация Телеграма отвечает только по запросу, потока у неё нет —
  /// спрашиваем раз в пять секунд. Чаще незачем: идут пешком.
  static Stream<Here> _watchTelegram() async* {
    while (true) {
      final at = await Telegram.locationGet();
      if (at != null) yield Here(at.$1, at.$2, at.$3);
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }

  /// Есть ли куда вести за доступом. В браузере своих настроек нет —
  /// только у Телеграма с его геолокацией (8.0+).
  static bool get canOpenSettings => !kIsWeb || _telegram;

  /// Берём ли геолокацию у Телеграма. Решается в [ensure].
  static bool _telegram = false;

  static Stream<Here> _watchDevice() => Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).map((p) => Here(p.latitude, p.longitude, p.accuracy));

  /// Расстояние по поверхности Земли, метры.
  static double distanceM(double lat1, double lon1, double lat2, double lon2) =>
      Geolocator.distanceBetween(lat1, lon1, lat2, lon2);
}
