// Статистика — AppMetrica (мобильная Яндекс Метрика), с 03.10.2026.
//
// **Ключ в коде не лежит**, как и ключ карты: приезжает через
// `--dart-define=APPMETRICA_KEY=…` из `_private!/appmetrica.key`
// (`app/tool/build.sh`). Нет ключа — статистики нет вовсе, приложение
// работает как работало.
//
// **Стенд не считается.** Проверки на столе — не живые люди, и их нажатия
// испортили бы картину.
//
// Что собираем — и что нет (`ds/patterns.md`, политика конфиденциальности):
//
// - сеансы, устройства, падения — AppMetrica считает сама;
// - события ниже — что человек делает в приложении, без личных данных;
// - **геолокацию не передаём** (`locationTracking: false`): где человек
//   ходит, статистике знать незачем;
// - **рекламный идентификатор не берём** (`advIdentifiersTracking: false`):
//   рекламы нет, и лишнего в анкетах магазинов не будет;
// - **тайный слой не отслеживаем** — это секрет игроков (автор, 03.10.2026).

import 'package:appmetrica_plugin/appmetrica_plugin.dart';
import 'package:flutter/foundation.dart';

import 'app_data.dart' show kStand;

const _key = String.fromEnvironment('APPMETRICA_KEY');

/// Подробный журнал AppMetrica в logcat — только для проверки доставки
/// (`app/tool/build.sh --metrica-logs`).
const _logs = bool.fromEnvironment('APPMETRICA_LOGS');

abstract final class Analytics {
  static bool _on = false;

  /// Поднять AppMetrica. Зовётся один раз до запуска приложения.
  /// Не вышло — приложение работает без статистики.
  static Future<void> start() async {
    if (_key.isEmpty || kStand) return;
    try {
      await AppMetrica.activate(const AppMetricaConfig(
        _key,
        locationTracking: false,
        advIdentifiersTracking: false,
        logs: _logs,
      ));
      _on = true;
    } catch (e) {
      debugPrint('[статистика] не поднялась: $e');
    }
  }

  static void _send(String name, [Map<String, Object>? attributes]) {
    if (!_on) return;
    AppMetrica.reportEventWithMap(name, attributes).catchError((_) {});
  }

  // ── карточка и находки ─────────────────────────────────────────────

  /// Открыл карточку городового. [from]: «карта», «альбом», «камера»
  /// (вернулся в карточку из камеры).
  static void cardOpened(String id, String from) =>
      _send('Карточка', {'городовой': id, 'откуда': from});

  /// Отметил находку. [how]: «рядом» — геолокация подтвердила,
  /// «поверить мне» — без подтверждения, «камера» — двойным тапом в кадре.
  static void found(String id, String how) =>
      _send('Находка', {'городовой': id, 'как': how});

  /// «Убрать» сразу после сбора в камере — собрал случайно.
  static void unfound(String id) => _send('Находка отменена', {'городовой': id});

  /// Нажал «Маршрут в Яндекс Картах».
  static void route(String id) => _send('Маршрут', {'городовой': id});

  /// «Показать на карте» в карточке.
  static void showOnMap(String id) =>
      _send('Показать на карте', {'городовой': id});

  /// Открыл фото места («Как выглядит») на весь экран.
  static void placePhoto(String id) => _send('Фото места', {'городовой': id});

  // ── камера и снимки ────────────────────────────────────────────────

  /// Открыл камеру. [from]: «карта» или «карточка».
  static void camera(String from) => _send('Камера', {'откуда': from});

  /// Не дал доступ к камере — показали «Камера выключена».
  static void cameraDenied() => _send('Камера без доступа');

  /// Развернул камеру. [front] — теперь фронтальная, селфи.
  static void flip(bool front) =>
      _send('Разворот камеры', {'на': front ? 'селфи' : 'основная'});

  /// Сделал снимок в камере. [id] — кто в кадре; пусто — никого.
  static void photo(String? id) =>
      _send('Снимок', {'городовой': id ?? 'никого'});

  /// Открыл свою галерею в камере.
  static void myPhotos() => _send('Мои фото');

  /// Поделился снимками. [from]: «камера», «мои фото», «просмотр»,
  /// «карточка».
  static void share(String from, int count) =>
      _send('Поделиться', {'откуда': from, 'сколько': count});

  /// Скачал снимки в галерею телефона.
  static void download(String from, int count) =>
      _send('Скачать', {'откуда': from, 'сколько': count});

  /// Удалил снимки из приложения.
  static void deletePhotos(String from, int count) =>
      _send('Удалить снимки', {'откуда': from, 'сколько': count});

  // ── карта, фильтры, навигация ──────────────────────────────────────

  /// Выбрал фильтр. [what]: «показывать», «коллекция», «сброс коллекций»,
  /// «сортировка», «даты». [where]: «карта» или «альбом».
  static void filter(String what, String value, String where) =>
      _send('Фильтр', {'что': what, 'значение': value, 'где': where});

  /// Нажал «Показать меня» на карте.
  static void showMe() => _send('Показать меня');

  /// Нажал «+» или «−» на карте.
  static void zoom(bool closer) =>
      _send('Зум', {'куда': closer ? 'ближе' : 'дальше'});

  /// Нажал кружок кластера. [count] — сколько городовых внутри.
  static void cluster(int count) => _send('Кластер', {'сколько': count});

  /// Переключил вкладку: «карта» или «находки».
  static void tab(String name) => _send('Вкладка', {'какая': name});

  /// Прошёл онбординг.
  static void onboardingDone() => _send('Онбординг пройден');

  /// Открыл «О Городовых».
  static void about() => _send('О Городовых');

  /// Открыл внешнюю ссылку. [where]: «история», «telegram», «политика»,
  /// «условия карт».
  static void link(String where) => _send('Ссылка', {'куда': where});
}
