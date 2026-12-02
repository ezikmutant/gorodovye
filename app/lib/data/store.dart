// Что приложение помнит между запусками.
//
// Пройден ли онбординг, какие находки собраны, свои снимки из камеры,
// включён ли тайный слой и — только на стенде — кого из городовых
// перенесли к тебе для проверки.
//
// **Снапшот сюда не пишется никогда.** Он приезжает внутри сборки и
// перезаписывается целиком при выкатке; находки обязаны это пережить
// (`directives/directive_content_admin.md`). Смешать их в одном хранилище —
// однажды стереть человеку альбом.
//
// Сброс к стартовому состоянию — очистка данных приложения системой:
// `app/tool/reset.sh`, или кнопка на стенде внизу «О Городовых» (`clear`).
// В продукте кнопки «стереть всё» нет.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../telegram/telegram.dart';
import 'finds.dart';

class Store {
  Store._(this._prefs);

  final SharedPreferences _prefs;

  static const _onboardedKey = 'onboarded';
  static const _findsKey = 'finds';
  static const _movedKey = 'stand.moved';
  static const _photosKey = 'photos';
  static const _sleepingKey = 'ar.sleeping';
  static const _secretKey = 'secret.layer';
  static const _aboutSeenKey = 'about.seen';

  /// Открыть хранилище. `null` — хранить негде (тесты без плагина):
  /// приложение тогда живёт в памяти и ничего не теряет, кроме памяти.
  static Future<Store?> open() async {
    try {
      final store = Store._(await SharedPreferences.getInstance());
      if (Telegram.cloudReady) await store._pullCloud();
      return store;
    } catch (_) {
      return null;
    }
  }

  // ── облако Телеграма ──────────────────────────────────────────────────
  //
  // В Телеграме хранилище браузера ненадёжно: на iPhone система может
  // стереть его сама, и альбом пропал бы молча. Поэтому находки и пройденный
  // онбординг живут ещё и в облаке Телеграма — оно привязано к аккаунту
  // и одно на все устройства: собрал на телефоне — видно и на компьютере.
  //
  // Ключ на находку: `f_<id городового>` → миллисекунды. Так не упираемся
  // в 4096 знаков на значение, а ключей у бота — до 1024 на человека
  // (https://core.telegram.org/bots/webapps, CloudStorage).
  //
  // Облако главнее хранилища браузера, как только в него писали хоть раз
  // (метка `v`): иначе находка, убранная на одном устройстве, вернулась бы
  // с другого. Первый запуск с пустым облаком переносит туда то, что уже
  // было в браузере.

  static const _cloudMark = 'v';
  static const _cloudFind = 'f_';

  /// Что лежит в облаке сейчас: id → миллисекунды.
  final Map<String, String> _cloudFinds = {};

  Future<void> _cloudQueue = Future.value();

  Future<void> _pullCloud() async {
    Map<String, String>? cloud;
    try {
      cloud = await Telegram.cloudReadAll()
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
    if (cloud == null) return;
    if (!cloud.containsKey(_cloudMark)) {
      await _pushCloud();
      return;
    }
    final finds = [
      for (final e in cloud.entries)
        if (e.key.startsWith(_cloudFind) && int.tryParse(e.value) != null)
          Find(
            gorodovoyId: e.key.substring(_cloudFind.length),
            foundAt: DateTime.fromMillisecondsSinceEpoch(int.parse(e.value)),
          ),
    ];
    for (final f in finds) {
      _cloudFinds[f.gorodovoyId] = '${f.foundAt.millisecondsSinceEpoch}';
    }
    await _prefs.setString(_findsKey, _encodeFinds(finds));
    if (cloud[_onboardedKey] == '1') await _prefs.setBool(_onboardedKey, true);
  }

  /// Перенести в облако то, что лежит в браузере.
  Future<void> _pushCloud() async {
    await _syncCloudFinds(finds);
    if (onboarded) await Telegram.cloudSet(_onboardedKey, '1');
    await Telegram.cloudSet(_cloudMark, '1');
  }

  /// Привести облако к [finds]: дописать новые, стереть убранные.
  Future<void> _syncCloudFinds(List<Find> finds) async {
    final want = {
      for (final f in finds) f.gorodovoyId: '${f.foundAt.millisecondsSinceEpoch}',
    };
    for (final e in want.entries) {
      if (_cloudFinds[e.key] == e.value) continue;
      if (await Telegram.cloudSet('$_cloudFind${e.key}', e.value)) {
        _cloudFinds[e.key] = e.value;
      }
    }
    for (final id in [..._cloudFinds.keys]) {
      if (want.containsKey(id)) continue;
      if (await Telegram.cloudRemove('$_cloudFind$id')) _cloudFinds.remove(id);
    }
  }

  bool get onboarded => _prefs.getBool(_onboardedKey) ?? false;

  Future<void> markOnboarded() async {
    await _prefs.setBool(_onboardedKey, true);
    if (Telegram.cloudReady) Telegram.cloudSet(_onboardedKey, '1');
  }

  /// Открывали ли «О Городовых» хоть раз. До первого открытия кнопка на
  /// карте — с выглядывающим Городовым, после — обычный вопрос.
  bool get aboutSeen => _prefs.getBool(_aboutSeenKey) ?? false;

  Future<void> saveAboutSeen(bool seen) => _prefs.setBool(_aboutSeenKey, seen);

  /// Включён ли тайный слой. Жест на «О городовых» его зажигает и гасит,
  /// состояние переживает перезапуск: игрок делает жест один раз за игру,
  /// а не каждый раз, когда открыл приложение (`ds/patterns.md`).
  ///
  /// Находки от слоя не зависят: он показывает текст, а не выдаёт права.
  bool get secretLayer => _prefs.getBool(_secretKey) ?? false;

  Future<void> saveSecretLayer(bool on) => _prefs.setBool(_secretKey, on);

  /// Собранные находки. Дата хранится миллисекундами, а не строкой:
  /// строку однажды захочется поменять, а старые записи останутся.
  List<Find> get finds {
    final raw = _prefs.getString(_findsKey);
    if (raw == null) return const [];
    try {
      return [
        for (final item in jsonDecode(raw) as List)
          Find(
            gorodovoyId: item['id'] as String,
            foundAt: DateTime.fromMillisecondsSinceEpoch(item['at'] as int),
          ),
      ];
    } catch (_) {
      // Испорченная запись не должна ронять запуск. Пустой альбом
      // лучше, чем приложение, которое не открывается.
      return const [];
    }
  }

  /// Свои снимки из камеры, новые первыми. Сами файлы лежат в личной
  /// папке приложения; здесь — только список.
  List<MyPhoto> get photos {
    // В Телеграме камеры нет, и снимков тоже (`telegram/telegram.dart`).
    if (kIsWeb) return const [];
    final raw = _prefs.getString(_photosKey);
    if (raw == null) return const [];
    try {
      // Снимки, чьих файлов нет, пропускаем. Так бывает после
      // восстановления из облачной копии: список снимков в неё входит,
      // а сами файлы — нет, они больше лимита в 25 МБ
      // (`android/app/src/main/res/xml/backup_rules.xml`). Копии снимков
      // лежат в галерее телефона, пустых карточек в «Моих фото» быть
      // не должно.
      return [
        for (final item in jsonDecode(raw) as List)
          if (File(item['path'] as String).existsSync())
            MyPhoto(
              path: item['path'] as String,
              takenAt: DateTime.fromMillisecondsSinceEpoch(item['at'] as int),
              gorodovoyId: item['id'] as String?,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> savePhotos(List<MyPhoto> photos) => _prefs.setString(
        _photosKey,
        jsonEncode([
          for (final p in photos)
            {
              'path': p.path,
              'at': p.takenAt.millisecondsSinceEpoch,
              'id': p.gorodovoyId,
            },
        ]),
      );

  Future<bool> saveFinds(List<Find> finds) async {
    final ok = await _prefs.setString(_findsKey, _encodeFinds(finds));
    // Облако — вдогонку и без ожидания: находка уже записана в браузере,
    // а медленная сеть не должна показывать «Не удалось сохранить».
    // Записи идут по очереди: две находки подряд не должны спорить
    // за один и тот же ключ.
    if (Telegram.cloudReady) {
      _cloudQueue = _cloudQueue
          .then((_) => _syncCloudFinds(finds))
          .catchError((Object _) {});
    }
    return ok;
  }

  static String _encodeFinds(List<Find> finds) => jsonEncode([
        for (final f in finds)
          {'id': f.gorodovoyId, 'at': f.foundAt.millisecondsSinceEpoch},
      ]);

  /// Стенд: городовые, перенесённые на координаты тестировщика.
  Map<String, (double, double)> get moved {
    final raw = _prefs.getString(_movedKey);
    if (raw == null) return const {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          e.key as String: (
            ((e.value as List)[0] as num).toDouble(),
            ((e.value as List)[1] as num).toDouble(),
          ),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Стенд: забыть всё — онбординг, находки, переносы.
  Future<void> clear() async {
    await _prefs.remove(_onboardedKey);
    await _prefs.remove(_findsKey);
    await _prefs.remove(_movedKey);
    await _prefs.remove(_photosKey);
    await _prefs.remove(_sleepingKey);
    await _prefs.remove(_secretKey);
    await _prefs.remove(_aboutSeenKey);
  }

  /// Какой спящий городовой был в пустой камере в прошлый раз. Помнится
  /// и между запусками: следующий спящий обязан быть другим.
  int? get lastSleeping => _prefs.getInt(_sleepingKey);

  Future<void> saveLastSleeping(int variant) =>
      _prefs.setInt(_sleepingKey, variant);

  Future<void> saveMoved(Map<String, (double, double)> moved) =>
      _prefs.setString(
        _movedKey,
        jsonEncode({
          for (final e in moved.entries) e.key: [e.value.$1, e.value.$2],
        }),
      );
}
