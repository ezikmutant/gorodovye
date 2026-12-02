// Карта в Телеграме: веб-версия Яндекс Карт (JavaScript API 3) под
// интерфейсом карты. Двойник `yandex_layer.dart` — снаружи они одинаковы
// (`map_layer.dart`), внутри повторяют одни и те же решения автора:
// маркеры из дизайн-системы, слияние по `marker_groups.dart`, первый вид
// по медиане, «Показать на карте» крупным планом. Почему так, а не иначе, —
// в комментариях `yandex_layer.dart`; здесь только то, чем веб отличается.
//
// **Ключ.** У веб-карты свой ключ — «JavaScript API и HTTP Геокодер», не
// ключ MapKit. Приходит через `--dart-define=YANDEX_JS_KEY=…` из
// `_private!/yandex-js.key` (`app/tool/build.sh --telegram`). Нет ключа или
// карта не загрузилась — заглушка, как на телефоне без ключа.
//
// **Маркеры — картинки.** Веб-карта рисует маркер обычным элементом
// страницы, и flutter-виджет туда не вставить. Поэтому `DsMapMarker`
// печатается в картинку — так же, как MapKit делает это на телефоне
// (`ViewProvider`), — и карта показывает уже её.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../../data/analytics.dart';
import '../../data/content.dart';
import '../../data/location.dart';
import '../../data/snapshot_image.dart';
import '../../ds/ds.dart';
import '../shell.dart';
import 'map_handle.dart';
import 'map_screen.dart' show topGap;
import 'marker_groups.dart';

const _key = String.fromEnvironment('YANDEX_JS_KEY');

bool _loaded = false;

/// Есть ли чем показать настоящую карту: ключ есть, и скрипт карты
/// загрузился.
bool get mapAvailable => _loaded;

/// Подгрузить скрипт карты. Ждём не дольше восьми секунд: медленная сеть
/// не должна держать белый экран — откроется заглушка, остальное работает.
Future<void> initMap() async {
  if (_key.isEmpty) return;
  try {
    _loaded = (await _loadMap(_key).toDart.timeout(const Duration(seconds: 8)))
        .toDart;
  } catch (_) {
    _loaded = false;
  }
}

@JS('gorodovye.loadMap')
external JSPromise<JSBoolean> _loadMap(String key);

@JS('gorodovye.createMap')
external _JsMap _createMap(
    web.HTMLElement el, double lon, double lat, double zoom, JSFunction onMove);

/// Карта на странице. Методы — функции моста с картой первым аргументом:
/// язык проекта (Dart 3.1) ещё без `extension type`.
typedef _JsMap = JSObject;

@JS('gorodovye.mapPut')
external void _put(
    _JsMap map,
    String id,
    double lon,
    double lat,
    String url,
    double w,
    double h,
    double ax,
    double ay,
    double pad,
    double side,
    int z,
    JSFunction? onTap);

@JS('gorodovye.mapShow')
external void _show(_JsMap map, String id, bool visible);

@JS('gorodovye.mapDrop')
external void _drop(_JsMap map, String id);

@JS('gorodovye.mapMove')
external void _move(_JsMap map, double lon, double lat, double zoom, int ms);

@JS('gorodovye.mapZoom')
external double _zoom(_JsMap map);

@JS('gorodovye.mapLon')
external double _lon(_JsMap map);

@JS('gorodovye.mapLat')
external double _lat(_JsMap map);

@JS('gorodovye.mapDestroy')
external void _destroy(_JsMap map);

/// Поле вокруг значка под тень — как `_shadowRoom` в `yandex_layer.dart`.
const _shadowRoom = 32.0;

/// Зум первого вида карты — как `_openZoom` в `yandex_layer.dart`.
const _openZoom = 14.0;

/// Правило слияния. На стенде перебирается долгим нажатием — как на телефоне.
var clusterRule = ClusterRule.pairsFree;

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

  final Gorodovoy? focus;
  final int focusSeq;
  final Here? here;
  final double bottomInset;
  final ValueChanged<MapHandle>? onReady;
  final List<Gorodovoy> gorodovye;
  final bool Function(String id) isFound;
  final bool secretLayer;
  final void Function(Gorodovoy who) onTap;

  @override
  State<YandexLayer> createState() => _YandexLayerState();
}

class _YandexLayerState extends State<YandexLayer> {
  _JsMap? _map;

  /// Где стоят выложенные городовые: id → (широта, долгота).
  final _points = <String, (double, double)>{};

  /// Кружки кластеров на карте и их члены — для нажатия.
  final _clusterIds = <String>[];
  final _clusterMembers = <String, List<(double, double)>>{};

  String _grouped = '';
  String _laid = '';
  int _focused = 0;
  bool _youPlaced = false;

  /// Номер раскладки: пока печатались картинки, могла начаться следующая.
  int _laySeq = 0;
  int _groupSeq = 0;

  late final JSFunction _onMove = ((JSNumber zoom) {
    _regroup(zoom.toDartDouble);
  }).toJS;

  late final JSFunction _onTapMark = ((JSString id) {
    _open(id.toDart);
  }).toJS;

  @override
  void dispose() {
    final map = _map;
    if (map != null) _destroy(map);
    _map = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(YandexLayer old) {
    super.didUpdateWidget(old);
    _lay();
    _placeYou();
    _aim();
  }

  void _created(Object element) {
    final el = element as web.HTMLElement;
    // Свой слой страницы (`isolation`): маркеры карты стоят друг над
    // другом через z-index, и без своего слоя южная фигурка вылезала поверх
    // таб-бара и кнопок — они нарисованы приложением над картой.
    el.style
      ..width = '100%'
      ..height = '100%'
      ..position = 'relative'
      ..overflow = 'hidden'
      ..setProperty('isolation', 'isolate');
    // Карте нужен уже стоящий на странице элемент с размером: создаём её
    // после кадра, в котором элемент встал.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final (lat, lon) = _firstView();
      final focus = widget.focus;
      final aimed = focus != null && widget.focusSeq != _focused;
      if (aimed) _focused = widget.focusSeq;
      _map = _createMap(el, aimed ? focus.lon : lon, aimed ? focus.lat : lat,
          aimed ? 17.5 : _openZoom, _onMove);
      _laid = '';
      _lay();
      _placeYou();
      widget.onReady?.call(MapHandle(
        zoomBy: _zoomBy,
        showMe: _showMe,
        nextRule: _nextRule,
      ));
    });
  }

  void _open(String id) {
    if (id.startsWith('cluster:')) {
      final members = _clusterMembers[id];
      if (members != null) _openCluster(members);
      return;
    }
    for (final g in widget.gorodovye) {
      if (g.id == id) {
        widget.onTap(g);
        return;
      }
    }
  }

  void _aim() {
    final map = _map;
    final who = widget.focus;
    if (map == null || who == null || widget.focusSeq == _focused) return;
    _focused = widget.focusSeq;
    _move(map, who.lon, who.lat, 17.5, 600);
  }

  void _showMe() {
    final map = _map;
    if (map == null) return;
    final here = widget.here;
    if (here == null) {
      final (lat, lon) = _firstView();
      _move(map, lon, lat, _openZoom, 500);
      return;
    }
    _move(map, here.lon, here.lat, 16.5, 500);
  }

  void _zoomBy(double step) {
    final map = _map;
    if (map == null) return;
    // Центр остаётся, где был.
    _move(map, _lon(map), _lat(map), (_zoom(map) + step).clamp(2.0, 19.0), 250);
  }

  String _nextRule() {
    const all = ClusterRule.values;
    clusterRule = all[(all.indexOf(clusterRule) + 1) % all.length];
    final map = _map;
    if (map != null) {
      _grouped = '';
      _regroup(_zoom(map));
    }
    return clusterRule.label;
  }

  /// Точка «ты здесь» — `_YouDot`, как на телефоне.
  Future<void> _placeYou() async {
    final map = _map;
    if (map == null) return;
    final here = widget.here;
    if (here == null) {
      if (_youPlaced) _drop(map, 'you');
      _youPlaced = false;
      return;
    }
    final img = await _MarkerImages.of(
        'you', () => const _YouDot(), context);
    if (!mounted || _map != map || widget.here == null) return;
    final h = widget.here!;
    _put(map, 'you', h.lon, h.lat, img.url, img.w, img.h, img.w / 2, img.h / 2,
        0, 0, _zTop + 1, null);
    _youPlaced = true;
  }

  /// Разложить маркеры: напечатать картинки, потом выложить.
  Future<void> _lay() async {
    final map = _map;
    if (map == null) return;
    final key = [
      widget.secretLayer,
      for (final g in widget.gorodovye) '${g.id}:${widget.isFound(g.id)}',
    ].join(',');
    if (key == _laid) return;
    _laid = key;
    final seq = ++_laySeq;

    // Постеры — в память до печати, иначе в картинку уедет пустой
    // квадрат (`yandex_layer.dart`, «Картинки фигурок — в память»).
    await Future.wait([
      for (final g in widget.gorodovye)
        precacheImage(SnapshotImage(g.posterUrl), context)
            .catchError((Object _) {}),
    ]);
    if (!mounted) return;

    final who = [...widget.gorodovye];
    final images = await Future.wait([
      for (final g in who) _markerFor(g),
    ]);
    if (!mounted || seq != _laySeq || _map != map) return;

    for (final id in _points.keys) {
      _drop(map, id);
    }
    for (final id in _clusterIds) {
      _drop(map, id);
    }
    _points.clear();
    _clusterIds.clear();
    _clusterMembers.clear();
    _grouped = '';

    for (final (i, g) in who.indexed) {
      final img = images[i];
      final side = DsMapMarker.sideOf(
          widget.isFound(g.id) ? DsMarkerType.found : DsMarkerType.fresh);
      // Якорь — низ середины значка: маркер стоит над точкой.
      _put(map, g.id, g.lon, g.lat, img.url, img.w, img.h, img.w / 2,
          _shadowRoom + side, _shadowRoom, side, _southFirst(g.lat),
          _onTapMark);
      _points[g.id] = (g.lat, g.lon);
    }
    _regroup(_zoom(map));
  }

  Future<_MarkerImage> _markerFor(Gorodovoy g) {
    final found = widget.isFound(g.id);
    final type = found ? DsMarkerType.found : DsMarkerType.fresh;
    final secret = widget.secretLayer && g.hasSecret;
    return _MarkerImages.of(
      '${g.id}:$found:$secret:${g.posterUrl}',
      () => DsMapMarker(
          type: type, secret: secret, figure: SnapshotImage(g.posterUrl)),
      context,
    );
  }

  /// Южная впереди — как на телефоне. Слой страницы — целое число.
  static int _southFirst(double lat) => ((90 - lat) * 100000).round();
  static const _zTop = 100000000;

  Future<void> _regroup(double zoom) async {
    final map = _map;
    if (map == null || _points.isEmpty) return;
    final ids = _points.keys.toList();
    final groups = groupMarkers(
      [
        for (final id in ids)
          screenUnits(_points[id]!.$1, _points[id]!.$2, zoom),
      ],
      side: DsMapMarker.maxSide,
      rule: clusterRule,
    );
    final clusters = [
      for (final g in groups)
        if (g.length > 1) [for (final i in g) ids[i]]..sort(),
    ]..sort((a, b) => a.first.compareTo(b.first));
    final sig =
        '${clusterRule.name}|${clusters.map((c) => c.join(',')).join(';')}';
    if (sig == _grouped) return;
    _grouped = sig;
    final seq = ++_groupSeq;

    final images = await Future.wait([
      for (final members in clusters)
        _MarkerImages.of(
          'cluster:${members.length}',
          () => DsMapMarker(type: DsMarkerType.cluster, count: members.length),
          context,
        ),
    ]);
    if (!mounted || seq != _groupSeq || _map != map) return;

    for (final id in _clusterIds) {
      _drop(map, id);
    }
    _clusterIds.clear();
    _clusterMembers.clear();

    final hidden = {for (final c in clusters) ...c};
    for (final id in ids) {
      _show(map, id, !hidden.contains(id));
    }

    const side = 40.0; // DsMapMarker.sideOf(DsMarkerType.cluster)
    for (final (n, members) in clusters.indexed) {
      final pts = [for (final id in members) _points[id]!];
      final key = 'cluster:$n';
      _clusterMembers[key] = pts;
      _clusterIds.add(key);
      final img = images[n];
      final lat = pts.map((p) => p.$1).reduce((a, b) => a + b) / pts.length;
      final lon = pts.map((p) => p.$2).reduce((a, b) => a + b) / pts.length;
      // У кружка якорь — его центр: так на телефоне его ставит MapKit
      // (якорь по умолчанию), и так он встаёт в среднюю точку членов.
      _put(map, key, lon, lat, img.url, img.w, img.h, img.w / 2, img.h / 2,
          _shadowRoom, side, _zTop, _onTapMark);
    }
  }

  /// Первый вид: медиана координат — см. `_frame` в `yandex_layer.dart`.
  (double, double) _firstView() {
    if (widget.gorodovye.isEmpty) return (55.7558, 37.6173);
    final lats = [for (final g in widget.gorodovye) g.lat]..sort();
    final lons = [for (final g in widget.gorodovye) g.lon]..sort();
    return (_median(lats), _median(lons));
  }

  static double _median(List<double> sorted) {
    final n = sorted.length;
    return n.isOdd
        ? sorted[n ~/ 2]
        : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }

  /// Нажали кластер — подъехать так, чтобы он распался. Рамка — по окну,
  /// отступившему от краёв, как в `yandex_layer.dart`. Веб-карта рамку
  /// с отступами не считает, поэтому зум и центр считаются здесь, в той же
  /// проекции, что и слияние (`screenUnits`).
  void _openCluster(List<(double, double)> members) {
    Analytics.cluster(members.length);
    final map = _map;
    final size = context.size;
    if (map == null || size == null || members.isEmpty) return;
    var minLat = 90.0, maxLat = -90.0, minLon = 180.0, maxLon = -180.0;
    for (final (lat, lon) in members) {
      minLat = math.min(minLat, lat);
      maxLat = math.max(maxLat, lat);
      minLon = math.min(minLon, lon);
      maxLon = math.max(maxLon, lon);
    }
    final insets = MediaQuery.paddingOf(context);
    const air = Space.s16;
    const marker = DsMapMarker.maxSide;
    const side = marker / 2 + air;
    final top = insets.top + topGap + Sizes.touchMin + air + marker;
    final bottom = Navbar.reserve + air;
    final w = size.width - side * 2;
    final h = size.height - widget.bottomInset - top - bottom;

    final a = screenUnits(maxLat, minLon, 0);
    final b = screenUnits(minLat, maxLon, 0);
    final dx = (b.x - a.x).abs(), dy = (b.y - a.y).abs();
    var fit = 19.0;
    if (w > 0 && h > 0) {
      final fx = dx > 0 ? w / dx : double.infinity;
      final fy = dy > 0 ? h / dy : double.infinity;
      final f = math.min(fx, fy);
      if (f.isFinite) fit = math.log(f) / math.ln2;
    }
    final zoom = math.max(fit, _zoom(map) + 1).clamp(2.0, 19.0);

    // Середина рамки встаёт в середину окна, а окно сдвинуто от центра
    // карты: сверху отступ больше, чем снизу.
    final scale = math.pow(2, zoom).toDouble();
    final cx = (a.x + b.x) / 2 * scale;
    final cy = (a.y + b.y) / 2 * scale;
    final mapH = size.height - widget.bottomInset;
    final shift = (top + (mapH - top - bottom) / 2) - mapH / 2;
    final (lat, lon) = _fromUnits(cx, cy - shift, zoom);
    _move(map, lon, lat, zoom, 500);
  }

  /// Обратно из экранных единиц в широту и долготу.
  static (double, double) _fromUnits(double x, double y, double zoom) {
    final world = 256 * math.pow(2, zoom).toDouble();
    final lon = x / world * 360 - 180;
    final n = math.pi - 2 * math.pi * y / world;
    final lat = 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    return (lat, lon);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: widget.bottomInset),
        child: HtmlElementView.fromTagName(
          tagName: 'div',
          onElementCreated: _created,
        ),
      );
}

/// Готовая картинка маркера: адрес и размер в точках экрана.
class _MarkerImage {
  const _MarkerImage(this.url, this.w, this.h);

  final String url;
  final double w;
  final double h;
}

/// Печать маркеров в картинки — с кэшем по ключу, как `cacheable` у MapKit:
/// одна фигурка в одном состоянии печатается один раз.
abstract final class _MarkerImages {
  static final _cache = <String, Future<_MarkerImage>>{};

  static Future<_MarkerImage> of(
      String key, Widget Function() build, BuildContext context) {
    final view = View.of(context);
    return _cache[key] ??= _print(
      Padding(padding: const EdgeInsets.all(_shadowRoom), child: build()),
      view,
    ).catchError((Object e) {
      _cache.remove(key);
      throw e;
    });
  }

  /// Виджет вне экрана — в PNG. Тот же порядок, что у `ViewProvider`
  /// из MapKit: дерево строится отдельно от приложения, раскладывается,
  /// рисуется и снимается.
  static Future<_MarkerImage> _print(Widget child, ui.FlutterView view) async {
    final boundary = RenderRepaintBoundary();
    final media = MediaQueryData.fromView(view);
    final renderView = _OffscreenView(view, boundary);
    final pipeline = PipelineOwner()..rootNode = renderView;
    renderView.prepareInitialFrame();
    var dirty = false;
    final build = BuildOwner(
        focusManager: FocusManager(), onBuildScheduled: () => dirty = true);
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: MediaQuery(
        data: media,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: IntrinsicHeight(child: IntrinsicWidth(child: child)),
        ),
      ),
    ).attachToRenderTree(build);

    void frame() {
      build.buildScope(root);
      pipeline
        ..flushLayout()
        ..flushCompositingBits()
        ..flushPaint();
    }

    frame();
    // Картинка в кэше отдаётся не в том же построении, а следующим
    // запросом перестройки — дорисовываем, пока дерево просит.
    for (var i = 0; i < 3 && dirty; i++) {
      dirty = false;
      frame();
    }
    final image = await boundary.toImage(pixelRatio: media.devicePixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final w = boundary.size.width, h = boundary.size.height;
    image.dispose();
    build.finalizeTree();
    if (bytes == null) throw StateError('маркер не напечатался');
    return _MarkerImage(
      'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}',
      w,
      h,
    );
  }
}

class _OffscreenView extends RenderView {
  _OffscreenView(ui.FlutterView view, RenderRepaintBoundary boundary)
      : super(
          child: RenderPositionedBox(child: boundary),
          configuration: ViewConfiguration.fromView(view),
          view: view,
        );

  @override
  void compositeFrame() {}
}

/// Точка «ты здесь» — как `_YouDot` в `yandex_layer.dart` (`397:4153`).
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
