// Один источник данных на всё приложение.
//
// Держит разные вещи и не смешивает их: контент из снапшота, находки,
// то, что приложение помнит между запусками, и то, где стоит человек
// (`content.dart`, `finds.dart`, `store.dart`, `location.dart`). Экраны
// читают отсюда, а не из ассетов и плагинов напрямую.
//
// `InheritedWidget`, а не глобальная переменная: экран получает данные
// оттуда же, откуда получает размеры и отступы, и перестраивается сам,
// когда они меняются. Глобальная переменная про изменение не сообщает.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'content.dart';
import 'finds.dart';
import 'location.dart';
import 'store.dart';
import 'media.dart';
import 'network.dart';
import 'snapshot_update.dart';
import 'analytics.dart';

/// Стенд: отладочные ручки, которых нет в продуктовой сборке.
///
///     app/tool/build.sh --stand
///
/// Сейчас их три: долгий тап по счётчику альбома перебирает наборы находок,
/// пять нажатий на «показать меня» переносят городового к тебе, кнопка
/// внизу «О Городовых» сбрасывает приложение к первому запуску.
///
/// **Сборка при этом честная, `--release`.** Отладочная врёт про анимации,
/// а состояния надо смотреть на телефоне. Без флага константа `false`,
/// и ветки с ручками выбрасываются компилятором целиком.
const bool kStand = bool.fromEnvironment('stand');

/// Данные приложения в дереве виджетов.
class AppData extends InheritedWidget {
  const AppData({
    super.key,
    required this.snapshot,
    required this.finds,
    required this.scenario,
    required this.onScenario,
    required this.onFound,
    required this.onUnfound,
    required this.onboarded,
    required this.onOnboarded,
    required this.secretLayer,
    required this.toggleSecretLayer,
    required this.aboutSeen,
    required this.setAboutSeen,
    required this.here,
    required this.askLocation,
    required this.recheckLocation,
    required this.locationGranted,
    required this.locationRefusals,
    required this.moveToMe,
    required this.reset,
    required this.photos,
    required this.onPhoto,
    required this.onPhotoDeleted,
    required this.lastSleeping,
    required this.onSleeping,
    required this.online,
    required this.offlineEpisode,
    required this.saveFailed,
    required this.retrySave,
    required this.dismissSaveFailed,
    required super.child,
  });

  /// Контент. `null` — снапшот ещё читается: экраны в это время показывают
  /// скелетон, а не пустоту и не спиннер.
  final Snapshot? snapshot;

  /// Находки. Пока снапшот не прочитан — пустые: сверять их не с чем.
  final Finds finds;

  final FindsScenario scenario;
  final ValueChanged<FindsScenario> onScenario;

  /// Отметить городового найденным и снять отметку.
  ///
  /// Меняется **только слой находок**. Снапшот при этом не трогается
  /// вовсе: он перезаписывается целиком при каждой выкатке, и находки
  /// обязаны её пережить (`directive_content_admin.md`).
  final ValueChanged<String> onFound;
  final ValueChanged<String> onUnfound;

  /// Пройден ли онбординг. `null` — хранилище ещё не прочитано.
  final bool? onboarded;
  final VoidCallback onOnboarded;

  /// Включён ли тайный слой: значок на маркере и блок тайного текста
  /// в шторке. Зажигается и гаснет жестом на «О городовых»
  /// (`ds/patterns.md`, раздел «Тайный слой»).
  final bool secretLayer;
  final VoidCallback toggleSecretLayer;

  /// Открывали ли «О Городовых» хоть раз. Пока нет — кнопка на карте
  /// с выглядывающим Городовым: внимание к справке оправдано, пока
  /// человек не знает, что это. После — обычный вопрос (автор,
  /// 01.10.2026). Обратно в `false` ставит только стенд.
  final bool aboutSeen;
  final ValueChanged<bool> setAboutSeen;

  /// Где стоит человек. `null` — телефон не знает: доступа нет, GPS
  /// не поймал или ещё не спрашивали.
  final Here? here;

  /// Попросить доступ к геолокации и начать следить.
  final VoidCallback askLocation;

  /// Проверить доступ заново, без окна системы, — после возврата
  /// из настроек.
  final VoidCallback recheckLocation;

  /// Доступ к геолокации есть, и за человеком следим.
  final bool locationGranted;

  /// Сколько раз отказ надо было объяснить экраном «Не видим, где ты».
  ///
  /// Растёт, когда просьба кончилась отказом, о котором человек только что
  /// думал: окно системы было или он сам нажал «показать меня». Давний
  /// отказ на каждом запуске не напоминаем — это выпрашивание.
  final int locationRefusals;

  /// Стенд: перенести случайного ненайденного городового туда, где ты
  /// стоишь. Возвращает его имя; `null` — телефон не знает, где ты.
  final String? Function() moveToMe;

  /// Стенд: вернуть приложение к первому запуску — пустой альбом,
  /// городовые на своих местах, онбординг. Разрешения система не
  /// отдаёт обратно из приложения: их стирает только `app/tool/reset.sh`.
  final VoidCallback reset;

  /// Свои снимки из камеры, новые первыми.
  final List<MyPhoto> photos;
  final ValueChanged<MyPhoto> onPhoto;

  /// Удалить свой снимок — из приложения вместе с файлом. Копия,
  /// скачанная в галерею телефона, остаётся у человека.
  final ValueChanged<String> onPhotoDeleted;

  /// Спящий городовой, которого показала пустая камера в прошлый раз, —
  /// `null`, если ещё не показывала. И отметить нового.
  ///
  /// Функция, а не значение: `AppData` — снимок на момент последней
  /// перестройки, а показ спящего перестройку не вызывает. Значением
  /// следующее открытие камеры читало бы устаревший номер и могло
  /// повторить прошлого (поймано тестом 11.09.2026).
  final int? Function() lastSleeping;
  final ValueChanged<int> onSleeping;

  /// Есть ли сеть. Пока не узнали обратного — есть: плашка «Нет сети»
  /// на старте без причины хуже, чем та же плашка секундой позже.
  final bool online;

  /// Номер пропажи сети: растёт с каждой. Экран, где плашку «Нет сети»
  /// смахнули, помнит номер, а не просто «смахнута»: пропала снова — это
  /// новая новость, даже если возвращение сети он не застал.
  final int offlineEpisode;

  /// Последняя запись на телефон не прошла: находка или снимок проживут
  /// только до перезапуска. Экран показывает «Не удалось сохранить»
  /// (Figma `Service/Не удалось сохранить`).
  final bool saveFailed;

  /// «Повторить» с плашки: записать всё заново.
  final VoidCallback retrySave;

  /// Плашку смахнули или она ушла по таймеру.
  final VoidCallback dismissSaveFailed;

  static AppData of(BuildContext context) {
    final data = context.dependOnInheritedWidgetOfExactType<AppData>();
    assert(data != null, 'AppData нет в дереве — забыт AppDataHost');
    return data!;
  }

  @override
  bool updateShouldNotify(AppData old) =>
      snapshot != old.snapshot ||
      finds != old.finds ||
      scenario != old.scenario ||
      onboarded != old.onboarded ||
      secretLayer != old.secretLayer ||
      aboutSeen != old.aboutSeen ||
      here != old.here ||
      locationGranted != old.locationGranted ||
      locationRefusals != old.locationRefusals ||
      photos != old.photos ||
      online != old.online ||
      offlineEpisode != old.offlineEpisode ||
      saveFailed != old.saveFailed;
}

/// Читает снапшот и хранилище, держит находки и координаты.
class AppDataHost extends StatefulWidget {
  const AppDataHost({
    super.key,
    required this.child,
    this.bundle,
    this.ready,
    this.scenario = FindsScenario.usual,
    this.debugHere,
    this.debugSaveFailed = false,
  });

  final Widget child;

  /// Откуда читать. Подменяется в тестах; в продукте `rootBundle`.
  final AssetBundle? bundle;

  /// Уже прочитанный снапшот. Тогда чтения не будет вовсе — и хранилища
  /// с геолокацией тоже: это режим тестов.
  ///
  /// `flutter_test` подменяет время: таймеры и фьючерсы двигаются только
  /// пумпом, а чтение файла и плагины живут в настоящем времени и в
  /// поддельное не доезжают. Тест читает снапшот сам и отдаёт готовый.
  ///
  /// **Снапшот при этом настоящий, тот же, что уезжает на телефон.**
  final Snapshot? ready;

  /// С какого набора находок начинать в тестах: пустой альбом и «фильтр
  /// ничего не нашёл» иначе не воспроизвести. В продукте находки берутся
  /// из хранилища, а не из набора.
  final FindsScenario scenario;

  /// Только для тестов вместе с [ready]: где стоит человек. Геолокации
  /// в тесте нет, а шторке в зоне GPS и камере с городовым в кадре
  /// нужно место (прогон вёрстки, `test/layout_matrix_test.dart`).
  final Here? debugHere;

  /// Только для тестов вместе с [ready]: запись на телефон «не удалась» —
  /// чтобы увидеть плашку «Не удалось сохранить».
  final bool debugSaveFailed;

  @override
  State<AppDataHost> createState() => _AppDataHostState();
}

class _AppDataHostState extends State<AppDataHost>
    with WidgetsBindingObserver {
  /// Снапшот как приехал, без стендовых переносов.
  Snapshot? _base;

  /// Снапшот, который видят экраны: с переносами поверх базового.
  Snapshot? _snapshot;

  Finds _finds = const Finds([]);
  late FindsScenario _scenario = widget.scenario;

  Store? _store;
  bool? _onboarded;
  Here? _here;
  StreamSubscription<Here>? _watch;
  Map<String, (double, double)> _moved = const {};
  List<MyPhoto> _photos = const [];
  int? _lastSleeping;

  bool _secretLayer = false;
  bool _aboutSeen = false;
  bool _online = true;
  int _locationRefusals = 0;
  int _offlineEpisode = 0;
  StreamSubscription<bool>? _network;
  Timer? _offlineLater;
  bool _saveFailed = false;

  /// Писать ли находки в хранилище. Выключается, как только на стенде
  /// выбрали набор: иначе искусственный набор затёр бы настоящий альбом.
  bool _persist = true;

  bool get _testing => widget.ready != null;

  /// Фоновое обновление снапшота (`snapshot_update.dart`).
  final _update = SnapshotUpdate();

  /// Когда хостинг спрашивали последний раз. Чаще раза в десять минут
  /// не спрашиваем: возвраты в приложение бывают каждые полминуты.
  DateTime? _checkedAt;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final ready = widget.ready;
    if (ready != null) {
      _base = _snapshot = ready;
      _finds = Finds.forScenario(_scenario, ready);
      _onboarded = true;
      _persist = false;
      _here = widget.debugHere;
      _saveFailed = widget.debugSaveFailed;
    } else {
      _load();
    }
    // В тестах канала нет — слушаем, только если сеть подменили.
    if (!_testing || Network.substituted) {
      _network = Network.changes().listen(_onNetwork, onError: (_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watch?.cancel();
    _network?.cancel();
    _offlineLater?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkUpdate();
  }

  /// Спросить хостинг про новых городовых и, если есть, тихо подменить
  /// снапшот. Экраны перерисуются сами: новый маркер просто появится
  /// на карте. Находки не трогаются — меняется только контент.
  Future<void> _checkUpdate({bool force = false}) async {
    final base = _base;
    if (_testing || _checking || base == null) return;
    final last = _checkedAt;
    final now = DateTime.now();
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _checking = true;
    _checkedAt = now;
    try {
      final fresh = await _update.fetchNewer(base);
      if (fresh == null || !mounted || _base != base) return;
      if (kStand) {
        debugPrint('[обновление] снапшот ${base.version} → ${fresh.version}, '
            'городовых ${fresh.gorodovye.length}');
      }
      final ids = {for (final g in fresh.gorodovye) g.id};
      setState(() {
        _base = fresh;
        _snapshot = _applyMoves(fresh);
        // Находки: те, что в памяти, плюс сохранённые, которых в памяти
        // нет, — их городовые не входили в прошлый снапшот. Вернулся
        // городовой — вернулась и находка. Только из хранилища брать
        // нельзя: несохранившаяся находка (плашка сбоя) пропала бы.
        // На стенде с выбранным набором не трогаем.
        if (_persist) {
          final known = {for (final f in _finds.items) f.gorodovoyId};
          _finds = Finds([
            for (final f in [
              ..._finds.items,
              for (final f in _store?.finds ?? const <Find>[])
                if (!known.contains(f.gorodovoyId)) f,
            ])
              if (ids.contains(f.gorodovoyId)) f,
          ]);
        }
      });
    } finally {
      _checking = false;
    }
  }

  Future<void> _load() async {
    // Скачанный раньше снапшот, если он новее сборки (`snapshot_update.dart`).
    final snapshot = await _update.loadBest(widget.bundle);
    final store = await Store.open();
    if (!mounted) return;
    final ids = {for (final g in snapshot.gorodovye) g.id};
    setState(() {
      _base = snapshot;
      _store = store;
      _moved = kStand ? (store?.moved ?? const {}) : const {};
      _photos = store?.photos ?? const [];
      _lastSleeping = store?.lastSleeping;
      _secretLayer = store?.secretLayer ?? false;
      _aboutSeen = store?.aboutSeen ?? false;
      _snapshot = _applyMoves(snapshot);
      // Находки на городовых, которых больше нет в снапшоте, не
      // показываются, но и не стираются: вернут городового — вернётся
      // и находка.
      _finds = Finds([
        for (final f in store?.finds ?? const <Find>[])
          if (ids.contains(f.gorodovoyId)) f,
      ]);
      // Хранилища нет вовсе — онбординг не показываем: запоминать его
      // прохождение негде, и он вставал бы на каждом запуске.
      _onboarded = store?.onboarded ?? true;
    });
    if (_onboarded == true) _askLocation();
    _checkUpdate(force: true);
  }

  Snapshot _applyMoves(Snapshot snapshot) {
    if (_moved.isEmpty) return snapshot;
    return snapshot.withGorodovye([
      for (final g in snapshot.gorodovye)
        if (_moved[g.id] case (final lat, final lon))
          g.movedTo(lat, lon)
        else
          g,
    ]);
  }

  /// Сеть пропала — плашка не сразу. Переход с Wi-Fi на мобильную сеть
  /// даёт мгновение без сети, и красная плашка на это мгновение — ложная
  /// тревога. Вернулась — сразу.
  void _onNetwork(bool online) {
    _offlineLater?.cancel();
    if (online) {
      if (!_online) {
        setState(() => _online = true);
        // Сеть вернулась — самое время спросить про новых городовых.
        _checkUpdate();
      }
      return;
    }
    _offlineLater = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _online = false;
        _offlineEpisode++;
      });
    });
  }

  void _save() {
    if (_persist) _write();
  }

  /// Записать находки и снимки на телефон. Не вышло — «Не удалось
  /// сохранить» с «Повторить»: иначе находка прожила бы до перезапуска
  /// и пропала молча.
  Future<void> _write() async {
    final store = _store;
    if (store == null) return;
    var ok = false;
    try {
      ok = (!_persist || await store.saveFinds(_finds.items)) &&
          await store.savePhotos(_photos);
    } catch (_) {
      ok = false;
    }
    if (mounted && _saveFailed == ok) setState(() => _saveFailed = !ok);
  }

  void _found(String id) {
    if (_finds.has(id)) return;
    setState(() =>
        _finds = _finds.plus(Find(gorodovoyId: id, foundAt: DateTime.now())));
    _save();
  }

  void _unfound(String id) {
    if (!_finds.has(id)) return;
    setState(() => _finds = _finds.minus(id));
    _save();
  }

  void _pick(FindsScenario scenario) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    setState(() {
      _scenario = scenario;
      _finds = Finds.forScenario(scenario, snapshot);
      _persist = false;
    });
  }

  void _onboardingDone() {
    Analytics.onboardingDone();
    _store?.markOnboarded();
    setState(() => _onboarded = true);
    // Доступ к геолокации спрашиваем **после** онбординга, а не на первом
    // кадре: сначала человек узнаёт, что за приложение, потом ему объясняют,
    // зачем оно хочет знать, где он.
    _askLocation();
  }

  Future<void> _askLocation({bool explicit = false, bool ask = true}) async {
    if (_testing || _watch != null) return;
    final access = await Location.ensure(ask: ask);
    if (!mounted) return;
    if (access != LocationAccess.granted) {
      if (explicit || access == LocationAccess.refusedNow) {
        setState(() => _locationRefusals++);
      }
      return;
    }
    _watch = Location.watch().listen((here) {
      if (mounted) setState(() => _here = here);
      _prefetchAround(here);
    }, onError: (_) {});
    // Доступ появился: экран отказа, если открыт, закроется сам.
    setState(() {});
  }

  /// Где последний раз докачивали тяжёлое. Новый круг — когда отошёл
  /// дальше 500 м: сверять двести городовых на каждом шаге GPS незачем.
  Here? _prefetchedAt;

  /// Докачать тяжёлое всех, кто в двух километрах. Тогда во дворе без
  /// сети клип, фото и фигурка для камеры уже на телефоне
  /// (`directive_content_admin.md`, «Два слоя»).
  void _prefetchAround(Here here) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final last = _prefetchedAt;
    if (last != null &&
        Location.distanceM(last.lat, last.lon, here.lat, here.lon) < 500) {
      return;
    }
    _prefetchedAt = here;
    MediaStore.instance.prefetch([
      for (final g in snapshot.gorodovye)
        if (Location.distanceM(here.lat, here.lon, g.lat, g.lon) <= 2000)
          ...g.heavyFor(snapshot),
    ]);
  }

  String? _moveToMe() {
    final here = _here;
    final base = _base;
    if (here == null || base == null) return null;
    // Не тот, кто уже стоит рядом: повторное нажатие приводит другого.
    final unfound = [
      for (final g in base.gorodovye)
        if (!_finds.has(g.id)) g,
    ];
    final fresh = [
      for (final g in unfound)
        if (!_moved.containsKey(g.id)) g,
    ];
    final candidates = fresh.isEmpty ? unfound : fresh;
    if (candidates.isEmpty) return null;
    final who = candidates[math.Random().nextInt(candidates.length)];
    setState(() {
      // Перенесён всегда один. Предыдущий возвращается на своё место:
      // иначе они копились в одной точке и накрывали друг друга
      // (автор, 11.09.2026).
      _moved = {who.id: (here.lat, here.lon)};
      _snapshot = _applyMoves(base);
    });
    _store?.saveMoved(_moved);
    return who.name;
  }

  void _reset() {
    _store?.clear();
    // Свои снимки — данные приложения, и сброс к первому запуску стирает
    // их вместе с файлами. Копии в галерее телефона остаются.
    for (final p in _photos) {
      try {
        File(p.path).deleteSync();
      } catch (_) {}
    }
    setState(() {
      _finds = const Finds([]);
      _moved = const {};
      _snapshot = _base;
      _scenario = FindsScenario.usual;
      _persist = !_testing;
      _photos = const [];
      _lastSleeping = null;
      _secretLayer = false;
      _aboutSeen = false;
      _onboarded = false;
    });
  }

  /// Жест на «О городовых»: слой зажигается и гаснет одним и тем же
  /// движением. Пишется сразу — игрок делает жест один раз за игру.
  void _toggleSecretLayer() {
    final on = !_secretLayer;
    setState(() => _secretLayer = on);
    _store?.saveSecretLayer(on);
  }

  void _setAboutSeen(bool seen) {
    if (seen == _aboutSeen) return;
    setState(() => _aboutSeen = seen);
    _store?.saveAboutSeen(seen);
  }

  void _addPhoto(MyPhoto photo) {
    setState(() => _photos = [photo, ..._photos]);
    _write();
  }

  void _photoDeleted(String path) {
    if (!_photos.any((p) => p.path == path)) return;
    try {
      File(path).deleteSync();
    } catch (_) {}
    setState(() => _photos = [for (final p in _photos) if (p.path != path) p]);
    _write();
  }

  @override
  Widget build(BuildContext context) => AppData(
        snapshot: _snapshot,
        finds: _finds,
        scenario: _scenario,
        onScenario: _pick,
        onFound: _found,
        onUnfound: _unfound,
        onboarded: _onboarded,
        onOnboarded: _onboardingDone,
        secretLayer: _secretLayer,
        toggleSecretLayer: _toggleSecretLayer,
        aboutSeen: _aboutSeen,
        setAboutSeen: _setAboutSeen,
        here: _here,
        askLocation: () => _askLocation(explicit: true),
        recheckLocation: () => _askLocation(ask: false),
        locationGranted: _watch != null,
        locationRefusals: _locationRefusals,
        moveToMe: _moveToMe,
        reset: _reset,
        photos: _photos,
        onPhoto: _addPhoto,
        onPhotoDeleted: _photoDeleted,
        lastSleeping: () => _lastSleeping,
        // Без перестройки дерева: показ спящего — не событие для экранов,
        // значение нужно только следующему открытию камеры.
        onSleeping: (variant) {
          _lastSleeping = variant;
          _store?.saveLastSleeping(variant);
        },
        online: _online,
        offlineEpisode: _offlineEpisode,
        saveFailed: _saveFailed,
        retrySave: _write,
        dismissSaveFailed: () => setState(() => _saveFailed = false),
        child: widget.child,
      );
}
