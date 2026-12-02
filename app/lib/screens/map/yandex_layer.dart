// Настоящая картография под интерфейсом карты.
//
// **Ключ MapKit в коде не лежит и лежать не будет.** Он приходит снаружи,
// через `--dart-define=MAPKIT_KEY=…`; сам ключ хранится в `_private!`,
// папке, которая никуда не выкладывается. Команды — в `app/README.md`.
// Без ключа слой не собирается вовсе, и карта остаётся заглушкой:
// приложение обязано запускаться у того, у кого ключа нет.
//
// **Маркеры рисует наша же дизайн-система.** `ViewProvider` из пакета
// умеет отрисовать flutter-виджет в картинку и отдать её движку карты —
// значит на карту едет тот самый `DsMapMarker`, что стоит в каталоге,
// а не его двойник, нарисованный отдельно и разошедшийся через месяц.
//
// **Кластеры считаем сами** (`marker_groups.dart`, с 01.10.2026). Движок
// MapKit сливал любую налезшую пару и считал на целом зуме; правило автора —
// «пара налезает свободно, с трёх сливаются» — в его настройки не входит.
// Зум мы знаем из камеры, проекция — обычный Меркатор.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:yandex_maps_mapkit/init.dart' as mapkit_init;
import 'package:yandex_maps_mapkit/mapkit.dart' as ymk;
import 'package:yandex_maps_mapkit/mapkit_factory.dart';
import 'package:yandex_maps_mapkit/ui_view.dart';
import 'package:yandex_maps_mapkit/yandex_map.dart';

import '../../data/app_data.dart';
import '../../data/content.dart';
import '../../data/location.dart';
import '../../ds/ds.dart';
import '../shell.dart';
import 'map_handle.dart';
import 'map_screen.dart' show topGap;
import 'marker_groups.dart';
import '../../data/snapshot_image.dart';
import '../../data/analytics.dart';

/// Ключ MapKit. Пусто — карты нет, и это не поломка, а честный запуск
/// без чужого ключа.
const mapKitKey = String.fromEnvironment('MAPKIT_KEY');

/// Есть ли чем показать настоящую карту.
bool get mapAvailable => mapKitKey.isNotEmpty;

/// Поднять картографию. Зовётся из `main` до запуска приложения: движку
/// нужен ключ раньше, чем на экране появится первая карта.
///
/// Жила прямо в `main.dart`; переехала сюда 08.10.2026 вместе с
/// телеграм-версией — в веб-сборку MapKit не входит вовсе
/// (`map_layer.dart`), и `main` не должен его знать.
Future<void> initMap() async {
  if (mapAvailable) {
    await mapkit_init.initMapkit(apiKey: mapKitKey, locale: 'ru_RU');
  }
}

/// Поле вокруг значка, в котором помещается его тень.
///
/// `ViewProvider` рисует виджет в картинку **ровно по его границам**:
/// всё, что за ними, обрезается. У `DS/Shadow/glow` размытие 28 и разлёт 2,
/// и без поля тень кластера резалась квадратом по краю круга
/// (автор, 10.09.2026). Поле 32 вмещает её целиком.
const _shadowRoom = 32.0;

/// Правило слияния. Обычно — предложение автора; на стенде долгое нажатие
/// на кнопку фильтров перебирает варианты (`ClusterRule`), чтобы мерить
/// на телефоне. Живёт в памяти, между запусками не помнится.
var clusterRule = ClusterRule.pairsFree;

/// Зум первого вида карты — см. `_frame`.
const _openZoom = 14.0;

class YandexLayer extends StatefulWidget {
  const YandexLayer({
    super.key,
    required this.gorodovye,
    required this.isFound,
    this.secretLayer = false,
    required this.onTap,
    required this.bottomInset,
    this.onReady,
    this.focus,
    this.focusSeq = 0,
    this.here,
  });

  /// На кого навести камеру. Приходит от «Показать на карте» в шторке.
  final Gorodovoy? focus;

  /// Номер просьбы навести. Растёт с каждым нажатием — так одну и ту же
  /// фигурку можно показать дважды подряд.
  final int focusSeq;

  /// Где стоит человек. Пусто — точки «ты здесь» нет.
  final Here? here;

  /// Сколько снизу занято системной панелью.
  ///
  /// На эту величину **поднимается сама карта**, а не что-либо внутри неё.
  ///
  /// Логотип Яндекса обязан быть виден — это условие лицензии MapKit.
  /// Прятался он потому, что карта шла до самого низа экрана и её нижний
  /// край, где логотип и стоит, уезжал под системную панель. Значит
  /// чинить надо границу карты, а не положение логотипа.
  ///
  /// **Логотип не двигаем никогда** (правило автора, 10.09.2026). Первая
  /// попытка отодвинула его через `logo.setPadding` — так делать нельзя:
  /// у логотипа своё место по лицензии, и приложение его не назначает.
  final double bottomInset;

  /// Отдать экрану ручку, когда карта создана.
  final ValueChanged<MapHandle>? onReady;

  /// Кого показывать. Список уже отфильтрован экраном.
  final List<Gorodovoy> gorodovye;

  /// Найден ли городовой — от этого зависит вид маркера.
  final bool Function(String id) isFound;

  /// Включён ли тайный слой: у городовых с тайным текстом появляется
  /// кружок с совой (`ds/screens/map.md`).
  final bool secretLayer;

  final void Function(Gorodovoy who) onTap;

  @override
  State<YandexLayer> createState() => _YandexLayerState();
}

class _YandexLayerState extends State<YandexLayer> {
  ymk.MapWindow? _window;
  ymk.MapObjectCollection? _layer;

  final _marks = <String, ymk.PlacemarkMapObject>{};
  final _figures = <String, ({Gorodovoy figure, bool found, bool secret})>{};

  /// Кружки кластеров. Пересоздаются, когда меняется состав групп.
  final _clusterMarks = <ymk.PlacemarkMapObject>[];

  /// Члены кластера по номеру кружка — для нажатия.
  final _clusterMembers = <String, List<ymk.Point>>{};

  /// Состав групп, уже разложенный на карте. Пересчёт на каждом кадре
  /// жеста дешёв, а трогать объекты карты — только когда состав сменился.
  String _grouped = '';

  /// Слушателей движок **не удерживает** — это прямо написано в его
  /// документации. Держим их сами, иначе сборщик мусора унесёт их
  /// в произвольный момент, и маркеры молча перестанут нажиматься.
  late final _taps = _Taps(_open);
  late final _camera = _Camera(_regroup);

  /// Что уже выложено на карту. Пересобираем слой только когда состав
  /// правда изменился: перекладывать сотню маркеров на каждой перерисовке
  /// экрана — верный способ уронить кадры.
  String _laid = '';
  int _layRevision = 0;

  /// Камера один раз ставится на обзор всех — при первой раскладке.
  /// Дальше её двигает только человек: перекладка маркеров после находки
  /// раньше каждый раз сбрасывала вид, и «Показать на карте» наводило
  /// на фигурку, чтобы тут же отъехать к обзору.
  bool _framed = false;

  /// Какую просьбу навести уже выполнили.
  int _focused = 0;

  /// Точка «ты здесь».
  ymk.PlacemarkMapObject? _you;

  @override
  void initState() {
    super.initState();
    // Движку нужно сказать, что карта на экране: без этого он не грузит
    // тайлы и не считает трафик лицензии.
    mapkit.onStart();
  }

  @override
  void dispose() {
    mapkit.onStop();
    super.dispose();
  }

  void _open(Object? userData) {
    if (userData is String && userData.startsWith('cluster:')) {
      final members = _clusterMembers[userData];
      if (members != null) _openCluster(members);
      return;
    }
    if (userData is String) {
      for (final g in widget.gorodovye) {
        if (g.id == userData) {
          widget.onTap(g);
          return;
        }
      }
    }
  }

  @override
  void didUpdateWidget(YandexLayer old) {
    super.didUpdateWidget(old);
    _lay();
    _placeYou();
    _aim();
  }

  /// Навести камеру на фигурку из шторки — близко, чтобы было видно,
  /// где именно она стоит, а не просто «где-то в этом районе».
  void _aim() {
    final window = _window;
    final who = widget.focus;
    if (window == null || who == null || widget.focusSeq == _focused) return;
    _focused = widget.focusSeq;
    window.map.move(
      ymk.CameraPosition(ymk.Point(latitude: who.lat, longitude: who.lon),
          zoom: 17.5, azimuth: 0, tilt: 0),
      animation:
          const ymk.Animation(type: ymk.AnimationType.Smooth, duration: 0.6),
    );
  }

  /// Показать меня.
  void _showMe() {
    final window = _window;
    if (window == null) return;
    final here = widget.here;
    if (here == null) {
      _frame(window);
      return;
    }
    window.map.move(
      ymk.CameraPosition(ymk.Point(latitude: here.lat, longitude: here.lon),
          zoom: 16.5, azimuth: 0, tilt: 0),
      animation:
          const ymk.Animation(type: ymk.AnimationType.Smooth, duration: 0.5),
    );
  }

  /// Точка «ты здесь»: `You` (`397:4153`) — круг 24 краской
  /// `surface-accent` с белым ободом 2 и тенью `glow`.
  void _placeYou() {
    final window = _window;
    final here = widget.here;
    if (window == null) return;
    if (here == null) {
      if (_you != null) {
        window.map.mapObjects.remove(_you!);
        _you = null;
      }
      return;
    }
    final point = ymk.Point(latitude: here.lat, longitude: here.lon);
    final you = _you;
    if (you != null) {
      you.geometry = point;
      return;
    }
    _you = window.map.mapObjects.addPlacemarkWithPoint(point)
      ..setView(ViewProvider(
        id: 'you',
        cacheable: true,
        builder: () => const Padding(
          padding: EdgeInsets.all(_shadowRoom),
          child: _YouDot(),
        ),
      ));
  }

  /// Разложить маркеры и подвинуть камеру.
  void _lay() {
    final window = _window;
    if (window == null) return;

    // Слой входит в ключ: включили — маркеры перекладываются со значками,
    // выключили — без них.
    final key = [
      widget.secretLayer,
      for (final g in widget.gorodovye) '${g.id}:${widget.isFound(g.id)}',
    ].join(',');
    if (key == _laid) return;
    _laid = key;
    final revision = ++_layRevision;
    if (defaultTargetPlatform == TargetPlatform.android &&
        _updateAndroidMarkerViews()) {
      return;
    }

    // **Картинки фигурок — в память до раскладки.** Движок снимает
    // с виджета битмап и кладёт его в свой кэш по `id`. Снимок
    // синхронный, а `AssetImage` читается с диска асинхронно: не успела
    // картинка — в кэш уедет пустой квадрат, и маркер останется пустым
    // навсегда. Видно это было как «кластер показывает 2, а фигурка
    // одна» (автор, 28.09.2026).
    final posters = [
      for (final g in widget.gorodovye) SnapshotImage(g.posterUrl),
    ];
    // Ошибка одной картинки не должна снести всю раскладку: `Future.wait`
    // падает на первой же, и карта осталась бы пустой.
    Future.wait([
      for (final p in posters)
        precacheImage(p, context).catchError((Object e) {
          if (kStand) debugPrint('[карта] не прочиталась картинка: $e');
        }),
    ]).then((_) {
      if (!mounted || _layRevision != revision || _window != window) return;
      _place(window);
    });
  }

  /// При переключении тайного слоя на том же составе меняются только совы.
  /// Сохраняем объекты MapKit: после очистки коллекции на неподвижной карте
  /// Android мог не показать одну из повторно добавленных фигурок до зума.
  bool _updateAndroidMarkerViews() {
    final figures = widget.gorodovye;
    if (!_framed ||
        _layer == null ||
        _figures.length != figures.length ||
        figures.any((g) => !identical(_figures[g.id]?.figure, g))) {
      return false;
    }

    for (final g in figures) {
      final previous = _figures[g.id]!;
      final found = widget.isFound(g.id);
      final secret = widget.secretLayer && g.hasSecret;
      if (previous.found == found && previous.secret == secret) continue;
      _figures[g.id] = (figure: g, found: found, secret: secret);
      if (_marks[g.id] case final mark?) {
        _setFigureView(mark, g, found, secret);
      }
    }
    return true;
  }

  /// Пересчитать группы на зуме [zoom] и, если состав сменился,
  /// переложить карту: членов кластера спрятать, кружки поставить.
  ///
  /// Зовётся на **каждом** движении камеры, а не только по остановке:
  /// 24 точки — это 276 расстояний, микросекунды. Зато слияние происходит
  /// ровно тогда, когда фигурки налезли, а не когда отпустили палец.
  void _regroup(double zoom) {
    final layer = _layer;
    if (layer == null || _figures.isEmpty) return;
    final ids = _figures.keys.toList();
    final groups = groupMarkers(
      [
        for (final (figure: figure, found: _, secret: _) in _figures.values)
          screenUnits(figure.lat, figure.lon, zoom),
      ],
      side: DsMapMarker.maxSide,
      rule: clusterRule,
    );
    final clusters = [
      for (final g in groups)
        if (g.length > 1) [for (final i in g) ids[i]]..sort(),
    ]..sort((a, b) => a.first.compareTo(b.first));
    final sig = '${clusterRule.name}|${clusters.map((c) => c.join(',')).join(';')}';
    if (sig == _grouped) return;
    _grouped = sig;

    for (final m in _clusterMarks) {
      layer.remove(m);
    }
    _clusterMarks.clear();
    _clusterMembers.clear();

    final hidden = {for (final c in clusters) ...c};
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    for (final id in ids) {
      final visible = !hidden.contains(id);
      // На iOS фигурки могут оставаться пустыми после visible = true.
      // При распаде кластера создаём новые видимые метки с готовым видом.
      if (ios && !visible) {
        final mark = _marks.remove(id);
        if (mark != null) layer.remove(mark);
        continue;
      }
      final (:figure, :found, :secret) = _figures[id]!;
      final mark = _marks[id] ??= _addFigure(layer, figure, found, secret);
      if (!ios) mark.visible = visible;
    }

    for (final (n, members) in clusters.indexed) {
      final pts = [
        for (final id in members)
          ymk.Point(
            latitude: _figures[id]!.figure.lat,
            longitude: _figures[id]!.figure.lon,
          ),
      ];
      final key = 'cluster:$n';
      _clusterMembers[key] = pts;
      final mark = layer.addPlacemarkWithPoint(ymk.Point(
        latitude: pts.map((p) => p.latitude).reduce((a, b) => a + b) /
            pts.length,
        longitude: pts.map((p) => p.longitude).reduce((a, b) => a + b) /
            pts.length,
      ))
        ..userData = key
        // Кружок поверх фигурок: он сводка того, что под ним.
        ..zIndex = 1000
        ..setView(ViewProvider(
          id: 'cluster:${members.length}',
          cacheable: true,
          builder: () => Padding(
            padding: const EdgeInsets.all(_shadowRoom),
            child: DsMapMarker(
                type: DsMarkerType.cluster, count: members.length),
          ),
        ));
      mark.addTapListener(_taps);
      _clusterMarks.add(mark);
    }
    if (kStand) {
      debugPrint('[кластер] зум ${zoom.toStringAsFixed(2)}, '
          '${clusterRule.label}: ${clusters.map((c) => c.length).toList()}');
    }
  }

  /// Стенд: следующее правило, сразу на карте.
  String _nextRule() {
    const all = ClusterRule.values;
    clusterRule = all[(all.indexOf(clusterRule) + 1) % all.length];
    final window = _window;
    if (window != null) _regroup(window.map.cameraPosition.zoom);
    return clusterRule.label;
  }

  ymk.PlacemarkMapObject _addFigure(
    ymk.MapObjectCollection collection,
    Gorodovoy g,
    bool found,
    bool secret,
  ) {
    // Вид задаётся **в колбэке создания**, а не после: колбэк движок
    // зовёт до того, как объявит объект коллекции («Callback will be
    // called before MapObjectCollectionListener#onMapObjectAdded»).
    // Маркер, попавший в кластер раньше, чем ему поставили вид,
    // при распаде кластера остаётся пустым — фигурка «пропадает»
    // (автор, 28.09.2026: «был кластер на 2, при приближении
    // осталась 1»).
    late final ymk.PlacemarkMapObject mark;
    collection.addPlacemarkWithCallback(
        ymk.PlacemarkCreatedCallback(onPlacemarkCreated: (placemark) {
      mark = placemark;
      placemark.geometry = ymk.Point(latitude: g.lat, longitude: g.lon);
      // Городовой в маркере узнаётся по id: сам объект движку отдавать
      // нельзя, он живёт по ту сторону границы с натуральным кодом.
      placemark.userData = g.id;
      _setFigureView(placemark, g, found, secret);
    }));
    mark.addTapListener(_taps);
    // Налезшие фигурки: **южная впереди**. Кто ниже на экране, тот
    // ближе к смотрящему — так стоят предметы на столе, и так глаз
    // читает глубину без подсказок.
    mark.zIndex = -g.lat;
    return mark;
  }

  void _setFigureView(
      ymk.PlacemarkMapObject mark, Gorodovoy g, bool found, bool secret) {
    // Найденный мельче и с галочкой, ненайденный крупнее: в городе
    // ищут именно вторых.
    final type = found ? DsMarkerType.found : DsMarkerType.fresh;
    final side = DsMapMarker.sideOf(type);
    final poster = SnapshotImage(g.posterUrl);
    mark.setViewWithStyle(
      ViewProvider(
        id: '${g.id}:$found:$secret:${g.posterUrl}',
        cacheable: true,
        builder: () async {
          // MapKit может запросить снимок после того, как постер ушёл
          // из кэша Flutter. Дожидаемся его перед отрисовкой маркера,
          // иначе MapKit закэширует только значок тайного слоя и галочку.
          if (mounted) {
            await precacheImage(poster, context);
          }
          return Padding(
            padding: const EdgeInsets.all(_shadowRoom),
            child: DsMapMarker(type: type, secret: secret, figure: poster),
          );
        },
      ),
      ymk.IconStyle(
        // Маркер стоит над точкой. Якорь учитывает прозрачное поле
        // вокруг фигурки, отведённое под тень.
        anchor: math.Point<double>(
            0.5, (_shadowRoom + side) / (side + 2 * _shadowRoom)),
      ),
    );
  }

  /// Сама раскладка — после того, как картинки прочитаны.
  void _place(ymk.MapWindow window) {
    _layer?.clear();
    _marks.clear();
    _figures.clear();
    _clusterMarks.clear();
    _clusterMembers.clear();
    _grouped = '';
    _layer ??= window.map.mapObjects.addCollection();

    for (final g in widget.gorodovye) {
      _figures[g.id] = (
        figure: g,
        found: widget.isFound(g.id),
        secret: widget.secretLayer && g.hasSecret,
      );
    }

    // Радиус — две трети маркера: пересекаться разрешено на треть. Решение автора 28.09.2026: «допустимое
    // расстояние между фигурками 0, они могут стоять вообще вплотную…
    // надо избежать сплошных кругов с цифрами, убрать только совсем
    // жёсткую кашу». По ширине маркера (72) круги съедали всю карту:
    // на обзорном зуме из пятнадцати городовых оставалось три значка.
    // Ноль ставить нельзя — это «никогда не сливать», и куча вернётся
    // целиком. Дальше подбирали глазами: 72 (не пересекаться вовсе) —
    // «вся карта в бесконечных кругах»; 36 (пересечение вполовину) —
    // «вид из кучи цифр всё ещё мало привлекателен»; 16 (на три
    // четверти) — слишком, фигурки лезут друг на друга. Решение
    // автора 28.09.2026: «давай на 1/3 или 1/4 разрешим пересекаться».
    // Взята треть — из двух она даёт кружков меньше.
    //
    // **Все эти пробы шли с ошибкой в два раза.** Движок считал кластеры
    // на целом зуме, и на дробном порог на экране гулял от радиуса до
    // двух радиусов (см. [_radiusAt]). Оценки «мало привлекателен» и
    // «лезут друг на друга» даны на карте, где слипание наступало раньше
    // обещанного. С 30.09.2026 порог держится точно; если кружков станет
    // слишком много — это повод вернуться к доле, а не к старому радиусу.
    //
    // Почему это возвращает старую беду. Кружок кластера встаёт
    // в **среднюю точку** своих членов, а не на место одного из них,
    // и отдельная фигурка, стоящая дальше радиуса от каждого члена,
    // всё равно может оказаться вплотную к этой средней. Чем меньше
    // радиус, тем это чаще: при 36 на зуме открытия налезаний нет,
    // при 16 они возвращаются. Размен сделан осознанно — кружков
    // на карте должно быть мало.
    //
    // **Полной гарантии радиусом не добиться** — она требует, чтобы
    // кружок 40 и фигурка 80 расходились на 60 точек, а это уже те
    // самые сплошные круги. Настоящее лекарство — рисовать кластер
    // не отдельным кружком, а фигуркой с числом в углу; это правка
    // макета, и она за автором.
    //
    // `minZoom` — **зум, начиная с которого кластеры ещё показываются**;
    // на всех более детальных они распадаются («Minimal zoom level that
    // displays clusters. All placemarks will be rendered separately at
    // more detailed zoom levels»). Стояло 11 — и с двенадцатого зума
    // кластеров не было вовсе, а расходятся городовые только к
    // семнадцатому: белка и такса стоят в 47 метрах, саламандра и мыши
    // в 94. Пять зумов подряд карта показывала кучу (автор, 28.09.2026:
    // «в центре вот такая каша»). Ставим предел шкалы — пусть решает
    // радиус, а не отдельный порог.
    //
    // **С 01.10.2026 всё выше — история.** Группы считает `_regroup`
    // по `marker_groups.dart`; правило автора — пары налезают свободно,
    // с трёх сливаются на трети. Прошлые оценки сохранены, потому что
    // по ним видно, от чего уходили.
    _regroup(window.map.cameraPosition.zoom);
    if (kStand) {
      debugPrint('[карта] выложено маркеров: ${widget.gorodovye.length}');
    }
    if (!_framed) {
      _framed = true;
      // Пришли с «Показать на карте» — сразу к фигурке, без обзора.
      if (widget.focus != null && widget.focusSeq != _focused) {
        _aim();
      } else {
        _frame(window);
      }
    }
  }

  /// Первый вид карты: середина набора, зум 13.
  ///
  /// Не рамка по крайним координатам, как было. Рамка обязана вместить
  /// и одиночку у Речного вокзала, а он в двенадцати километрах от
  /// остальных — карта открывалась на зуме, где весь центр сжимался
  /// в пару кружков с числами. Человек должен с первого взгляда видеть
  /// фигурки, а не цифры (автор, 28.09.2026).
  ///
  /// Центр — **медиана** координат, а не среднее: среднее утягивает
  /// тот же одиночка, медиана остаётся в центре города.
  ///
  /// Зум 14, а не 13: при разрешённом пересечении в треть фигурки на
  /// тринадцатом из пятнадцати городовых фигурками видны только три,
  /// остальные в кружках, — а открываться карта должна фигурками.
  /// На четырнадцатом их восемь, окно примерно 2,6×4,1 км.
  void _frame(ymk.MapWindow window) {
    if (widget.gorodovye.isEmpty) return;
    final lats = [for (final g in widget.gorodovye) g.lat]..sort();
    final lons = [for (final g in widget.gorodovye) g.lon]..sort();
    window.map.move(ymk.CameraPosition(
        ymk.Point(latitude: _median(lats), longitude: _median(lons)),
        zoom: _openZoom,
        azimuth: 0,
        tilt: 0));
  }

  /// Середина отсортированного ряда. Чётной длине — среднее двух средних.
  static double _median(List<double> sorted) {
    final n = sorted.length;
    return n.isOdd
        ? sorted[n ~/ 2]
        : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }

  /// Нажали кластер — подъехать так, чтобы он распался.
  ///
  /// Без этого кластер на тесной карте становится тупиком: по белому
  /// кружку с числом хочется ткнуть, а он молчит. Рамка — по крайним
  /// точкам тех, кто внутри; фигурки разъезжаются по экрану, и дальше
  /// нажимается уже конкретный городовой.
  void _openCluster(List<ymk.Point> members) {
    Analytics.cluster(members.length);
    final window = _window;
    if (window == null) return;
    var minLat = 90.0, maxLat = -90.0, minLon = 180.0, maxLon = -180.0;
    for (final p in members) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }
    if (minLat > maxLat) return;
    // Рамка считается **не по всему экрану**, а по окну, отступившему
    // от краёв. Иначе крайние точки встают ровно в границу, а фигурка
    // стоит над своей точкой и шире её — половину маркера срезает
    // (автор, 28.09.2026: «фигурки встают центром в границу экрана»).
    //
    // Сверху отступ больше: там и фигурка целиком над точкой, и кнопки
    // поверх карты. Снизу хватает таб-бара с системной полосой.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final insets = MediaQuery.paddingOf(context);
    const air = Space.s16;
    const marker = DsMapMarker.maxSide;
    final side = (marker / 2 + air) * dpr;
    final top = (insets.top + topGap + Sizes.touchMin + air + marker) * dpr;
    final bottom = (widget.bottomInset + Navbar.reserve + air) * dpr;
    final w = window.width().toDouble();
    final h = window.height().toDouble();
    final fit = window.map.cameraPositionForGeometry(
      ymk.Geometry.fromBoundingBox(ymk.BoundingBox(
        ymk.Point(latitude: minLat, longitude: minLon),
        ymk.Point(latitude: maxLat, longitude: maxLon),
      )),
      focusRect: (w - side * 2 > 0 && h - top - bottom > 0)
          ? ymk.ScreenRect(ymk.ScreenPoint(x: side, y: top),
              ymk.ScreenPoint(x: w - side, y: h - bottom))
          : null,
    );
    // Рамка по совпавшим точкам вырождается, и подобранный зум может
    // оказаться не ближе нынешнего — тогда нажатие выглядело бы как
    // «ничего не произошло». Шаг вперёд обязателен.
    final now = window.map.cameraPosition;
    final zoom = math.max(fit.zoom, now.zoom + 1).clamp(2.0, 19.0);
    window.map.move(
      ymk.CameraPosition(fit.target, zoom: zoom, azimuth: 0, tilt: 0),
      animation:
          const ymk.Animation(type: ymk.AnimationType.Smooth, duration: 0.5),
    );
  }

  /// Шаг зума. Единица — это вдвое: так устроена шкала у всех карт.
  void _zoomBy(double step) {
    final window = _window;
    if (window == null) return;
    final now = window.map.cameraPosition;
    window.map.move(
      ymk.CameraPosition(now.target,
          zoom: (now.zoom + step).clamp(2, 19),
          azimuth: now.azimuth,
          tilt: now.tilt),
      // С анимацией, а не рывком: карта — единственное место, где рывок
      // читается как сбой связи, а не как быстрый интерфейс.
      animation:
          const ymk.Animation(type: ymk.AnimationType.Smooth, duration: 0.25),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        // На Android карта кончается там, где начинается системная панель.
        // Не «на весь экран под панель»: тогда её нижняя полоса —
        // а вместе с ней логотип — оказывается под чужим интерфейсом.
        //
        // На iPhone панели нет: внизу только тонкий индикатор «домой»,
        // и под ним видно содержимое. Отступ там давал пустую полосу
        // в 34 pt под картой (автор, 05.10.2026: «зачем вообще на айфоне
        // эта полоса?»). Поэтому на iOS карта идёт до края экрана.
        // Где при этом встанет логотип — проверяется на телефоне:
        // двигать его сами мы не вправе (см. `bottomInset`).
        padding: EdgeInsets.only(
            bottom: defaultTargetPlatform == TargetPlatform.iOS
                ? 0
                : widget.bottomInset),
        child: YandexMap(
          onMapCreated: (window) {
            _window = window;
            window.map.addCameraListener(_camera);
            _laid = '';
            _framed = false;
            _lay();
            _placeYou();
            widget.onReady?.call(MapHandle(
              zoomBy: _zoomBy,
              showMe: _showMe,
              nextRule: _nextRule,
            ));
          },
        ),
      );
}

/// Движение камеры: на каждом кадре — пересчёт групп.
class _Camera implements ymk.MapCameraListener {
  _Camera(this.onMoved);

  final void Function(double zoom) onMoved;

  @override
  void onCameraPositionChanged(ymk.Map map, ymk.CameraPosition position,
      ymk.CameraUpdateReason reason, bool finished) {
    onMoved(position.zoom);
  }
}

/// Нажатия по маркерам.
class _Taps implements ymk.MapObjectTapListener {
  _Taps(this.onTap);

  final void Function(Object? userData) onTap;

  @override
  bool onMapObjectTap(ymk.MapObject mapObject, ymk.Point point) {
    onTap(mapObject.userData);
    // `true` — нажатие обработано, дальше по карте не идёт. Иначе тап
    // по фигурке считался бы ещё и тапом по карте под ней.
    return true;
  }
}

/// Точка «ты здесь». Числа с `You` (`397:4153`).
class _YouDot extends StatelessWidget {
  const _YouDot();

  @override
  Widget build(BuildContext context) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: S.surfaceAccent,
          shape: BoxShape.circle,
          border: Border.all(color: S.surfaceDefault, width: 2),
          boxShadow: Shadows.glow,
        ),
      );
}
