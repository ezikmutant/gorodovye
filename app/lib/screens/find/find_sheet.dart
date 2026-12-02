// Шторка городового — слой поверх экрана.
//
// **Макет:** `Sheet` (`301:1873`), `Type=new / found`; экран целиком —
// `Screen/FindDetails` (`331:3491`); отметка находки — `738:7194`.
// Решения — `ds/screens/find-details.md`.
//
// Порядок сверху вниз: фигурка → название и адрес → блок спойлеров →
// история → «Мои фото» (у найденного) → плавающая кнопка.
//
// **Это не переход, а слой.** Экран под шторкой остаётся на месте
// и затемняется; стека навигации у нас нет и не заводится
// (`directives/directive_wire_flutter.md`).
//
// ## Как закрывается
//
// Три пути, и это не роскошь:
//
// | Путь | Кому |
// |---|---|
// | тап по ручке | тому, кто открыл экран впервые и ищет глазами |
// | потянуть вниз откуда угодно | тому, кто со второго раза и дальше |
// | тап по затемнению | привычка от всех остальных приложений |
// | системная «назад» | Android; обрабатывается в оболочке |
// | Esc, тяга мышью | веб: Телеграм на компьютере и браузер |
//
// **Веб (14.10.2026).** Автор: «не могу закрыть шторку в веб-версии —
// на телефоне она смахивается, а из телеги могут открыть и на компе».
// Полоса над шторкой отмеряется от системной строки, а в браузере её нет —
// остаётся 8 точек, мышью туда не попасть. Ручка нажималась, но ничем
// этого не показывала, а потянуть шторку мышью Flutter не даёт: мышь по
// умолчанию не тащит прокручиваемое. Поэтому в вебе — тяга мышью тем же
// жестом, что пальцем, Esc и указатель-«рука» над ручкой и полосой.
// Всё под `kIsWeb`: на телефоне ничего не меняется.
//
// Тянется **вся шторка, а не только ручка**. Сделано `DraggableScrollableSheet`
// из `flutter/widgets`: он сам разводит две вертикальные тяги — пока список
// прокручен вниз, палец листает содержимое; дошёл до верха — тот же палец
// тянет шторку. Своей рукой это не написать без спора в арене жестов, и
// первая сборка ровно этим и болела: тянуть можно было только за шапку,
// «как-то криво себя ведёт» (автор, 2026-09-09).
//
// Доводка по скорости достаётся оттуда же: флик вниз закрывает, даже если
// палец прошёл сантиметр — так закрываются все слои в продукте
// (`ds/patterns.md`).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/app_data.dart';
import '../../data/content.dart';
import '../../data/finds.dart';
import '../../data/location.dart';
import '../../ds/ds.dart';
import 'parts/badge_mark.dart';
import 'parts/sheet_video.dart';
import 'parts/secret_block.dart';
import 'parts/story.dart';
import '../media_image.dart';
import '../photo_viewer.dart';
import 'parts/my_photos.dart';
import '../my_photo_actions.dart';
import '../shell.dart';
import '../../data/snapshot_image.dart';
import '../../data/analytics.dart';
import '../../telegram/telegram.dart';

class FindSheet extends StatefulWidget {
  const FindSheet({
    super.key,
    required this.who,
    required this.onClose,
    required this.onShowOnMap,
  });

  final Gorodovoy who;

  final VoidCallback onClose;

  /// «Показать на карте»: закрыть шторку и увести на карту.
  final VoidCallback onShowOnMap;

  @override
  State<FindSheet> createState() => FindSheetState();
}

class FindSheetState extends State<FindSheet> with TickerProviderStateMixin {
  final _sheet = DraggableScrollableController();

  /// Выезд снизу и уход обратно.
  ///
  /// Отдельно от перетаскивания, и это не лишняя сущность.
  /// `DraggableScrollableSheet` появления не играет вовсе: он про то, как
  /// шторку тянут пальцем, а не про то, как она приходит. Попытка выехать
  /// его же контроллером — `initialChildSize: 0` плюс `animateTo` — просто
  /// не сработала: при нулевом размере содержимое не раскладывается,
  /// и шторка оставалась пустой (проверено тестом 2026-09-09).
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Motion.reveal,
    reverseDuration: Motion.panelOut,
  )..forward();

  late final CurvedAnimation _enterT = CurvedAnimation(
    parent: _enter,
    curve: Motion.easeReveal,
    reverseCurve: FlippedCurve(Motion.easeReveal),
  );

  /// Насколько шторка выехала, от 0 до 1. Отдельным значением, а не через
  /// `setState`: за ним следит только затемнение, и перестраивать из-за
  /// него всю шторку на каждом кадре перетаскивания незачем.
  final _shown = ValueNotifier<double>(1);

  /// Какой снимок открыт во весь экран. `null` — просмотрщик закрыт.
  int? _viewing;

  /// Лента снимков и увеличение открытого.
  PageController? _pages;
  final _zoom = TransformationController();

  /// Снимок увеличен щипком. Пока да — лента не листается.
  bool _zoomed = false;

  /// Какой из своих снимков открыт во весь экран. `null` — не открыт.
  int? _myViewing;

  /// Сколько пальцев сейчас на просмотрщике.
  ///
  /// Два пальца — щипок, и листание на это время выключается сразу,
  /// а не когда снимок уже увеличен. Иначе лента успевала забрать жест
  /// себе: на Android перетаскивание по умолчанию следит только за
  /// последним опущенным пальцем, и второй палец щипка, ушедший вбок,
  /// читался как перелистывание. Увеличить снимок получалось лишь
  /// под одним углом (автор, 11.09.2026).
  int _fingers = 0;

  /// Спойлер «Как выглядит» открыт: по этому флагу снимки играют появление.
  bool _looksOpen = false;

  bool _closing = false;

  /// Постановка штампа. Играется **один раз**, при первой постановке:
  /// открывая находку заново, человек видит готовый штамп — повтор
  /// превратил бы награду в заставку (`ds/motion.md`).
  late final AnimationController _stamp = AnimationController(
    vsync: this,
    duration: StampScene.total,
    // Уже найденного открываем с готовым штампом, без сцены.
    value: 1,
  );

  /// Окно отмены: пять секунд после «Нашёл!».
  ///
  /// Кадр `Service/Отмена находки`. Экран не переключается и ничего
  /// не перекрывает — человек видит результат своего действия там же,
  /// где его совершил. Меняется только плавающая кнопка.
  Timer? _undo;
  bool _undoOpen = false;

  /// Где коснулись кнопки — оттуда летит конфетти.
  Offset? _tapAt;

  /// Кнопка в состоянии «найдено». Пока открыто окно отмены, она ещё
  /// прежняя: тает с тем же «Нашёл!», которое нажали, а «Показать на карте»
  /// проявляется уже после.
  bool get _settled => _found && !_undoOpen;

  /// Сколько секунд осталось у окна отмены. Отсчёт живой: «Ещё 5 секунд»
  /// на пятой секунде из пяти врали бы.
  /// Сколько живёт окно отмены. Десять секунд — решение автора
  /// 11.09.2026, было пять.
  static const _undoSeconds = 10;
  int _undoLeft = _undoSeconds;

  /// На сколько прокручено содержимое — для полосы у верхнего края.
  final _scrolled = ValueNotifier<double>(0);
  final _heroKey = GlobalKey();

  /// Высота шапки с фигуркой. Меряется в момент прокрутки, а не при
  /// сборке кадра: во время сборки размеров ещё нет, и Flutter запрещает
  /// их спрашивать (поймано тестом 10.09.2026).
  double _heroHeight = double.infinity;

  /// Находка приходит из слоя данных, а не из свойства виджета: её здесь
  /// же и ставят кнопкой «Нашёл!», и шторка обязана перерисоваться сама.
  Find? get _find => AppData.of(context).finds.of(widget.who.id);

  bool get _found => _find != null;

  /// Городовой по актуальному снапшоту. На стенде его могли перенести
  /// к тестировщику, и координаты берутся свежие, а не те, что были
  /// в момент открытия шторки.
  Gorodovoy get _who =>
      AppData.of(context).snapshot?.byId(widget.who.id) ?? widget.who;

  /// GPS подтверждает, что человек у городового.
  ///
  /// К радиусу находки прибавляется погрешность самого GPS, но не больше
  /// тридцати метров: во дворе телефон честно пишет «плюс-минус сто»,
  /// и без потолка «Нашёл!» загоралось бы за квартал.
  /// Лежит ли файл в сборке. Решает каждый файл сам: у городового,
  /// приехавшего фоновым обновлением, в сборке нет ничего.
  bool _inBundle(String path) =>
      AppData.of(context).snapshot?.inBundle(path) ?? true;


  bool get _nearby {
    final here = AppData.of(context).here;
    if (here == null) return false;
    final who = _who;
    final slack = here.accuracyM.clamp(0.0, 30.0);
    return Location.distanceM(here.lat, here.lon, who.lat, who.lon) <=
        who.findRadiusM + slack;
  }

  late final BadgeMark _mark =
      BadgeMark.forId(widget.who.id, onDark: widget.who.badgeOnDark);

  /// Какую долю экрана занимает раскрытая шторка. Считается в `build`,
  /// когда известны системные поля.
  double _max = 1;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(_onDrag);
    _zoom.addListener(_onZoom);
  }

  /// Свои снимки этого городового. Лежат в приложении.
  List<MyPhoto> get _myPhotos => [
        for (final p in AppData.of(context).photos)
          if (p.gorodovoyId == widget.who.id) p,
      ];


  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _finger(int delta) {
    final pinching = _fingers > 1;
    _fingers = math.max(0, _fingers + delta);
    if ((_fingers > 1) != pinching) setState(() {});
  }

  void _openViewer(int index) {
    Analytics.placePhoto(widget.who.id);
    _pages?.dispose();
    _pages = PageController(initialPage: index);
    _zoom.value = Matrix4.identity();
    setState(() {
      _viewing = index;
      _zoomed = false;
      _fingers = 0;
    });
  }

  void _closeViewer() {
    _pages?.dispose();
    _pages = null;
    setState(() {
      _viewing = null;
      _zoomed = false;
      _fingers = 0;
    });
  }

  void _markFound() {
    Analytics.found(widget.who.id, _nearby ? 'рядом' : 'поверить мне');
    AppData.of(context).onFound(widget.who.id);
    // Конфетти из точки нажатия (автор, 11.09.2026): находка — праздник,
    // а не только отметка.
    Shell.maybeOf(context)?.celebrate(
        _tapAt ?? MediaQuery.sizeOf(context).center(Offset.zero));
    // Сцена постановки. При системном «уменьшить движение» от неё
    // остаётся только появление за 200 мс: момент сохраняется,
    // движение уходит.
    _stamp.duration =
        Motion.stilled(context) ? StampScene.stilledIn : StampScene.total;
    _stamp.forward(from: 0);
    _undo?.cancel();
    setState(() {
      _undoOpen = true;
      _undoLeft = _undoSeconds;
    });
    // Десять секунд — и окно уходит само.
    // Тикает посекундно, и подзаголовок считает вслух.
    _undo = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _undoLeft--;
        if (_undoLeft <= 0) {
          _undoOpen = false;
          timer.cancel();
        }
      });
    });
  }

  void _removeFind() {
    _undo?.cancel();
    _stamp.value = 1;
    AppData.of(context).onUnfound(widget.who.id);
    setState(() => _undoOpen = false);
  }

  /// Маршрут в Яндекс Картах: пешком, от того места, где стоит человек.
  ///
  /// Сами маршруты в бесплатной лицензии MapKit не строятся — это платная
  /// часть. Поэтому маршрут строят Яндекс Карты: знак «~» перед точкой
  /// значит «от текущего местоположения», `rtt=pd` — пешком.
  /// Приложения нет — открывается веб-версия, маршрут тот же.
  Future<void> _openRoute() async {
    final who = _who;
    Analytics.route(who.id);
    final to = '${who.lat},${who.lon}';
    final app = Uri.parse('yandexmaps://maps.yandex.ru/?rtext=~$to&rtt=pd');
    final web = Uri.parse('https://yandex.ru/maps/?rtext=~$to&rtt=pd');
    // В Телеграме — веб-адрес через Телеграм: схему приложения браузер
    // открыть не может. На телефоне ссылка yandex.ru/maps сама уводит
    // в Яндекс Карты, если они стоят.
    if (Telegram.openLink(web)) return;
    if (!kIsWeb) {
      try {
        if (await launchUrl(app, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Схема не открылась — значит приложения нет, идём в браузер.
      }
    }
    await launchUrl(web, mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _scrolled.dispose();
    _stamp.dispose();
    _undo?.cancel();
    _zoom.removeListener(_onZoom);
    _zoom.dispose();
    _pages?.dispose();
    _sheet.removeListener(_onDrag);
    _sheet.dispose();
    _enterT.dispose();
    _enter.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _onDrag() {
    if (!_sheet.isAttached) return;
    _shown.value = (_sheet.size / _max).clamp(0.0, 1.0);
    // Дотянули до низа — закрыта. Доводить нечего, она уже там.
    if (_sheet.size <= 0.001 && !_closing) {
      _closing = true;
      widget.onClose();
    }
  }

  /// Закрыть верхний слой. Возвращает `true`, если было что закрывать.
  ///
  /// Слоёв два, и порядок важен: сперва просмотрщик снимка, потом шторка.
  /// Иначе системная «назад» из открытого снимка убирала бы всю карточку.
  bool close() {
    if (_myViewing != null) {
      setState(() => _myViewing = null);
      return true;
    }
    if (_viewing != null) {
      _closeViewer();
      return true;
    }
    if (_closing) return true;
    _closing = true;
    _enter.reverse().whenComplete(() {
      if (mounted) widget.onClose();
    });
    return true;
  }

  // ── раскладка ─────────────────────────────────────────────────────────

  /// Фигурка в шапке. В макете 300; на узком экране ужимается.
  static const _figureSide = 300.0;

  /// Сколько от верха шторки до фигурки — из макета.
  static const _figureTop = 36.0;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final screen = MediaQuery.sizeOf(context);

    // Сверху остаётся полоса затемнённого экрана: без неё слой читается
    // как новый экран, а он лежит **поверх** прежнего, и это должно быть
    // видно. Отмеряется от системной строки, а не от края: её высота
    // у каждого телефона своя.
    //
    // Полоса — 8 под системной строкой, а не 48: шторка занимала не всю
    // полезную площадь, на мелких экранах особенно (автор, 11.09.2026).
    // В макете (`331:1306`) шторка начинается сразу под строкой; 8 оставлены,
    // чтобы край затемнения читался и тап мимо карточки было куда сделать.
    final top = insets.top + Space.s8;
    _max = ((screen.height - top) / screen.height).clamp(0.1, 1.0);

    final layer = Stack(
      children: [
        // Затемнение — `map-dim-overlay`, `surface-dim`.
        //
        // **Само по себе нажатий не ловит.** Раньше здесь стоял
        // полноэкранный `GestureDetector`, и он забирал тапы у шторки:
        // «Нашёл!» не срабатывал, а карточка от нажатия закрывалась.
        // Ловит нажатия отдельная полоса ниже — ровно та, что видна
        // над шторкой. Так и честнее: закрывает тап **мимо** карточки,
        // а не тап по ней.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: Listenable.merge([_shown, _enterT]),
              builder: (context, _) => Opacity(
                // Тускнеет и от выезда, и от того, как далеко утянули
                // пальцем: затемнение обязано идти вместе со шторкой,
                // иначе слой то опережает фон, то отстаёт.
                opacity: (_shown.value * _enterT.value).clamp(0.0, 1.0),
                child: const ColoredBox(color: S.surfaceDim),
              ),
            ),
          ),
        ),
        // Полоса над шторкой: тап по ней закрывает. Так ведут себя все
        // слои, поверх которых видно предыдущий экран, и палец тянется
        // туда сам.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top,
          child: _clickable(GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: close,
          )),
        ),
        // Выезд — переносом всей шторки, а не изменением её размера:
        // так содержимое разложено сразу и не пересобирается на каждом
        // кадре появления.
        //
        // **`Positioned.fill` здесь обязателен.** Без него шторка —
        // нерастянутый ребёнок стека, а `DraggableScrollableSheet` внутри
        // себя собран из одних абсолютных детей: при свободных ограничениях
        // такой стек схлопывается в нулевой размер. Рисоваться шторка при
        // этом продолжает — она вылезает за свои нулевые границы, — но
        // нажатия до неё уже не доходят: их перехватывает затемнение снизу.
        // Выглядело как «кнопка не работает, а шторка от нажатия
        // закрывается» (2026-09-09).
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _enterT,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (1 - _enterT.value) * screen.height),
              child: child,
            ),
            child: DraggableScrollableSheet(
              controller: _sheet,
              initialChildSize: _max,
              minChildSize: 0,
              maxChildSize: _max,
              // Промежуточных положений у шторки нет: она либо открыта целиком,
              // либо закрыта. Полуоткрытая карточка не показала бы ничего сверх
              // открытой — под ней нет второго уровня содержимого.
              snap: true,
              snapSizes: [0, _max],
              builder: (context, scroll) => _body(scroll, insets),
            ),
          ),
        ),
        if (_viewing != null) _photoViewer(_viewing!, insets),
        if (_myViewing case final index?)
          Positioned.fill(
            child: PhotoViewer(
              images: [for (final p in _myPhotos) FileImage(File(p.path))],
              initial: index,
              onClose: () => setState(() => _myViewing = null),
              actions: myPhotoActions(
                AppData.of(context),
                _myPhotos,
                onLastDeleted: () => setState(() => _myViewing = null),
              ),
            ),
          ),
      ],
    );
    if (!kIsWeb) return layer;
    // Esc закрывает верхний слой — тем же `close()`, что и «назад»:
    // открытый снимок раньше шторки.
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: Focus(autofocus: true, child: layer),
    );
  }

  /// Указатель-«рука» над тем, что закрывает шторку. Только веб.
  static Widget _clickable(Widget child) => kIsWeb
      ? MouseRegion(cursor: SystemMouseCursors.click, child: child)
      : child;

  Widget _body(ScrollController scroll, EdgeInsets insets) => DecoratedBox(
        decoration: const BoxDecoration(
          color: S.surfaceDefault,
          // 38, а не 24: у самой шторки радиус `xl` (`301:1872`),
          // а `card` носят блоки внутри неё.
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl)),
          boxShadow: Shadows.sheet,
        ),
        child: ClipRRect(
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(Radii.xl)),
          child: Stack(
            children: [
              Positioned.fill(
                // Контроллер приходит снаружи: через него `DraggableScrollableSheet`
                // и узнаёт, что список упёрся в верх и пора тянуть саму шторку.
                // Подменить его своим — и перетаскивание перестанет работать.
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.depth == 0) {
                      final box = _heroKey.currentContext?.findRenderObject();
                      if (box is RenderBox && box.hasSize) {
                        _heroHeight = box.size.height;
                      }
                      _scrolled.value = n.metrics.pixels;
                    }
                    return false;
                  },
                  child: ScrollConfiguration(
                    // Веб: мышь тянет шторку, как палец. По умолчанию Flutter
                    // мышью прокручиваемое не тащит, а шторка — оно.
                    behavior: kIsWeb
                        ? ScrollConfiguration.of(context).copyWith(dragDevices: {
                            ...ScrollConfiguration.of(context).dragDevices,
                            PointerDeviceKind.mouse,
                          })
                        : ScrollConfiguration.of(context),
                    child: ListView(
                      controller: scroll,
                      padding: EdgeInsets.zero,
                      children: [
                        KeyedSubtree(key: _heroKey, child: _hero()),
                        _content(insets),
                      ],
                    ),
                  ),
                ),
              ),
              // **Верхняя граница содержимого.** Прокрученный текст уходил
              // под скруглённый край шторки и обрывался о него на полуслове
              // (автор, 10.09.2026: «текст уходит за её пределы некрасиво»).
              // Теперь у края полоса, в которой содержимое растворяется,
              // — так же, как внизу оно растворяется под кнопкой.
              //
              // Краска полосы та же, что под ней: пока у края серая шапка
              // с фигуркой — серая, ушла шапка — белая. Иначе полоса сама
              // стала бы видимой плашкой.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: Space.s48,
                child: IgnorePointer(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _scrolled,
                    builder: (context, px, _) {
                      final ground = px < _heroHeight - Space.s48
                          ? S.surfaceSubtle
                          : S.surfaceDefault;
                      return Opacity(
                        // В покое полосы нет: наверху ничего не срезано.
                        opacity: (px / Space.s24).clamp(0.0, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [ground, ground.withValues(alpha: 0)],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              // Кнопка плавает поверх содержимого, а не стоит в потоке:
              // под ней градиент, контент уходит вниз и это видно —
              // значит, можно листать (`ds/patterns.md`).
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _bottomAction(insets),
              ),
              // «Не удалось сохранить» — над кнопкой и не вплотную к ней:
              // зазор space-16, иначе палец, который тянется смахнуть
              // сообщение, попадает в «Нашёл!» (Figma
              // `Service/Не удалось сохранить`, `ds/components.md`).
              if (AppData.of(context).saveFailed)
                Positioned(
                  left: Space.s16,
                  right: Space.s16,
                  bottom: insets.bottom + Space.s24 + _actionHeight + Space.s16,
                  child: DsToastError(
                    message: M.saveFailed,
                    onAction: AppData.of(context).retrySave,
                    onDismiss: AppData.of(context).dismissSaveFailed,
                  ),
                ),
              // Уведомление о находке — справа внизу, на месте растаявшей
              // кнопки (Figma `790:7172`). «Убрать (N)» считает окно вслух.
              Positioned(
                right: Space.s8,
                bottom: insets.bottom + Space.s8,
                child: DsToastFound(
                  shown: _undoOpen,
                  message: L.foundToast,
                  actionLabel: L.removeFor(_undoLeft),
                  onAction: _removeFind,
                ),
              ),
              // Ручка лежит поверх шапки, а не в потоке: в макете она
              // абсолютная (`301:1869`), и её шестнадцать пикселей
              // не сдвигают фигурку.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _clickable(GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: close,
                  child: const Padding(
                    // Поле вокруг ручки: сама полоска тонкая, а палец
                    // толстый. Без него закрыть шторку ручкой почти
                    // невозможно.
                    padding: EdgeInsets.symmetric(vertical: Space.s8),
                    child: Align(child: DsHandle()),
                  ),
                )),
              ),
            ],
          ),
        ),
      );

  /// Фигурка, имя и адрес одним блоком. Отметка находки лежит поверх него,
  /// а не в потоке: у оттиска своё место и свой масштаб.
  Widget _hero() => LayoutBuilder(
        builder: (context, box) {
          final side = math.min(_figureSide, box.maxWidth);
          final figureLeft = (box.maxWidth - side) / 2;
          // Отметка не выходит за экран: она 247 при любой длине даты,
          // а телефон бывает и 360 шириной.
          final rightLimit =
              math.max(Space.s8, box.maxWidth - BadgeMark.width - Space.s8);
          final left = (figureLeft + _mark.x * side)
              .clamp(Space.s8, rightLimit)
              .toDouble();
          // **Потолок по вертикали: буквы не должны заезжать на имя.**
          //
          // Отметку разыгрывает генератор, и без правила она у части
          // городовых ложилась на заголовок (автор, 2026-09-09).
          // Считаем не по краю неповёрнутой рамки, а по габариту
          // повёрнутой: наклон до ±12° опускает её нижний угол ещё
          // на четверть ширины.
          //
          //   половина габарита = (ширина/2)·|sin θ| + (высота/2)·|cos θ|
          //
          // Ниже отметки начинается имя, и зазор между ними — `space-8`.
          final half = BadgeMark.width / 2 * math.sin(_mark.turn.abs()) +
              DsFoundBadge.height / 2 * math.cos(_mark.turn.abs());
          final nameTop = _figureTop + side + Space.s4;
          final topLimit = nameTop - Space.s8 - half - DsFoundBadge.height / 2;
          final top = math.min(_figureTop + _mark.y * side, topLimit);
          return DecoratedBox(
            // Серая шапка (`301:1801`, `surface-subtle`) со своим
            // скруглением.
            decoration: const BoxDecoration(
              color: S.surfaceSubtle,
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(Radii.card)),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Блок собран потоком, а не по абсолютным координатам.
                // В макете имя — «рыба» в две строки, поэтому фигурка,
                // текст и низ блока сходятся в 433. У живого названия
                // строк меньше, и прибитая высота оставляла под адресом
                // дыру.
                Padding(
                  padding:
                      const EdgeInsets.only(top: _figureTop, bottom: Space.s24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Фигурка стоит спокойно: отдачи на удар больше нет —
                      // штамп теперь оттиск, а не кульминация (`ds/motion.md`).
                      Align(child: _figure(side)),
                      const SizedBox(height: Space.s4),
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: Space.s16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.who.name,
                                style: T.heading3xl.copyWith(
                                    color: InkMode.light.textDefault)),
                            const SizedBox(height: Space.s8),
                            // Адрес той же краской, что имя, — `text-default`,
                            // как в макете (`301:1794`). Приглушённый серый
                            // читался подписью мелким шрифтом, а адрес здесь
                            // главное после имени: по нему идут.
                            Text(widget.who.address,
                                style: T.bodyBase
                                    .copyWith(color: InkMode.light.textDefault)),
                            const SizedBox(height: Space.s8),
                            // Маршрут — в шапке, под адресом, а не второй
                            // плавающей кнопкой: плавающая у шторки одна
                            // (`ds/patterns.md`). По макету (`323:7276`):
                            // ghost без боковых полей, шаг 8 от адреса.
                            DsButton(
                              label: L.route,
                              icon: DsIconName.mapPin,
                              type: DsButtonType.ghost,
                              size: DsButtonSize.sm,
                              inline: true,
                              onPressed: _openRoute,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_found)
                  AnimatedBuilder(
                    animation: _stamp,
                    builder: (context, _) {
                      final t = _stamp.value;
                      final stilled = Motion.stilled(context);
                      return Positioned(
                        left: left,
                        top: top,
                        child: Opacity(
                          opacity: StampScene.imprintOpacity(t),
                          child: Transform.scale(
                            // Оттиск проступает и чуть оседает. При
                            // «уменьшить движение» — только проступает.
                            scale: stilled ? 1 : StampScene.imprintScale(t),
                            child: Transform.rotate(
                              // Figma считает поворот против часовой,
                              // Flutter — по часовой, поэтому знак обратный.
                              angle: -_mark.turn,
                              child: DsFoundBadge(
                                date: _find!.stamped,
                                ink: _mark.ink,
                                labelInk: _mark.labelInk,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      );

  /// Слот фигурки: видео, а у городового без клипа — дышащий постер.
  ///
  /// **Видео обычное, залитое фоном шторки.** Прозрачное Flutter показать
  /// не может — почему, разобрано в `parts/sheet_video.dart`.
  ///
  /// **Пока клип заводится — его точный первый кадр, неподвижно.** Раньше
  /// тут дышал постер, и в момент подмены фигурка дёргалась: другой
  /// масштаб, другая поза (автор, 11.09.2026: «противная секунда»).
  ///
  /// **Клипа нет вовсе — фигурка дышит.** Мёртвый круг на месте главного
  /// объекта карточки сообщает о поломке, дышащий — что объект живой,
  /// просто показан неподвижно.
  Widget _figure(double side) {
    final breathing = DsBreath(
      // Пока снимок развёрнут на весь экран, фигурка за ним не видна,
      // и дышать ей незачем.
      play: _viewing == null,
      child: Image(
        image: SnapshotImage(widget.who.posterUrl),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
    final video = widget.who.videoSheetUrl;
    final first = widget.who.videoSheetFirstUrl;
    final still = first == null
        ? breathing
        : _inBundle(first)
            ? Image(
                image: AssetImage(first),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              )
            : MediaImage(first,
                bundled: false, fit: BoxFit.cover, placeholder: breathing);
    return SizedBox(
      width: side,
      height: side,
      child: video == null
          ? breathing
          : SheetVideo(
              asset: video,
              bundled: _inBundle(video),
              poster: still,
              // За открытым снимком фигурку не видно — незачем и крутить.
              play: _viewing == null,
            ),
    );
  }

  /// Белый блок: спойлеры и история.
  Widget _content(EdgeInsets insets) => DecoratedBox(
        decoration: const BoxDecoration(
          color: S.surfaceDefault,
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.card)),
        ),
        child: Padding(
          // Снизу столько, чтобы последний блок ушёл из-под плавающей
          // кнопки, а не прятался за ней. Системную панель закладываем
          // отдельно: у кнопки она своя.
          padding: EdgeInsets.fromLTRB(Space.s16, Space.s24, Space.s16,
              Space.s80 + Space.s16 + insets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // «Мои фото» — у найденного и только если снимки есть: многие
              // отметят «Нашёл!» и пойдут дальше, не доставая камеру.
              // Порядок по `ds/screens/find-details.md`: перед спойлерами.
              if (_found && _myPhotos.isNotEmpty) ...[
                MyPhotos(
                  photos: _myPhotos,
                  onOpen: (index) => setState(() => _myViewing = index),
                ),
                const SizedBox(height: Space.s32),
              ],
              DsSpoilers(children: [
                DsSpoiler(
                  title: 'Где искать',
                  child: Text(
                    widget.who.locateHint,
                    style: T.bodyBase.copyWith(color: InkMode.light.textSubtle),
                  ),
                ),
                // Нет снимков — нет спойлера. Пустой раскрывающийся блок
                // обещает содержимое, которого нет
                // (`ds/screens/find-details.md`).
                if (widget.who.hasLookPhotos)
                  DsSpoiler(
                    title: 'Как выглядит · ${widget.who.lookPhotos.length}',
                    kind: DsSpoilerKind.photo,
                    onToggle: (open) => setState(() => _looksOpen = open),
                    child: _looksLike(),
                  ),
              ]),
              // Тайное — между спойлерами и историей, врезкой с полоской
              // (макет `877:6549`). Видно только при включённом слое;
              // выключен — блока нет и следа от него не остаётся.
              if (AppData.of(context).secretLayer &&
                  widget.who.hasSecret) ...[
                const SizedBox(height: Space.s32),
                SecretBlock(
                  title: widget.who.secretTitle,
                  blocks: widget.who.secret,
                ),
              ],
              // История открыта, а не под спойлером: прячем не знание,
              // а поиск. Нет авторского текста — нет и блока.
              if (widget.who.hasStory) ...[
                const SizedBox(height: Space.s32),
                Story(blocks: widget.who.story),
              ],
            ],
          ),
        ),
      );

  /// «Как выглядит»: снимки друг под другом, ширина 300.
  ///
  /// Не лента: этот блок открывают, чтобы **разглядеть**, ту ли фигурку
  /// ищешь. Горизонтальная прокрутка заставляла бы листать вслепую,
  /// а вертикальная — та же, которой человек уже читает карточку.
  ///
  /// Появляются по очереди, когда спойлер открыли.
  Widget _looksLike() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, photo) in widget.who.lookPhotos.indexed) ...[
            if (i > 0) const SizedBox(height: Space.s12),
            DsAppear(
              index: i,
              play: _looksOpen,
              child: GestureDetector(
                // Тап по снимку открывает его во весь экран. Без этого
                // нажатие проваливалось насквозь и сворачивало спойлер —
                // человек тыкал в фотографию, а она исчезала.
                onTap: () => _openViewer(i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: MediaImage(
                    photo,
                    bundled: _inBundle(photo),
                    width: 300,
                    // Пропорции решает снимок, а не экран: кадрировать
                    // чужую фотографию ради заполнения значит показать
                    // не то, что снято (`ds/screens/find-details.md`).
                    fit: BoxFit.fitWidth,
                    // Снимок ещё не скачался — серое поле 4:3 на его месте:
                    // спойлер не схлопывается и не прыгает, когда фото придёт.
                    placeholder: const SizedBox(
                      width: 300,
                      height: 225,
                      // Тон заглушек из макетов загрузки (`402:2953`,
                      // `402:3082`): `gray-200`, он же `border-default`.
                      child: ColoredBox(color: S.borderDefault),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );

  /// `Screen/PhotoViewer` (`498:5266`): снимок во весь экран на тёмном.
  ///
  /// **Кадр не кадрируется никогда.** Пропорции решает содержимое, а не
  /// экран: снимок ложится целиком, с полями по краям, если они нужны.
  /// Обрезать чужую фотографию ради заполнения значит показать не то,
  /// что человек снял.
  ///
  /// Счётчик, а не точки: снимков бывает сколько угодно, точки перестают
  /// читаться после пяти-шести, «2 / 7» работает при любом количестве.
  Widget _photoViewer(int index, EdgeInsets insets) {
    final photos = widget.who.lookPhotos;
    return Positioned.fill(
      child: DsInk(
        mode: InkMode.onDark,
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: S.surfaceOverlay)),
            Positioned.fill(
              child: Listener(
                onPointerDown: (_) => _finger(1),
                onPointerUp: (_) => _finger(-1),
                onPointerCancel: (_) => _finger(-1),
                child: PageView.builder(
                controller: _pages,
                itemCount: photos.length,
                // Пока снимок увеличен, листание выключено. Иначе два
                // жеста спорят: щипок разводит пальцы вбок, лента считает
                // это перелистыванием и уезжает на соседний кадр.
                // Два пальца на снимке — тоже: щипок начинается раньше,
                // чем снимок успевает увеличиться.
                physics: _zoomed || _fingers > 1
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                onPageChanged: (i) {
                  // Увеличение сбрасывается на каждом кадре: соседний
                  // снимок открывается целиком, а не тем куском, до
                  // которого дощипали предыдущий.
                  _zoom.value = Matrix4.identity();
                  setState(() {
                    _viewing = i;
                    _zoomed = false;
                  });
                },
                itemBuilder: (context, i) => Padding(
                  // Зазор между соседями: без него снимки идут стык в стык
                  // и при листании читаются одной длинной полосой, а не
                  // отдельными кадрами.
                  padding: const EdgeInsets.symmetric(horizontal: Space.s16),
                  child: InteractiveViewer(
                    // Контроллер — у **текущего** снимка: по нему экран
                    // узнаёт, увеличен ли он, и выключает листание.
                    // Соседние увеличиваются своими внутренними и станут
                    // текущими, как только их долистают.
                    transformationController: i == index ? _zoom : null,
                    minScale: 1,
                    maxScale: 4,
                    // Ребёнок обязан занимать весь кадр, а не только
                    // площадь снимка. Иначе щипок мимо картинки — а мимо
                    // неё почти всё поле, снимок вписан с полями —
                    // не доходит до увеличения вовсе.
                    child: SizedBox.expand(
                      child: Center(
                        child: MediaImage(
                          photos[i],
                          bundled: _inBundle(photos[i]),
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ),
            Positioned(
              left: Space.s16,
              // Числа с макета отмерены от строки состояния, а не от края
              // экрана: 56 при строке 44, то есть зазор 12.
              top: insets.top + Space.s12,
              child: DsIconButton(
                icon: DsIconName.x,
                type: DsIconButtonType.glass,
                size: DsIconButtonSize.sm,
                onPressed: _closeViewer,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: insets.top + Space.s20,
              child: Align(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: S.surfaceGlass,
                    borderRadius: BorderRadius.circular(Radii.full),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: Space.s12, vertical: Space.s4),
                    child: Text('${index + 1} / ${photos.length}',
                        style: T.labelSm
                            .copyWith(color: InkMode.onDark.textDefault)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Высота кнопки в `BottomAction` — крупная, `DsButtonSize.lg`. Нужна,
  /// чтобы плашка сбоя встала над кнопкой, а не на неё.
  static const _actionHeight = 56.0;

  /// `BottomAction` (`331:1305`), варианты `found` и `showOnMap`.
  ///
  /// Действие зависит от состояния: не найден — чёрное «Нашёл!», найден —
  /// вторичное «Показать на карте». Убрать из находок отсюда нельзя:
  /// это не действие первого плана.
  Widget _bottomAction(EdgeInsets insets) => SizedBox(
        height: 136 + insets.bottom,
        child: Stack(
          children: [
            // Градиент внутри блока, а не отдельным слоем экрана: иначе его
            // приходится повторять руками на каждом экране
            // (`ds/components.md`). Скрим не ловит пальцы: он декорация,
            // а под ним живой текст.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        S.surfaceDefault.withValues(alpha: 0),
                        S.surfaceDefault,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: Space.s20,
              right: Space.s20,
              bottom: Space.s24 + insets.bottom,
              // Нашёл — кнопка тает, справа приезжает уведомление с
              // «Убрать (N)»; через десять секунд проявляется «Показать
              // на карте» (автор, 11.09.2026, тестовый сценарий). Раньше
              // окно отмены было вторичной кнопкой на этом же месте.
              child: Listener(
                onPointerDown: (e) => _tapAt = e.position,
                child: Row(
                      children: [
                        // Правило одно: в зоне GPS — есть камера, найден
                        // городовой или нет (Figma `331:1306`, `790:6969`,
                        // автор 11.09.2026). Ещё один стимул дойти ногами;
                        // у найденного — чтобы с ним сфотографироваться.
                        // Вне зоны кнопка одна. Зона меняется
                        // на ходу — камера приходит и уходит плавно, кнопка
                        // рядом не прыгает.
                        AnimatedSize(
                          duration: Motion.reveal,
                          curve: Motion.easeReveal,
                          // В Телеграме камеры нет (`telegram/telegram.dart`).
                          child: !_nearby || kIsWeb
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding:
                                      const EdgeInsets.only(right: Space.s12),
                                  child: DecoratedBox(
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      // `DS/Shadow/md`, как у кнопки в Figma:
                                      // смещение 6, размытие 16, чернила 6 %.
                                      // `glow` — тень маркеров, под кнопкой
                                      // она лежала грязным пятном.
                                      boxShadow: Shadows.md,
                                    ),
                                    child: DsIconButton(
                                      icon: DsIconName.camera,
                                      type: DsIconButtonType.secondary,
                                      surface: S.surfaceActionSecondary,
                                      onPressed: () =>
                                          Shell.maybeOf(context)?.askCamera(),
                                    ),
                                  ),
                                ),
                        ),
                        Expanded(
                          // Тает только кнопка: камера остаётся и во время
                          // «Убрать (N)» (Figma `790:6969`, автор 11.09.2026).
                          child: AnimatedOpacity(
                            opacity: _undoOpen ? 0 : 1,
                            duration: Motion.reveal,
                            curve: Motion.easeReveal,
                            child: IgnorePointer(
                              ignoring: _undoOpen,
                              child: DsButton(
                            // Не найден и GPS подтверждает место — «Нашёл!».
                            // Не подтверждает — «Я нашел, поверить мне»
                            // с причиной на самой кнопке. Сюда же попадает
                            // «телефон не знает, где он»: проверить не смогли,
                            // значит и не подтвердили. Находку засчитывают
                            // обе кнопки — продукт верит на слово.
                            label: _settled
                                ? L.showMap
                                : (_nearby ? L.found : L.trustMe),
                            subtitle: _settled || _nearby ? null : L.gpsFar,
                            type: _settled
                                ? DsButtonType.secondary
                                : DsButtonType.primary,
                            expand: true,
                            onPressed:
                                _settled ? widget.onShowOnMap : _markFound,
                          ),
                            ),
                          ),
                        ),
                      ],
                    ),
              ),
            ),
          ],
        ),
      );
}
