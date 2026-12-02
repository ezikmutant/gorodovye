// Оболочка приложения: таб-бар и экран под ним.
//
// Таб-бар живёт **здесь, а не в экране**. Он общий: переключает вкладки и
// остаётся на месте, пока экраны меняются. Если бы каждый экран рисовал
// свой, они бы разъезжались по пикселю и мигали на переключении.
//
// Это ещё не навигация в полном смысле — стека переходов нет, «назад»
// некуда. Вкладки и переходы внутрь (находка → шторка) — разный механизм,
// и второй появится отдельно.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/content.dart';
import '../data/location.dart';
import '../ds/ds.dart';
import '../data/app_data.dart';
import 'about/about_screen.dart';
import 'ar/ar_screen.dart';
import 'find/find_sheet.dart';
import 'onboarding/onboarding_screen.dart';
import 'registry.dart';
import 'service/service_screen.dart';
import 'confetti.dart';
import '../data/media.dart';
import '../data/analytics.dart';
import '../telegram/telegram.dart';

/// Сколько экраны обязаны оставить снизу под таб-бар.
///
/// Держится здесь, потому что таб-бар рисует оболочка: экран о его высоте
/// сам знать не может, но обязан не спрятать под ним свой последний ряд.
/// Системную панель сюда не закладываем — её высоту экран берёт у
/// `MediaQuery` сам, она у каждого телефона своя.
abstract final class Navbar {
  static const height = Space.s64;

  /// От таб-бара вниз до системной панели.
  ///
  /// В вебе (Телеграм) выше на строку Яндекса. Веб-карта ставит
  /// у нижнего края копирайт, «Открыть в Яндекс Картах» и логотип, и таб-бар
  /// их закрывал. Двигаем таб-бар, а не их: у логотипа своё место, приложение
  /// его не назначает (то же правило, что у MapKit, — `yandex_layer.dart`).
  /// 34 — строка Яндекса вместе с её отступом от края, замерено в Chrome
  /// 12.10.2026. Таб-бар общий, поэтому поднят на всех вкладках, а не только
  /// на карте: прыгать между ними он не должен.
  static const gapBelow = kIsWeb ? _yandexStrip + Space.s8 : Space.s16;
  static const _yandexStrip = 34.0;

  /// От таб-бара вверх до содержимого экрана.
  static const gapAbove = Space.s16;

  /// Полный резерв снизу, без системной панели.
  static const reserve = height + gapBelow + gapAbove;
}

/// Ручка оболочки для экранов: попросить показать другую вкладку.
///
/// Нужна ровно там, где переход рисован в макете: кнопка «Посмотреть
/// на карте» в пустом альбоме (`325:421`). Экран не лезет в состояние
/// оболочки напрямую — он просит, а решает `AppShell`.
///
/// Это **не** роутер и не стек переходов. Вкладок две, история между ними
/// не копится: вернуться на карту с карты некуда.
class Shell extends InheritedWidget {
  const Shell({
    super.key,
    required this.go,
    required this.openFind,
    required this.openAbout,
    required this.openAr,
    required this.explainCamera,
    required this.askCamera,
    required this.celebrate,
    this.focus,
    this.focusSeq = 0,
    required super.child,
  });

  /// Открыть «О Городовых» поверх текущего экрана.
  final VoidCallback openAbout;

  /// Открыть камеру. Разрешение к этому моменту уже спросили.
  final VoidCallback openAr;

  /// В камере отказали — объяснить экраном «Камера выключена».
  final VoidCallback explainCamera;

  /// Открыть камеру, спросив доступ: разрешили — камера (и шторка, если
  /// открыта, уходит — камера живёт под ней), отказали — «Камера выключена».
  final VoidCallback askCamera;

  /// Конфетти из точки [Offset] — находка. Играет поверх всего, включая
  /// шторку и камеру.
  final ValueChanged<Offset> celebrate;

  /// На кого навести камеру карты — после «Показать на карте» в шторке.
  final Gorodovoy? focus;

  /// Номер просьбы навести: растёт с каждым нажатием.
  final int focusSeq;

  final ValueChanged<DsTab> go;

  /// Открыть шторку городового поверх текущего экрана.
  ///
  /// Шторка живёт в оболочке, а не в экране: она накрывает и таб-бар тоже,
  /// а экран про таб-бар ничего не знает. Найден городовой или нет, шторка
  /// узнаёт сама из слоя данных — там же это и меняется кнопкой «Нашёл!».
  final ValueChanged<Gorodovoy> openFind;

  /// Оболочка, если она есть. Экраны живут и вне неё — в каталоге.
  static Shell? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Shell>();

  static Shell of(BuildContext context) {
    final shell = context.dependOnInheritedWidgetOfExactType<Shell>();
    assert(shell != null, 'Shell нет в дереве — экран вне AppShell');
    return shell!;
  }

  @override
  bool updateShouldNotify(Shell old) => focusSeq != old.focusSeq;
}

/// Экран отказа поверх всего: геолокация или камера.
enum _Service { geo, camera }

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialTab = DsTab.map});

  /// С какой вкладки начать. Всегда с карты — она главный экран
  /// (`ds/screens/map.md`). Раньше обычный запуск открывал альбом, а карту —
  /// только после онбординга; автор, 05.10.2026: «по умолчанию должна
  /// открываться карта, а открываются находки. Баг».
  final DsTab initialTab;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late DsTab _tab = widget.initialTab;

  /// Что открыто поверх экрана. `null` — ничего.
  Gorodovoy? _sheet;

  /// Открыта ли «О Городовых».
  bool _about = false;

  /// Открыта ли камера (`Screen/ARView`).
  bool _ar = false;

  /// Из чьей шторки открыли камеру. Закрыли камеру — возвращаемся в эту
  /// шторку, а не на карту: иначе человек теряется, где он был (автор,
  /// 11.09.2026: «дизориентирует»). `null` — камеру открыли с карты.
  Gorodovoy? _arFrom;

  /// Открытый экран отказа. `null` — нет.
  _Service? _service;

  /// Последнее увиденное число отказов в геолокации. `null` — ещё не
  /// смотрели: оболочка, собранная заново, старый отказ не показывает.
  int? _seenRefusals;

  /// Залпы конфетти, которые сейчас играют. Каждый убирает себя сам.
  final List<(int, Offset)> _bursts = [];
  int _burstSeq = 0;

  /// Наводка карты после «Показать на карте».
  Gorodovoy? _focus;
  int _focusSeq = 0;
  final _sheetKey = GlobalKey<FindSheetState>();
  final _arKey = GlobalKey<ArScreenState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Сказать системе, перехватываем ли мы «назад» прямо сейчас.
  ///
  /// **Без этого перехват не работает вовсе, и проверено это на телефоне.**
  /// Начиная с Android 15 у приложений включён «предсказуемый назад»:
  /// система заранее спрашивает, есть ли кому обработать жест, и если
  /// ответа «да» не было — закрывает приложение сама, не дойдя до Dart.
  /// [didPopRoute] в этом случае просто не вызывается.
  ///
  /// Обычно это делает навигатор, считая свой стек. Навигатора у нас нет
  /// (`registry.dart`), поэтому за него отвечает оболочка: открыт слой —
  /// «да», нет слоя — «нет». Ответить «да» всегда нельзя: тогда из
  /// приложения не выйти кнопкой «назад».
  ///
  /// В Телеграме системной «назад» нет — там та же правда показывается
  /// кнопкой «назад» в шапке Телеграма (`telegram/telegram.dart`).
  void _tellSystemAboutBack() {
    final layer = _sheet != null || _about || _ar || _service != null;
    SystemNavigator.setFrameworkHandlesBack(layer);
    Telegram.setBack(layer, didPopRoute);
  }

  /// Системная кнопка «назад» на Android.
  ///
  /// Обработать её обязательно: `WidgetsApp` собран без навигатора —
  /// экранов-маршрутов у нас нет, — и необработанная «назад» просто
  /// выкидывает человека из приложения. Прямо из открытой шторки.
  ///
  /// `PopScope` здесь не годится: он ищет маршрут, а маршрута нет.
  /// Наблюдатель за биндингом работает и без навигатора.
  @override
  Future<bool> didPopRoute() async {
    // Верхний слой закрывается первым. Слоёв пока один; появится второй
    // (просмотр снимка) — он закроется раньше шторки, потому что спросят
    // сначала его.
    if (_service != null) {
      _closeService();
      return true;
    }
    if (_about) {
      _closeAbout();
      return true;
    }
    if (_sheet != null) {
      _sheetKey.currentState?.close();
      return true;
    }
    // Камера под шторкой: из неё собирают, и шторка находки открывается
    // поверх. Сначала закрывается шторка, потом камера.
    if (_ar) {
      // Открытый просмотр своих снимков закрывается раньше камеры.
      if (_arKey.currentState?.closeViewer() ?? false) return true;
      _closeAr();
      return true;
    }
    // Не наш случай — пусть система закрывает приложение.
    return false;
  }

  /// На какой пропаже сети плашку «Нет сети» смахнули — по вкладкам.
  ///
  /// Номер, а не отметка «смахнута»: пропала снова — это новая новость.
  /// Сбрасывать отметку по возвращению сети ненадёжно: сеть может мигнуть
  /// быстрее кадра, оболочка возвращения не увидит, и плашка не вернулась бы
  /// (поймано тестом 11.09.2026).
  final Map<DsTab, int> _offlineDismissed = {};

  /// Системный сбой над таб-баром, если он есть. Один за раз: несохранённая
  /// находка важнее отсутствия сети — сеть вернётся сама, а находка нет.
  Widget? _toast(AppData data) {
    if (data.saveFailed) {
      return DsToastError(
        key: const ValueKey('save-failed'),
        message: M.saveFailed,
        onAction: data.retrySave,
        onDismiss: data.dismissSaveFailed,
      );
    }
    final tab = _tab;
    final episode = data.offlineEpisode;
    if (data.online || _offlineDismissed[tab] == episode) return null;
    return DsToastError(
      // Ключ по вкладке и пропаже: на другой вкладке своя новость, и плашка
      // приезжает заново, а не меняет текст на месте.
      key: ValueKey('offline-${tab.name}-$episode'),
      message: tab == DsTab.map ? M.offlineMap : M.offlineAlbum,
      // Плашка о состоянии, а не о событии: сама не гаснет, пока сети нет.
      // Смахнуть можно всегда.
      persistent: true,
      onDismiss: () => setState(() => _offlineDismissed[tab] = episode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = screens.firstWhere((s) => s.tab == _tab);
    return Shell(
      go: _show,
      openFind: _openFind,
      openAbout: _openAbout,
      openAr: _openAr,
      explainCamera: _explainCamera,
      askCamera: _askCamera,
      celebrate: _celebrate,
      focus: _focus,
      focusSeq: _focusSeq,
      child: Stack(
        children: [
          // Экран пересоздаётся при смене вкладки — `KeyedSubtree` с ключом
          // по вкладке. Иначе Flutter переиспользовал бы состояние соседнего
          // экрана: открытая панель фильтров карты «переехала» бы в альбом.
          //
          // Перекрёстное затухание вместо подмены кадром. Резкая подмена
          // читается как сбой, особенно когда переход случился не от тапа
          // по табу, а от кнопки внутри шторки: человек нажал «Показать
          // на карте», и экран под ним моргнул (автор, 2026-09-09).
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: Motion.reveal,
              switchInCurve: Motion.easeReveal,
              switchOutCurve: Motion.easeReveal,
              // Оба экрана лежат друг на друге, а не сдвигаются: вкладки
              // равноправны, и «вперёд-назад» между ними не бывает.
              // Сдвиг обещал бы иерархию, которой нет.
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topLeft,
                children: [...previous, if (current != null) current],
              ),
              child: KeyedSubtree(
                key: ValueKey(entry.id),
                child: entry.build(context),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            // Зазор отмеряется **от системной панели**, а не от края экрана:
            // на Galaxy S25 с трёхкнопочной навигацией она 48 точек, с
            // жестами около 24. Координата из макета сюда не переносится.
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: Navbar.gapBelow),
                child: Align(
                  child: DsNavbar(
                    active: _tab,
                    onChanged: _show,
                  ),
                ),
              ),
            ),
          ),
          // Системные сбои — над таб-баром (Figma `Service/Карта без сети`,
          // `Service/Альбом без сети`). Ниже камеры и шторки: слои их
          // накрывают, у шторки плашка своя.
          if (_toast(AppData.of(context)) case final toast?)
            Positioned(
              left: Space.s16,
              right: Space.s16,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  // Не прилипает к таб-бару: зазор space-16, иначе плашка
                  // и панель читаются одним блоком (`ds/components.md`).
                  padding: const EdgeInsets.only(
                    bottom: Navbar.gapBelow + Navbar.height + Space.s16,
                  ),
                  child: toast,
                ),
              ),
            ),
          // Камера — слой над вкладками и таб-баром, но **под** шторкой:
          // тап по фигурке собирает её и открывает шторку находки поверх.
          if (_ar)
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Motion.reveal,
                curve: Motion.easeReveal,
                builder: (context, t, child) =>
                    Opacity(opacity: t, child: child),
                child: ArScreen(key: _arKey, onClose: _closeAr),
              ),
            ),
          // Шторка поверх всего, включая таб-бар: она слой, а не экран.
          if (_sheet case final who?)
            Positioned.fill(
              child: FindSheet(
                key: _sheetKey,
                who: who,
                onClose: () {
                  setState(() => _sheet = null);
                  _tellSystemAboutBack();
                },
                // «Показать на карте»: шторка уходит, под ней остаётся
                // карта. Переключить вкладку **до** закрытия нельзя —
                // человек увидел бы, как альбом подменяется картой
                // за полупрозрачной шторкой.
                // И камера карты наводится на эту фигурку крупным планом,
                // а не просто открывается вкладка (автор, 10.09.2026).
                onShowOnMap: () {
                  Analytics.showOnMap(who.id);
                  _sheetKey.currentState?.close();
                  setState(() {
                    _focus = who;
                    _focusSeq++;
                  });
                  _show(DsTab.map);
                },
              ),
            ),
          // «О Городовых» — поверх всего, как шторка: закрывается
          // крестиком и системной «назад».
          if (_about)
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Motion.reveal,
                curve: Motion.easeReveal,
                builder: (context, t, child) =>
                    Opacity(opacity: t, child: child),
                child: AboutScreen(onClose: _closeAbout),
              ),
            ),
          // Конфетти — над шторкой и камерой, откуда нажимали. Пальцы
          // не ловит: праздник не мешает нажать дальше.
          for (final (id, at) in _bursts)
            Positioned.fill(
              key: ValueKey('burst-$id'),
              child: IgnorePointer(
                child: ConfettiBurst(
                  at: at,
                  onDone: () =>
                      setState(() => _bursts.removeWhere((b) => b.$1 == id)),
                ),
              ),
            ),
          // Экран отказа — выше всего. Приходит и уходит затуханием, а не
          // подменой кадра: и открытие, и закрытие без рывка.
          Positioned.fill(
            child: IgnorePointer(
              ignoring: _service == null,
              child: AnimatedSwitcher(
                duration: Motion.reveal,
                switchInCurve: Motion.easeReveal,
                switchOutCurve: Motion.easeReveal,
                child: switch (_service) {
                  null => const SizedBox.shrink(key: ValueKey('no-service')),
                  _Service.geo => ServiceScreen.geo(
                      key: const ValueKey('service-geo'),
                      onSettings: Location.canOpenSettings
                          ? Location.openSettings
                          : null,
                      onEscape: () {
                        _closeService();
                        _show(DsTab.map);
                      },
                    ),
                  _Service.camera => ServiceScreen.camera(
                      key: const ValueKey('service-camera'),
                      onSettings: openAppSettings,
                      onEscape: _closeService,
                    ),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openAr() {
    setState(() => _ar = true);
    _tellSystemAboutBack();
  }

  void _closeAr() {
    final back = _arFrom;
    _arFrom = null;
    setState(() => _ar = false);
    // Пришли из шторки — туда и возвращаемся: камера тает, шторка
    // выезжает снова.
    if (back != null) {
      Analytics.cardOpened(back.id, 'камера');
      _openFind(back);
      return;
    }
    _tellSystemAboutBack();
  }

  void _openAbout() {
    Analytics.about();
    // Открыли хоть раз — кнопка на карте становится обычной.
    AppData.of(context).setAboutSeen(true);
    setState(() => _about = true);
    _tellSystemAboutBack();
  }

  void _closeAbout() {
    setState(() => _about = false);
    _tellSystemAboutBack();
  }

  Future<void> _askCamera() async {
    PermissionStatus status;
    try {
      status = await Permission.camera.request();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!status.isGranted) {
      Analytics.cameraDenied();
      _explainCamera();
      return;
    }
    // Из шторки: она уезжает вниз, под ней проявляется камера.
    final from = _sheet;
    Analytics.camera(from != null ? 'карточка' : 'карта');
    if (from != null) _sheetKey.currentState?.close();
    _openAr();
    _arFrom = from;
  }

  void _explainCamera() {
    setState(() => _service = _Service.camera);
    _tellSystemAboutBack();
  }

  void _closeService() {
    setState(() => _service = null);
    _tellSystemAboutBack();
  }

  /// Конфетти. При системном «уменьшить движение» его нет вовсе:
  /// разлёт частиц по экрану — ровно то движение, которое просили убрать.
  void _celebrate(Offset at) {
    if (Motion.stilled(context)) return;
    setState(() => _bursts.add((_burstSeq++, at)));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final data = AppData.of(context);
    final refusals = data.locationRefusals;
    final seen = _seenRefusals;
    _seenRefusals = refusals;
    var changed = false;
    if (seen != null && refusals > seen && _service == null) {
      _service = _Service.geo;
      changed = true;
    }
    // Доступ вернули в настройках — объяснять больше нечего.
    if (_service == _Service.geo && data.locationGranted) {
      _service = null;
      changed = true;
    }
    if (changed) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _tellSystemAboutBack());
    }
  }

  /// Вернулись из настроек — проверить, не дали ли доступ.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    switch (_service) {
      case _Service.geo:
        AppData.of(context).recheckLocation();
      case _Service.camera:
        _recheckCamera();
      case null:
        break;
    }
  }

  /// Камеру разрешили в настройках — экран отказа уходит, и сразу
  /// открывается камера: человек шёл именно туда.
  Future<void> _recheckCamera() async {
    try {
      if (!(await Permission.camera.status).isGranted) return;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _service = null;
      _ar = true;
    });
    _tellSystemAboutBack();
  }

  void _show(DsTab tab) {
    if (tab == _tab) return;
    Analytics.tab(tab == DsTab.map ? 'карта' : 'находки');
    setState(() => _tab = tab);
  }

  void _openFind(Gorodovoy who) {
    // Открыл шторку — его тяжёлое качается сразу, включая фигурку для
    // камеры: раз интересуется, скорее всего туда и пойдёт.
    final snapshot = AppData.of(context).snapshot;
    if (snapshot != null) {
      MediaStore.instance.prefetch(who.heavyFor(snapshot));
    }
    setState(() => _sheet = who);
    _tellSystemAboutBack();
  }
}

/// Корень после загрузки: онбординг при первом входе, дальше — оболочка.
///
/// Пройден ли онбординг, помнит хранилище; пока оно не прочитано,
/// показывается пустой белый экран, а не мигающий онбординг, который
/// тут же сменится альбомом. Заставку с городовым рисует только система
/// при запуске, фон у неё белый — смена на пустой белый экран не видна
/// (автор, 12.09.2026: «белая заставка, рыжий городовой и только
/// системная»).
class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  @override
  Widget build(BuildContext context) {
    final data = AppData.of(context);
    final onboarded = data.onboarded;
    return AnimatedSwitcher(
      duration: Motion.reveal,
      child: switch (onboarded) {
        null =>
          const ColoredBox(key: ValueKey('loading'), color: S.surfaceDefault),
        false => OnboardingScreen(
            key: const ValueKey('onboarding'), onDone: data.onOnboarded),
        true => AppShell(
            key: const ValueKey('shell'),
            initialTab: DsTab.map,
          ),
      },
    );
  }
}
