// Экран «Карта» — главная сцена продукта.
//
// **Макет:** `Screen/Map` `323:7274`, фильтры открыты — `474:5221`.
// Решения — `ds/screens/map.md`.
//
// **Картография — слот, а не заглушка.** В макете `MapCanvas` тоже слот:
// настоящая карта приедет из SDK, и это отдельный разговор — сторонний
// пакет, ключ, разрешения на геолокацию. Здесь под ней ровное поле, чтобы
// было видно, как ложится интерфейс поверх.
//
// **Маркеры настоящие, картография — нет.** Городовые приезжают из
// снапшота, со своими координатами, и разложены по ним. Но раскладывает
// их не карта, а этот экран: без SDK проекции нет, есть прямоугольник.
// Что по такому экрану **можно** проверить — как выглядит маркер, как он
// нажимается, что открывается по тапу, как работает фильтр. Чего **нельзя** —
// как маркеры лягут на настоящую Москву и когда их придётся сворачивать
// в кластеры (`ds/screens/map.md`).

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/app_data.dart';
import '../../data/content.dart';
import '../../ds/ds.dart';
import '../shell.dart';
import 'parts/about_button.dart';
import 'parts/map_glyphs.dart';
import 'map_layer.dart';
import '../../data/snapshot_image.dart';
import '../../data/analytics.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

/// Зазор от строки состояния до ряда кнопок поверх карты.
const topGap = Space.s12;

class _MapScreenState extends State<MapScreen> {
  static const _statuses = ['Все', 'Найдено', 'Не найдено'];

  String _status = _statuses.first;

  /// Ручка карты. Пусто — карта ещё не создана либо её нет вовсе.
  MapHandle? _map;

  /// Стенд: время последних нажатий на «показать меня».
  final _standTaps = <DateTime>[];
  String? _standNote;

  @override
  void initState() {
    super.initState();
  }

  Future<void> _askCamera() async {
    try {
      final status = await Permission.camera.request();
      if (!mounted) return;
      // Разрешили — открываем камеру. Отказали — «Камера выключена»:
      // говорим прямо, а не прячем кнопку. Решение 10.09.2026 убирать её
      // отменено автором 11.09.2026: пропавшая кнопка ничего не объясняет.
      if (status.isGranted) {
        Analytics.camera('карта');
        Shell.of(context).openAr();
      } else {
        Analytics.cameraDenied();
        Shell.of(context).explainCamera();
      }
    } catch (_) {}
  }

  /// Стенд: пять нажатий на «показать меня» за две секунды переносят
  /// случайного ненайденного городового к тебе. Иначе «Нашёл!» и «Я на
  /// месте» не проверить, не обходя весь город.
  ///
  /// Только со `--dart-define=stand=true`; в обычной сборке ветки нет.
  void _standTap(AppData data) {
    final now = DateTime.now();
    // Уже перенесли и подпись ещё висит — каждое следующее нажатие
    // приводит нового, а прежний возвращается на своё место (автор,
    // 11.09.2026). Пять нажатий нужны только чтобы начать.
    final armed = _standNote != null;
    _standTaps
      ..removeWhere((t) => now.difference(t) > const Duration(seconds: 2))
      ..add(now);
    if (!armed && _standTaps.length < 5) return;
    _standTaps.clear();
    final name = data.moveToMe();
    final seq = ++_standSeq;
    setState(() => _standNote = name == null
        ? 'стенд: телефон не знает, где ты'
        : 'стенд: «$name» теперь рядом с тобой · тапни ещё — придёт другой');
    // Гаснет только своя подпись: новое нажатие продлевает окно.
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted && seq == _standSeq) setState(() => _standNote = null);
    });
  }

  /// Номер последней подписи стенда — чтобы старый таймер не погасил новую.
  int _standSeq = 0;

  /// Показать подпись стенда на три секунды.
  void _standSay(String text) {
    final seq = ++_standSeq;
    setState(() => _standNote = text);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && seq == _standSeq) setState(() => _standNote = null);
    });
  }

  final _picked = <String>{};
  bool _open = false;

  static const _pad = Space.s16;

  /// Точка на кнопке: что-то отобрано. Выбранная «ОА» при выключенном
  /// тайном слое не считается — чипа нет, и прятать по нему нечего.
  bool _applied(AppData data) =>
      _status != _statuses.first || _activeSets(data).isNotEmpty;

  /// Чипы «Коллекций» при нынешнем тайном слое.
  List<String> _setOptions(AppData data) =>
      setOptions(data.snapshot?.gorodovye ?? const <Gorodovoy>[],
          secretLayer: data.secretLayer);

  /// Выбранные коллекции, у которых сейчас есть чип.
  Set<String> _activeSets(AppData data) {
    final options = _setOptions(data);
    return _picked.where(options.contains).toSet();
  }

  /// Городовые, прошедшие фильтр «Показывать».
  ///
  /// Отбор настоящий: он читает и снапшот, и находки. Фильтр, который
  /// зажигает точку на кнопке, но ничего не прячет, — худшее из состояний:
  /// человек считает, что настроил, а видит всё то же.
  List<Gorodovoy> _visible(AppData data) => [
        for (final who in _inCollections(data))
          if (_passes(_status, who, data)) who,
      ];

  bool _passes(String status, Gorodovoy who, AppData data) => switch (status) {
        'Найдено' => data.finds.has(who.id),
        'Не найдено' => !data.finds.has(who.id),
        _ => true,
      };

  /// Городовые, прошедшие фильтр «Коллекции». Ничего не выбрано — все.
  ///
  /// Числа в «Показывать» считаются отсюда же, что и маркеры: иначе строка
  /// обещала бы «Найдено 3», а карта показывала бы другое (автор,
  /// 29.09.2026: считать внутри выбранных коллекций).
  List<Gorodovoy> _inCollections(AppData data) {
    final options = _setOptions(data);
    return [
      for (final who in data.snapshot?.gorodovye ?? const <Gorodovoy>[])
        if (inSets(who, _picked,
            options: options, secretLayer: data.secretLayer))
          who,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.of(context);
    return ColoredBox(
      // Под картой — салатовое поле. Видно его только там, где карты нет:
      // пока не собрана с ключом MapKit. Цвет литералом, а не токеном:
      // заводить токен под то, что исчезнет вместе с заглушкой, значит
      // оставить его в системе навсегда.
      color: const Color(0xFFB7DFA6),
      child: Stack(
        children: [
          // Настоящая картография, если приложение собрано с ключом.
          // Иначе — маркеры по координатам поверх салатового поля:
          // взаимное расположение видно, расстояния врут.
          Positioned.fill(
            child: mapAvailable
                ? YandexLayer(
                    focus: Shell.of(context).focus,
                    focusSeq: Shell.of(context).focusSeq,
                    here: data.here,
                    gorodovye: _visible(data),
                    isFound: data.finds.has,
                    secretLayer: data.secretLayer,
                    onTap: (who) {
                      Analytics.cardOpened(who.id, 'карта');
                      Shell.of(context).openFind(who);
                    },
                    onReady: (handle) => setState(() => _map = handle),
                    // Карта кончается у системной панели, а не у края
                    // экрана: иначе её нижняя полоса вместе с логотипом
                    // Яндекса уезжает под чужой интерфейс, а прятать
                    // логотип лицензия не разрешает.
                    bottomInset: MediaQuery.paddingOf(context).bottom,
                  )
                : _markers(context, data),
          ),
          if (_open)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _open = false),
              ),
            ),
          // Зум и «показать меня» — у правого края, **по вертикали
          // посередине экрана** (автор, 10.09.2026). Там их достаёт большой
          // палец правой руки, и они не спорят ни с верхним рядом, ни
          // с таб-баром.
          //
          // Не в `TopControls`: там ряд про продукт — что это, камера,
          // фильтры, — а эти три про саму картографию.
          if (_map != null)
            Positioned(
              right: _pad,
              top: 0,
              bottom: 0,
              child: Center(child: _mapControls(_map!, data)),
            ),
          if (_standNote != null)
            Positioned(
              left: _pad,
              right: _pad,
              bottom: Navbar.reserve + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: S.surfaceDefault,
                    borderRadius: BorderRadius.circular(Radii.full),
                    boxShadow: Shadows.md,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: Space.s16, vertical: Space.s8),
                    child: Text(_standNote!,
                        style: T.bodySm.copyWith(color: S.textAccent)),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                // Ряд кнопок — на 12 под строкой состояния, как крестик
                // на «О Городовых» и в камере. Было 24, и при переходе
                // между экранами круглые кнопки прыгали вниз (автор,
                // 01.10.2026).
                padding: const EdgeInsets.fromLTRB(_pad, topGap, _pad, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _controls(data),
                    const SizedBox(height: Space.s8),
                    // Панель прижата к правому краю своей кнопки и
                    // разворачивается оттуда же.
                    DsPopover(open: _open, child: _panel(data)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `TopControls` (`227:1625`): помощь, включить камеру, фильтры.
  ///
  /// Кнопки **плотные, не стеклянные**: карта — пёстрый фон, по которому
  /// надо попадать пальцем, и стекло на картографии теряет границу кнопки
  /// (`ds/screens/map.md`). Стекло остаётся только на камере.
  Widget _controls(AppData data) => SizedBox(
        height: Sizes.touchMin,
        child: Row(
          children: [
            // «О Городовых» (`404:3075`) — слоем поверх карты. Пока справку
            // ни разу не открывали — своя кнопка с выглядывающим Городовым
            // (`920:5866`); после — обычный вопрос. Внимание к справке
            // нужно новичку, постоянному оно мешает (автор, 01.10.2026).
            // Смена идёт под открытым экраном «О Городовых», поэтому
            // мягкая: тот, кто вернулся, застаёт уже спокойную кнопку.
            //
            // Стенд: долгое нажатие возвращает и снимает отметку.
            GestureDetector(
              onLongPress: kStand
                  ? () {
                      data.setAboutSeen(!data.aboutSeen);
                      _standSay(data.aboutSeen
                          ? 'стенд: «О Городовых» уже открывали'
                          : 'стенд: «О Городовых» ещё не открывали');
                    }
                  : null,
              child: AnimatedSwitcher(
                duration: Motion.popIn,
                child: data.aboutSeen
                    ? DsIconButton(
                        key: const ValueKey('about-plain'),
                        icon: DsIconName.question,
                        // Крупный вопрос, как у кнопки с Городовым: китовый
                        // рядом с фильтрами читался мелким.
                        glyph: const AboutQuestion(),
                        type: DsIconButtonType.secondary,
                        size: DsIconButtonSize.sm,
                        onPressed: () => Shell.of(context).openAbout(),
                      )
                    : AboutButton(
                        key: const ValueKey('about-peek'),
                        onPressed: () => Shell.of(context).openAbout(),
                      ),
              ),
            ),
            // Один распор, а не два: «Включить камеру» **прижата к кнопке
            // фильтров**, зазор 8. Двумя распорами она вставала бы по центру
            // строки, и на макете (`323:7274`) это видно сразу — там она
            // у правого края.
            const Spacer(),
            // В Телеграме камеры нет (`telegram/telegram.dart`).
            if (!kIsWeb) ...[
              DsButton(
                label: 'Включить камеру',
                icon: DsIconName.camera,
                type: DsButtonType.secondary,
                // Белая, а не бежевая: так перекрашен инстанс в макете
                // (`323:7274`, снято пипеткой — #FFFFFF). Бежевая вторичная
                // остаётся китом и живёт, например, на шторке «Отмена
                // находки» (`451:5147`). Карта — пёстрый фон, и кнопка
                // встаёт в один ряд с белыми иконочными.
                surface: S.surfaceDefault,
                size: DsButtonSize.sm,
                onPressed: _askCamera,
              ),
              const SizedBox(width: Space.s8),
            ],
            // Стенд: долгое нажатие перебирает правила слияния маркеров —
            // мерить на телефоне, а не по описанию (автор, 01.10.2026).
            GestureDetector(
              onLongPress: kStand && _map != null
                  ? () => _standSay('стенд: кластеры — ${_map!.nextRule()}')
                  : null,
              child: DsIconButton(
                icon: DsIconName.slidersHorizontal,
                type: DsIconButtonType.secondary,
                size: DsIconButtonSize.sm,
                active: _open,
                dot: _applied(data),
                onPressed: () => setState(() => _open = !_open),
              ),
            ),
          ],
        ),
      );

  /// Зум и возврат к обзору.
  ///
  /// Знаки нарисованы на месте (`parts/map_glyphs.dart`): плюса, минуса
  /// и прицела в ките нет, а выдумывать за дизайнера фирменный глиф
  /// нельзя. Появятся в макете — тут поменяется одна строка на кнопку.
  Widget _mapControls(MapHandle map, AppData data) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DsIconButton(
            icon: DsIconName.question,
            glyph: const MapGlyphIcon(MapGlyph.plus),
            type: DsIconButtonType.secondary,
            size: DsIconButtonSize.sm,
            onPressed: () {
              Analytics.zoom(true);
              map.zoomBy(1);
            },
          ),
          const SizedBox(height: Space.s8),
          DsIconButton(
            icon: DsIconName.question,
            glyph: const MapGlyphIcon(MapGlyph.minus),
            type: DsIconButtonType.secondary,
            size: DsIconButtonSize.sm,
            onPressed: () {
              Analytics.zoom(false);
              map.zoomBy(-1);
            },
          ),
          // Отбивка больше, чем между зумами: «показать меня» — другое
          // действие, а не третья ступень шкалы.
          const SizedBox(height: Space.s16),
          DsIconButton(
            icon: DsIconName.question,
            glyph: const MapGlyphIcon(MapGlyph.locate),
            type: DsIconButtonType.secondary,
            size: DsIconButtonSize.sm,
            onPressed: () {
              if (data.here == null) data.askLocation();
              Analytics.showMe();
              map.showMe();
              if (kStand) _standTap(data);
            },
          ),
        ],
      );

  /// Тот же `DsFilterPanel`, что в альбоме, — требование автора: «поведение
  /// коллекций аналогично карте, чтоб компонент был один». Меняется только
  /// содержимое групп.
  Widget _panel(AppData data) {
    // Коллекции берутся из снапшота, а не из списка в коде, плюс «ОА»
    // в тайном слое. Нет ни одной — группы нет вовсе: пустая группа
    // обещает настройку, которой не существует (`ds/screens/map.md`).
    final collections = _setOptions(data);

    final pool = _inCollections(data);

    return DsFilterPanel(groups: [
      DsFilterChoice(
        title: 'Показывать',
        options: _statuses,
        selected: _status,
        counts: {
          for (final s in _statuses)
            s: pool.where((who) => _passes(s, who, data)).length,
        },
        onPick: (v) {
          Analytics.filter('показывать', v, 'карта');
          setState(() => _status = v);
        },
      ),
      if (collections.isNotEmpty)
        DsFilterChips(
          title: 'Коллекции',
          // «Без коллекции» в списке первым — полноценный фильтр,
          // а не его отсутствие: часть городовых не входит никуда.
          options: collections,
          selected: _activeSets(data),
          onToggle: (c) => setState(() {
            if (!_picked.remove(c)) {
              _picked.add(c);
              Analytics.filter('коллекция', c, 'карта');
            }
          }),
          onClear: () {
            Analytics.filter('сброс коллекций', '', 'карта');
            setState(_picked.clear);
          },
        ),
    ]);
  }

  /// Маркеры по настоящим координатам, разложенные по прямоугольнику.
  ///
  /// **Это не проекция и ею не притворяется.** Широта и долгота
  /// нормируются по своему же разбросу и растягиваются на свободное поле
  /// экрана. Взаимное расположение сохраняется — что севернее, то выше, —
  /// а расстояния врут: у Москвы градус долготы почти вдвое короче градуса
  /// широты, и настоящая карта это учтёт, а прямоугольник нет.
  ///
  /// Поле — не весь экран: сверху кнопки, снизу таб-бар, и маркер под ними
  /// не нажать.
  Widget _markers(BuildContext context, AppData data) {
    final who = _visible(data);
    if (who.isEmpty) return const SizedBox.shrink();

    final lats = who.map((g) => g.lat);
    final lons = who.map((g) => g.lon);
    final minLat = lats.reduce(math.min), maxLat = lats.reduce(math.max);
    final minLon = lons.reduce(math.min), maxLon = lons.reduce(math.max);
    // Разброс может быть нулевым: одна точка, или две на одном градусе.
    // Делить на ноль нельзя, а ставить всех в один угол незачем —
    // при нулевом разбросе доля считается серединой.
    double share(double v, double lo, double hi) =>
        hi - lo < 1e-9 ? 0.5 : (v - lo) / (hi - lo);

    final insets = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final top = insets.top + topGap + Sizes.touchMin + Space.s32;
        final bottom =
            Navbar.reserve + insets.bottom + Space.s32 + DsMapMarker.maxSide;
        final left = Space.s32;
        final width = box.maxWidth - left * 2 - DsMapMarker.maxSide;
        final height = box.maxHeight - top - bottom;
        if (width <= 0 || height <= 0) return const SizedBox.shrink();

        return Stack(
          children: [
            for (final g in who)
              Positioned(
                left: left + share(g.lon, minLon, maxLon) * width,
                // Север сверху: широта растёт вверх, а координата экрана —
                // вниз, поэтому доля переворачивается.
                top: top + (1 - share(g.lat, minLat, maxLat)) * height,
                // Маркеры разного размера стоят низом на одной линии:
                // точка на карте — под ногами фигурки, а не в её центре.
                child: SizedBox.square(
                  dimension: DsMapMarker.maxSide,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: DsMapMarker(
                      // Найденный мельче и с галочкой, ненайденный
                      // крупнее: в городе ищут именно вторых.
                      type: data.finds.has(g.id)
                          ? DsMarkerType.found
                          : DsMarkerType.fresh,
                      secret: data.secretLayer && g.hasSecret,
                      figure: SnapshotImage(g.posterUrl),
                      onPressed: () {
                        Analytics.cardOpened(g.id, 'карта');
                        Shell.of(context).openFind(g);
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
