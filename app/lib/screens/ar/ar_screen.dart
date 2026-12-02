// Камера: городовые поверх живого города.
//
// **Макет:** `Screen/ARView` (`318:2053`), состояния `State=collect`
// (`318:2051`) и `State=empty` (`318:2052`). Решения — `ds/screens/ar.md`.
// Тексты на плашках авторские и выписаны из макета дословно.
//
// Это слой оболочки, как «О Городовых»: открывается с карты по кнопке
// камеры, закрывается крестиком и системной «назад».
//
// **Первая сборка, не весь флоу.** Здесь: живая камера, движущиеся
// фигурки тех, кто рядом, тап по фигурке собирает её и открывает шторку
// находки, пустое состояние со спящим. Затвор снимает кадр вместе
// с фигурками в «Мои фото» того, кто в кадре; картинка открывает свои
// снимки; «поделиться» отправляет такой же кадр.
//
// **Фигурка не привязана к месту в пространстве.** Отслеживания плоскостей
// (ARCore) нет: фигурка стоит поверх кадра, пока человек в радиусе.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/app_data.dart';
import '../../data/content.dart';
import '../../data/finds.dart';
import '../../data/gallery.dart';
import '../../data/location.dart';
import '../../ds/ds.dart';
import '../media_image.dart';
import '../shell.dart';
import '../my_photo_actions.dart';
import '../photo_viewer.dart';
import '../my_gallery.dart';
import '../../data/snapshot_image.dart';
import '../../data/app_dirs.dart';
import '../../data/analytics.dart';

class ArScreen extends StatefulWidget {
  const ArScreen({
    super.key,
    required this.onClose,
    this.debugFeed,
    this.debugAiming = false,
  });

  final VoidCallback onClose;

  /// Только для тестов: подложка вместо превью камеры. Камера тогда
  /// не открывается, экран считает её поднятой — так в прогоне вёрстки
  /// видны подсказки, фигурки и уведомления поверх кадра.
  final Widget? debugFeed;

  /// Только для тестов: камера «поднимается» и не поднимется —
  /// чтобы застать «Наводим камеру…».
  final bool debugAiming;

  @override
  State<ArScreen> createState() => ArScreenState();
}

class ArScreenState extends State<ArScreen> with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void>? _cameraRelease;
  StreamSubscription<int>? _androidOrientation;
  bool _cameraVisible = true;
  bool _openingCamera = false;
  int _cameraTurns = 0;

  /// Камеру открыть не вышло: её нет, занята или плагин упал. Экран
  /// остаётся — на тёмном, как фон кадра в макете, — чтобы из него
  /// можно было выйти, а не упереться в пустоту.
  bool _failed = false;

  /// Какой спящий в пустом состоянии. Один из трёх случайно — правило AR
  /// (`ds/screens/ar.md`): экран «здесь никого» не повторяется дословно.
  /// Выбирается раз на открытие, а не на каждой перерисовке.
  late final int _sleeping = _pickSleeping();

  /// Какой спящий выпал этому открытию камеры. Для проверки.
  @visibleForTesting
  int get sleepingVariant => _sleeping;

  /// Спящий — случайный, но **не тот, что в прошлый раз** (автор,
  /// 11.09.2026: «при каждом новом запуске должен вставать один из трёх
  /// случайных — это мини-награда за интерес»). Чистая случайность из трёх
  /// повторяет прошлого каждый третий раз, и на глаз это «всё время
  /// одинаковый». Прошлый помнится и между запусками приложения.
  int _pickSleeping() {
    final data = AppData.of(context);
    final last = data.lastSleeping();
    final choices = [
      for (var v = 1; v <= 3; v++)
        if (v != last) v
    ];
    final variant = choices[math.Random().nextInt(choices.length)];
    data.onSleeping(variant);
    return variant;
  }

  // Все три спящих движутся (клипы автора 10–11.09.2026), вырезаны для
  // камеры тем же проходом, что фигурки (`execution/ar_cutout.py`).

  /// Слой с фигурками — отдельно от камеры, чтобы снять его картинкой для
  /// снимка. Превью так не снимается: это платформенная текстура, и на её
  /// месте в картинке пусто.
  final _figuresKey = GlobalKey();

  /// Сколько раз нажали затвор. Ключ вспышки: каждый снимок — новая.
  int _shots = 0;

  /// Какой из своих снимков открыт во весь экран. `null` — не открыт.
  int? _viewing;

  // ── тексты из макета, дословно ────────────────────────────────────────

  // Подсказки над кнопками (черновики автора 11.09.2026): `792:7475` —
  // не собран, `792:7485` — собран, `792:7470` — никого.
  static const _hintCollect = 'Тапни дважды,  чтобы собрать в находки.\n'
      'Зажми и тащи, чтобы двигать по кадру';
  static const _hintCollected = 'Городовой уже в твоих находках.\n'
      'Зажми и тащи, чтобы двигать его по кадру';
  static const _hintAsleep = 'Поблизости нет городовых.\n'
      'Зажми и тащи, чтобы двигать спящего по кадру';

  static const _hintReserve = 52.0;
  static const _emptyHintPadding = Space.s24;
  static const _nearHintPadding = Space.s16;
  static const _captureWidth = 1080;
  static const _captureHeight = 1440;
  static const _photoAspectRatio = _captureWidth / _captureHeight;
  static const _orientationChannel =
      EventChannel('ru.gorodovye.app/camera_orientation');
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.debugFeed == null && !widget.debugAiming) _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_camera case final camera?) _disposeCamera(camera);
    _undoTimer?.cancel();
    super.dispose();
  }

  /// На Android окно может потерять фокус, оставаясь видимым.
  /// Камеру отдаём, когда приложение действительно уходит с экрана.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.debugFeed != null || widget.debugAiming) return;
    if (state == AppLifecycleState.resumed) {
      _cameraVisible = true;
      _start();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive &&
            defaultTargetPlatform != TargetPlatform.android)) {
      _cameraVisible = false;
      _releaseCamera();
    }
  }

  void _releaseCamera() {
    final camera = _camera;
    if (camera == null) return;
    setState(() => _camera = null);
    _cameraRelease = _disposeCamera(camera);
  }

  Future<void> _disposeCamera(CameraController camera) {
    camera.removeListener(_orientCamera);
    final orientationRelease = _androidOrientation?.cancel();
    _androidOrientation = null;
    final cameraRelease = camera.dispose().catchError((Object error) {
      _log('не удалось освободить камеру: $error');
    });
    return orientationRelease == null
        ? cameraRelease
        : orientationRelease.then((_) => cameraRelease);
  }

  Future<void> _start() async {
    if (!_cameraVisible || _camera != null || _openingCamera) return;
    _openingCamera = true;
    CameraController? opening;
    try {
      await _cameraRelease;
      if (!mounted || !_cameraVisible) return;
      final cameras = await availableCameras();
      if (!mounted || !_cameraVisible) return;
      if (cameras.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      // Задняя — снимать город; фронтальная — селфи с городовым.
      final want =
          _front ? CameraLensDirection.front : CameraLensDirection.back;
      final back = cameras.firstWhere(
        (c) => c.lensDirection == want,
        orElse: () => cameras.first,
      );
      // Без звука: снимаем картинку, микрофон не нужен, и лишнего
      // разрешения спрашивать не за что.
      final camera = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        fps: _ios ? 24 : null,
      );
      opening = camera;
      await camera.initialize();
      if (!mounted || !_cameraVisible) return;
      if (_ios) {
        // Стабильная геометрия текстуры убирает перетяжку и вспышку
        // между событием ориентации и первым кадром AVFoundation.
        await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
        if (!mounted || !_cameraVisible) return;
      }
      setState(() {
        _camera = camera;
        if (_ios) {
          _cameraTurns =
              _nearestTurns(_turnsFor(camera.value.deviceOrientation));
        }
        _failed = false;
      });
      if (_ios) camera.addListener(_orientCamera);
      if (_android) {
        _androidOrientation = _orientationChannel
            .receiveBroadcastStream()
            .cast<int>()
            .listen(_orientFigure, onError: (Object error) {
          _log('не удалось получить поворот телефона: $error');
        });
      }
      opening = null;
    } catch (_) {
      if (mounted && _cameraVisible) setState(() => _failed = true);
    } finally {
      if (opening != null) _cameraRelease = _disposeCamera(opening);
      _openingCamera = false;
    }
  }

  static int _turnsFor(DeviceOrientation orientation) => switch (orientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 1,
        DeviceOrientation.portraitDown => 2,
        DeviceOrientation.landscapeRight => 3,
      };

  void _orientCamera() {
    final camera = _camera;
    if (camera == null) return;
    _orientFigure(_turnsFor(camera.value.deviceOrientation));
  }

  void _orientFigure(int quarterTurns) {
    final turns = _nearestTurns(quarterTurns);
    if (turns != _cameraTurns) setState(() => _cameraTurns = turns);
  }

  int _nearestTurns(int quarterTurns) {
    // Угол может пройти через ноль. Анимируем ближайший поворот,
    // чтобы переход между портретом и правым боком не дал лишний оборот.
    final delta = (quarterTurns - _cameraTurns + 2) % 4 - 2;
    return _cameraTurns + delta;
  }

  /// Развернуть камеру. Пока новая поднимается, на экране «Наводим
  /// камеру…» — переключение проходит затуханием, а не чёрной вспышкой.
  Future<void> _flip() async {
    if (_flipping || _openingCamera || _inflight != null) return;
    _flipping = true;
    Analytics.flip(!_front);
    setState(() {
      _front = !_front;
    });
    _releaseCamera();
    try {
      await _start();
    } finally {
      _flipping = false;
    }
  }

  /// Кто стоит рядом и ещё не собран. Радиус тот же, что у «Нашёл!»
  /// в шторке: радиус городового плюс погрешность GPS, но не больше 30 м.
  ///
  /// Собранные тоже здесь: городовой остаётся в кадре, с ним
  /// фотографируются (автор, 11.09.2026). Ближние первыми — к ближнему
  /// привязывается снимок, и он стоит крупнее.
  List<Gorodovoy> _near(AppData data) {
    final here = data.here;
    final snapshot = data.snapshot;
    if (here == null || snapshot == null) return const [];
    final slack = here.accuracyM.clamp(0.0, 30.0);
    double away(Gorodovoy g) =>
        Location.distanceM(here.lat, here.lon, g.lat, g.lon);
    return [
      for (final g in snapshot.gorodovye)
        if (g.status != 'archived' && away(g) <= g.findRadiusM + slack) g,
    ]..sort((a, b) => away(a).compareTo(away(b)));
  }

  /// Открыть свои снимки во весь экран. Если закрывать было что —
  /// `true`: по этому оболочка решает, куда уходит системная «назад».
  ///
  /// Закрывается по слоям: сначала снимок во весь экран — назад в сетку,
  /// потом сама сетка — назад в камеру.
  bool closeViewer() {
    if (_viewing != null) {
      setState(() => _viewing = null);
      return true;
    }
    // В сетке идёт выбор — «назад» снимает выбор, сетка остаётся.
    if (_galleryKey.currentState?.clearSelection() ?? false) return true;
    if (_gallery) {
      setState(() => _gallery = false);
      return true;
    }
    return false;
  }

  /// Открыта ли сетка своих снимков.
  bool _gallery = false;
  final _galleryKey = GlobalKey<MyGalleryState>();

  void _openGallery() {
    // Свои снимки, а не галерея телефона: снимки живут в приложении
    // (автор, 11.09.2026). Снимков нет — открывать нечего.
    // Открывается сетка превью, а не сразу первый снимок (автор,
    // 11.09.2026: «стандартную галерею с превью»).
    // Открывается всегда, и без снимков тоже: там сказано, что они здесь
    // появятся. Кнопок, которые ничего не делают, быть не должно (автор,
    // 11.09.2026 — с пустой камерой «Галерея» молчала).
    Analytics.myPhotos();
    setState(() => _gallery = true);
  }

  /// Стенд: замер шагов снимка в лог. В продуктовой сборке молчит.
  static void _log(String line) {
    if (kStand) debugPrint('[снимок] $line');
  }

  /// Идущая съёмка. Второе нажатие, пока она идёт, не пропадает, а ждёт
  /// её кадр: раньше оно молча терялось, и «затвор, сразу поделиться»
  /// не открывало меню вовсе (прогон на телефоне 11.09.2026).
  Future<Uint8List?>? _inflight;

  /// «Поделиться» уже открывает меню — повторное нажатие его не дублирует.
  bool _sharing = false;

  /// Повтор снимка, который не сохранился, — с плашки «Не удалось
  /// сохранить». `null` — всё сохранилось.
  Future<void> Function()? _retryKeep;

  /// Сдвиг фигурок пальцем, по id; спящий — `sleeping`. Живёт, пока открыта
  /// камера: скомпоновать городового в кадре — игра на снимок, а не
  /// настройка, которую стоит помнить.
  final Map<String, Offset> _shift = {};

  /// Что сейчас в руке, и откуда его взяли.
  String? _lifted;
  ({String id, Offset home, Size frame})? _pointerTarget;
  ({String id, Offset home, Size frame})? _dragTarget;
  final _gesturePointers = <int>{};
  bool _pinching = false;
  String? _scaleTarget;
  Offset? _dragFocal;

  /// Размер фигурок щипком, по id: 1 — как стоит (автор, 11.09.2026:
  /// «делать больше и меньше растяжением и сжатием»).
  final Map<String, double> _scale = {};
  double _scaleFrom = 1;
  static const _minScale = 0.4;
  static const _maxScale = 2.5;

  /// Поворот фигурок тем же щипком, по id, в радианах; 0 — как стоит
  /// (автор, 28.09.2026: «давай разрешим ещё и поворачивать фигурки»).
  ///
  /// Ограничения нет: городового кладут набок и ставят вверх ногами —
  /// это игра на снимок, а не настройка.
  final Map<String, double> _turn = {};
  double _turnFrom = 0;

  /// Мёртвая зона у нуля: около трёх градусов. Пальцы при щипке всегда
  /// чуть проворачиваются, и без неё фигурка съезжала бы с вертикали
  /// от любого изменения размера. Заодно даёт вернуть её ровно.
  static const _turnSnap = 0.05;

  /// Кого трогали последним — его размер меняет щипок по пустому месту
  /// кадра: уменьшенную фигурку двумя пальцами уже не поймать.
  String? _active;

  /// Фронтальная камера — селфи с городовым.
  bool _front = false;
  bool _flipping = false;

  /// Где случился второй тап двойного — оттуда летит конфетти.
  Offset? _doubleAt;

  /// Какая фигурка сейчас под пальцем — она чуть проседает.
  String? _pressed;

  /// Кольца на месте касаний. Каждое гаснет и убирает себя само.
  final List<(int, Offset, bool)> _ripples = [];
  int _rippleSeq = 0;

  /// Номер толчка подсказки: одиночный тап качает её — «нужно дважды».
  int _hintNudge = 0;

  void _ripple(Offset at, {bool echo = false}) =>
      setState(() => _ripples.add((_rippleSeq++, at, echo)));

  /// Окно «Убрать (N)» после сбора в камере (`792:7480`).
  static const _undoSeconds = 10;
  Timer? _undoTimer;
  Gorodovoy? _undoWho;
  int _undoLeft = 0;
  bool get _undoOpen => _undoWho != null && _undoLeft > 0;

  /// Кадр камеры и фигурки поверх — так, как было на экране. JPEG,
  /// а если канал к Android недоступен — PNG.
  Future<Uint8List?> _capture() {
    final running = _inflight;
    if (running != null) {
      _log('съёмка уже идёт — жду её кадр');
      return running;
    }
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      _log('пропущено: камера не готова');
      return Future.value(null);
    }
    final future = _captureOnce(camera).whenComplete(() {
      _inflight = null;
    });
    _inflight = future;
    return future;
  }

  Future<Uint8List?> _captureOnce(CameraController camera) async {
    final boundary = _figuresKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize || boundary.size.isEmpty) {
      return null;
    }
    final pixelRatio = _captureWidth / boundary.size.width;
    final outputTurns = _ios ? -_cameraTurns % 4 : 0;
    final sensor = camera.description.sensorOrientation;
    final iosSelfie =
        _ios && camera.description.lensDirection == CameraLensDirection.front;
    if (!_ios) {
      setState(() => _shots++);
    }
    final watch = Stopwatch()..start();
    int lap() {
      final t = watch.elapsedMilliseconds;
      watch.reset();
      return t;
    }

    File? rawFile;
    ui.Image? overlay;
    ui.Codec? codec;
    ui.Image? photo;
    ui.Image? image;
    try {
      overlay = await boundary.toImage(pixelRatio: pixelRatio);
      _log('слой фигурок ${lap()} мс');
      if (!mounted || !boundary.attached || _camera != camera) return null;
      if (iosSelfie) await _prepareSelfieFlash(camera);
      if (!mounted || _camera != camera) return null;
      final shot = await camera.takePicture();
      rawFile = File(shot.path);
      _log('снимок камеры ${lap()} мс');
      if (!mounted) return null;
      codec = await ui.instantiateImageCodec(await rawFile.readAsBytes());
      photo = (await codec.getNextFrame()).image;
      _log('разбор кадра ${photo.width}×${photo.height} ${lap()} мс');
      image = await _compose(
        photo,
        overlay,
        photoRotation: !_ios && photo.width > photo.height ? sensor : 0,
        outputTurns: outputTurns,
        mirror: camera.description.lensDirection == CameraLensDirection.front,
      );
      _log('отрисовка ${lap()} мс');
      // Сырые пиксели и JPEG на стороне Android, а не PNG во Flutter:
      // PNG кодировался 600–840 мс из секунды до меню.
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      _log('пиксели ${lap()} мс');
      final jpeg = rgba == null
          ? null
          : await PhoneGallery.jpegFromRgba(
              rgba.buffer.asUint8List(), image.width, image.height);
      if (jpeg != null) {
        _log('JPEG ${jpeg.lengthInBytes ~/ 1024} КБ ${lap()} мс');
        return jpeg;
      }
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      _log('PNG, JPEG не вышел: ${png.lengthInBytes ~/ 1024} КБ ${lap()} мс');
      return png.buffer.asUint8List();
    } catch (e) {
      _log('сбой: $e');
      return null;
    } finally {
      image?.dispose();
      photo?.dispose();
      codec?.dispose();
      overlay?.dispose();
      try {
        await rawFile?.delete();
      } on FileSystemException catch (e) {
        _log('временный снимок не удалён: $e');
      }
    }
  }

  Future<void> _prepareSelfieFlash(CameraController camera) async {
    final lowLight = Completer<bool>();
    var started = false;
    var useAuto = false;
    try {
      if (camera.supportsImageStreaming()) {
        await camera.startImageStream((image) {
          if (!lowLight.isCompleted) lowLight.complete(selfieIsDark(image));
        });
        started = true;
        useAuto = await lowLight.future.timeout(
          const Duration(milliseconds: 300),
          onTimeout: () => false,
        );
      }
    } on CameraException catch (error) {
      _log('не удалось оценить свет для селфи: $error');
    } finally {
      if (started && _camera == camera && camera.value.isStreamingImages) {
        await camera.stopImageStream();
      }
    }
    if (_camera != camera) return;
    try {
      await camera.setFlashMode(useAuto ? FlashMode.auto : FlashMode.off);
    } on CameraException catch (error) {
      _log('не удалось настроить подсветку селфи: $error');
    }
  }

  @visibleForTesting
  static bool selfieIsDark(CameraImage image) {
    // У iOS превью в BGRA. Берём сетку из центральной части кадра,
    // где обычно находится лицо. Тёмный фон меньше влияет на решение.
    if (image.format.group != ImageFormatGroup.bgra8888 ||
        image.planes.isEmpty ||
        image.width < 2 ||
        image.height < 2) {
      return false;
    }
    final plane = image.planes.first;
    var total = 0;
    const grid = 16;
    for (var y = 0; y < grid; y++) {
      final row = (image.height * (grid + 2 * y + 1) ~/ (4 * grid)) *
          plane.bytesPerRow;
      for (var x = 0; x < grid; x++) {
        final index = row + (image.width * (grid + 2 * x + 1) ~/ (4 * grid)) * 4;
        if (index + 2 >= plane.bytes.length) return false;
        total += (29 * plane.bytes[index] +
                150 * plane.bytes[index + 1] +
                77 * plane.bytes[index + 2]) >>
            8;
      }
    }
    return total < 64 * grid * grid;
  }

  /// Переход слоя галереи: затухание и лёгкий масштаб от 0.97. При
  /// «уменьшить движение» — только затухание.
  Widget _softly(Widget child, Animation<double> t) => FadeTransition(
        opacity: t,
        child: Motion.stilled(context)
            ? child
            : ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1).animate(t),
                child: child,
              ),
      );

  /// Скачать выбранные — копиями в галерею телефона, «Картинки/Городовые».
  Future<void> _downloadMany(List<String> paths) async {
    Analytics.download('мои фото', paths.length);
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final name = 'gorodovye_${DateTime.now().microsecondsSinceEpoch}';
      if (await PhoneGallery.save(await file.readAsBytes(), name) == null) {
        _log('скачать: $path не сохранился');
      }
    }
  }

  static bool _isJpeg(Uint8List bytes) =>
      bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  /// Затвор: снимок живёт в приложении, в «Моих фото», и копией уходит
  /// в галерею телефона. Рядом городовой — снимок привязан к нему; нет —
  /// в кадре спящий городовой-заглушка, и снимок без привязки.
  Future<void> _shoot() async {
    final data = AppData.of(context);
    final who = _near(data).firstOrNull;
    final bytes = await _capture();
    if (bytes == null) return;
    Analytics.photo(who?.id);
    final now = DateTime.now();
    final name = 'gorodovye_${who?.id ?? 'city'}_${now.millisecondsSinceEpoch}';
    await _keep(data, bytes, who, now, name);
  }

  /// Сохранить снимок в «Мои фото» и копией в галерею. Со спящим
  /// городовым — так же, как с настоящим: фигурка в кадре есть, и камера
  /// работает одинаково (автор, 05.10.2026; раньше такой снимок уходил
  /// только в галерею и в «Мои фото» не попадал). Привязка к городовому —
  /// только когда он рядом (`gorodovoyId`), иначе `null`: в карточку
  /// городового снимок не попадёт, в «Мои фото» — попадёт.
  /// Не вышло — «Не удалось сохранить» с «Повторить»
  /// (Figma `Service/Не удалось сохранить`): кадр держится в памяти, пока
  /// не сохранится или пока плашку не смахнут. Раньше он пропадал молча.
  Future<void> _keep(AppData data, Uint8List bytes, Gorodovoy? who,
      DateTime now, String name) async {
    var ok = false;
    try {
      final dir = appDir('photos');
      await dir.create(recursive: true);
      final file = File('${dir.path}/$name.${_isJpeg(bytes) ? 'jpg' : 'png'}');
      await file.writeAsBytes(bytes);
      data.onPhoto(
          MyPhoto(path: file.path, takenAt: now, gorodovoyId: who?.id));
      ok = true;
      // И копией в галерею телефона, «Картинки/Городовые» (автор,
      // 11.09.2026: «на телефон тоже надо»). Удаление в приложении копию
      // не трогает. Копия не вышла — снимок в «Мои фото» всё равно есть,
      // поэтому без плашки сбоя: повтор записал бы его туда второй раз.
      if (await PhoneGallery.save(bytes, name) == null) {
        _log('снимок: копия в галерею не сохранилась');
      }
    } catch (e) {
      _log('снимок не сохранился: $e');
    }
    if (!mounted) return;
    setState(() =>
        _retryKeep = ok ? null : () => _keep(data, bytes, who, now, name));
  }

  /// «Поделиться»: тот же кадр с городовым — в системное меню отправки,
  /// и он же сохраняется так же, как затвором: в «Мои фото» и копией
  /// в галерею телефона — и с настоящим городовым, и со спящим (автор,
  /// 11.09.2026: отправленное тоже хочется оставить себе).
  Future<void> _share() async {
    if (_sharing) {
      _log('поделиться: меню уже открывается');
      return;
    }
    _sharing = true;
    final total = Stopwatch()..start();
    _log('поделиться: нажато');
    try {
      final data = AppData.of(context);
      final who = _near(data).firstOrNull;
      final bytes = await _capture();
      if (bytes == null) return;
      // Сохранение идёт рядом с отправкой, а не перед ней: меню не ждёт
      // записи файлов.
      final now = DateTime.now();
      final name =
          'gorodovye_${who?.id ?? 'city'}_${now.millisecondsSinceEpoch}';
      // Сохраняет так же, как затвор: «Мои фото» и копия в галерею.
      final keeping = _keep(data, bytes, who, now, name);
      final jpeg = _isJpeg(bytes);
      final file = File(
          '${Directory.systemTemp.path}/gorodovye_share.${jpeg ? 'jpg' : 'png'}');
      await file.writeAsBytes(bytes);
      _log('файл записан, от нажатия ${total.elapsedMilliseconds} мс');
      // Меню отправки — своим вызовом: мессенджер открывается отдельной
      // задачей, а не внутри «Городовых» (`PhoneGallery.share`).
      Analytics.share('камера', 1);
      await PhoneGallery.share([file.path]);
      _log('меню отправки открыто, от нажатия ${total.elapsedMilliseconds} мс');
      await keeping;
    } finally {
      _sharing = false;
    }
  }

  /// Сложить кадр камеры и слой фигурок в пропорциях видоискателя.
  ///
  /// Кадр обрезается так же, как превью на экране (`cover`), — иначе
  /// фигурка на снимке съехала бы относительно города. На Android
  /// поворачиваем лежачий кадр на угол сенсора.
  ///
  static Future<ui.Image> _compose(ui.Image photo, ui.Image overlay,
      {required int photoRotation,
      required int outputTurns,
      required bool mirror}) async {
    const width = _captureWidth;
    const height = _captureHeight;
    final outputWidth = outputTurns.isOdd ? height : width;
    final outputHeight = outputTurns.isOdd ? width : height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..translate(outputWidth / 2, outputHeight / 2)
      ..rotate(outputTurns * math.pi / 2)
      ..translate(-width / 2, -height / 2);
    final quarterTurn = photoRotation % 180 != 0;
    final w = quarterTurn ? photo.height : photo.width;
    final h = quarterTurn ? photo.width : photo.height;
    final scale = math.max(width / w, height / h);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas
      ..save()
      ..translate(width / 2, height / 2)
      ..scale(scale);
    // Селфи: превью фронтальной камеры зеркальное, а кадр — нет. Кадр
    // отражается, иначе городовой на снимке стоял бы не там, где на экране.
    if (mirror) canvas.scale(-1, 1);
    if (photoRotation != 0) canvas.rotate(photoRotation * math.pi / 180);
    canvas
      ..drawImage(photo, Offset(-photo.width / 2, -photo.height / 2), paint)
      ..restore();
    canvas.drawImageRect(
      overlay,
      Rect.fromLTWH(0, 0, overlay.width.toDouble(), overlay.height.toDouble()),
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      paint,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(outputWidth, outputHeight);
    } finally {
      picture.dispose();
    }
  }

  void _collectFind(Gorodovoy who, Offset at) {
    // Собрать в камере — двойным тапом: конфетти из точки тапа, и на месте
    // подсказки — «Ура, находка в альбоме!» с «Убрать (N)» (`792:7480`).
    // Шторка не открывается (автор, 11.09.2026, тестовый сценарий):
    // городовой остаётся в кадре, с ним фотографируются.
    final data = AppData.of(context);
    if (data.finds.has(who.id)) return;
    Analytics.found(who.id, 'камера');
    data.onFound(who.id);
    Shell.maybeOf(context)?.celebrate(at);
    _undoTimer?.cancel();
    setState(() {
      _undoWho = who;
      _undoLeft = _undoSeconds;
    });
    _undoTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _undoLeft--;
        if (_undoLeft <= 0) timer.cancel();
      });
    });
  }

  /// «Убрать» — собрали случайно.
  void _uncollect() {
    final who = _undoWho;
    if (who == null) return;
    _undoTimer?.cancel();
    Analytics.unfound(who.id);
    AppData.of(context).onUnfound(who.id);
    setState(() => _undoLeft = 0);
  }

  /// Подсказка над кнопками: текст и заливка. `null` — не нужна: камера
  /// ещё не поднялась, открыто «Убрать» или плашка сбоя.
  (String, Color, double)? _hint(
      AppData data, List<Gorodovoy> near, bool ready) {
    if (!ready || _failed || _undoOpen || _retryKeep != null) return null;
    if (near.isEmpty) return (_hintAsleep, P.inkA30, _emptyHintPadding);
    if (near.every((g) => data.finds.has(g.id))) {
      return (
        _hintCollected,
        S.bgSuccess.withValues(alpha: 0.5),
        _emptyHintPadding,
      );
    }
    return (_hintCollect, P.inkA30, _nearHintPadding);
  }

  /// Фигурку двигают по кадру: зажать и тащить (автор, 11.09.2026: «доп
  /// фан — городового можно скомпоновать в кадре с чем-то»).
  ///
  /// **Страховка от случайности.** Одиночный тап ничего не делает, собирает
  /// двойной, двигает долгое нажатие. Случайно задетая фигурка не
  /// соберётся и не уедет. Центр фигурки не уходит за край кадра — иначе
  /// её было бы не вернуть.
  Widget _drag(String id, Offset home, Size frameSize,
      {ValueChanged<Offset>? onDoubleTap, required Widget child}) {
    return TweenAnimationBuilder<Offset>(
      key: ValueKey(id),
      tween: Tween(end: _shift[id] ?? Offset.zero),
      duration: Motion.stilled(context)
          ? Duration.zero
          : const Duration(milliseconds: 65),
      builder: (context, offset, figure) =>
          Transform.translate(offset: offset, child: figure),
      child: Transform.scale(
        scale: _scale[id] ?? 1,
        child: Transform.rotate(
          angle: _turn[id] ?? 0,
          child: Listener(
            onPointerDown: (e) {
              _pointerTarget = (id: id, home: home, frame: frameSize);
              setState(() {
                _pressed = id;
                _active = id;
              });
              _ripple(e.position);
            },
            onPointerUp: (_) => setState(() => _pressed = null),
            onPointerCancel: (_) => setState(() => _pressed = null),
            child: GestureDetector(
              // Одиночный тап даёт подсказку. Двойной собирает фигурку.
              onTapUp: onDoubleTap == null
                  ? null
                  : (d) {
                      _ripple(d.globalPosition, echo: true);
                      setState(() => _hintNudge++);
                    },
              onDoubleTapDown: onDoubleTap == null
                  ? null
                  : (d) => _doubleAt = d.globalPosition,
              onDoubleTap: onDoubleTap == null
                  ? null
                  : () => onDoubleTap(_doubleAt ?? home),
              child: AnimatedScale(
                // В руке — чуть приподнята, под пальцем — чуть просела.
                scale: _lifted == id ? 1.06 : (_pressed == id ? 0.96 : 1),
                duration: _lifted == id || _pressed == id
                    ? Motion.pressIn
                    : Motion.pressOut,
                curve: Motion.easeOut,
                child: _ios || _android
                    ? AnimatedRotation(
                        turns: _cameraTurns / 4,
                        duration: Motion.stilled(context)
                            ? Duration.zero
                            : Motion.reveal,
                        curve: Motion.easeReveal,
                        child: child,
                      )
                    : child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Угол с притяжением к вертикали: всё, что ближе `_turnSnap`, — ноль.
  /// Отдельной функцией, чтобы правило проверялось тестом, а не пальцем.
  @visibleForTesting
  static double turnSnapped(double angle) =>
      angle.abs() < _turnSnap ? 0.0 : angle;

  /// Повернуть фигурку, притягивая к вертикали у самого нуля.
  ///
  /// Щелчок — только в момент, когда она встала ровно: подтверждение
  /// того, что отпускать можно, а не отклик на каждый градус.
  void _turnTo(String id, double angle) {
    final snapped = turnSnapped(angle);
    if (snapped == 0 && (_turn[id] ?? 0) != 0) {
      HapticFeedback.selectionClick();
    }
    _turn[id] = snapped;
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.of(context);
    final insets = MediaQuery.paddingOf(context);
    final near = _near(data);
    final camera = _camera;
    final ready = widget.debugFeed != null ||
        (camera != null && camera.value.isInitialized);

    return LayoutBuilder(
      builder: (context, box) {
        final photoHeight = box.maxWidth / _photoAspectRatio;
        final freeHeight = box.maxHeight - photoHeight;
        final footerRoom =
            freeHeight - insets.bottom - Sizes.controlMd - _hintReserve;
        // На коротком экране сначала ужимаются отступы нижней панели.
        final footerSpacing =
            (footerRoom / (Space.s32 + Space.s24)).clamp(0.0, 1.0);
        final controlsBottom = insets.bottom + Space.s32 * footerSpacing;
        final infoBottom =
            controlsBottom + Sizes.controlMd + Space.s24 * footerSpacing;

        final closeBottom = insets.top + Space.s12 + Sizes.touchMin;
        final spaceAboveShutter = freeHeight - controlsBottom - Sizes.controlMd;
        final clearTop = closeBottom + Space.s8;
        // Подсказка уступает часть отступов, если это позволяет сохранить
        // верхнюю панель. На самых коротких экранах кнопки целиком на фото.
        final maxTop = spaceAboveShutter - _hintReserve - Space.s16;
        final photoTop = maxTop >= clearTop
            ? math.min(closeBottom + Space.s12, maxTop)
            : 0.0;
        final photoToHint =
            (spaceAboveShutter - photoTop - _hintReserve - Space.s8)
                .clamp(0.0, Space.s12);
        return _cameraScreen(
          insets,
          near,
          camera,
          data,
          ready,
          photo: Rect.fromLTWH(0, photoTop, box.maxWidth, photoHeight),
          hintTop: photoTop + photoHeight + photoToHint,
          controlsBottom: controlsBottom,
          infoBottom: infoBottom,
        );
      },
    );
  }

  Widget _cameraScreen(
    EdgeInsets insets,
    List<Gorodovoy> near,
    CameraController? camera,
    AppData data,
    bool ready, {
    required Rect photo,
    required double hintTop,
    required double controlsBottom,
    required double infoBottom,
  }) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Color(0x00000000),
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0x00000000),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: ColoredBox(
        // Фон кадра в макете: пока камера поднимается, экран тёмный,
        // а не белый — белая вспышка перед превью режет глаз.
        color: S.surfaceOverlay,
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: photo,
              child: _cameraFrame(near, camera),
            ),
            // Кольца касаний — над фигурками, пальцы не ловят.
            for (final (id, at, echo) in _ripples)
              Positioned.fill(
                key: ValueKey('ripple-$id'),
                child: IgnorePointer(
                  child: _Ripple(
                    at: at,
                    echo: echo,
                    onDone: () =>
                        setState(() => _ripples.removeWhere((r) => r.$1 == id)),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: controlsBottom,
              child: _controls(data.photos.firstOrNull),
            ),
            // «Не удалось сохранить» — над затвором и не вплотную к нему:
            // зазор space-16, иначе палец, который тянется смахнуть
            // сообщение, жмёт затвор (`ds/components.md`).
            if (_retryKeep case final retry?)
              Positioned(
                left: insets.left + Space.s16,
                right: insets.right + Space.s16,
                bottom: infoBottom,
                child: DsToastError(
                  message: M.saveFailed,
                  onAction: retry,
                  onDismiss: () => setState(() => _retryKeep = null),
                ),
              ),
            // По умолчанию подсказка идёт сразу под кадром. Крупный текст
            // сдвигает только плашку, оставляя кадр на той же высоте.
            Positioned(
              left: photo.left + Space.s16,
              width: photo.width - Space.s32,
              top: 0,
              bottom: controlsBottom + Sizes.controlMd + Space.s4,
              child: IgnorePointer(
                child: CustomSingleChildLayout(
                  delegate: _HintLayout(hintTop),
                  child: AnimatedSwitcher(
                    duration: Motion.reveal,
                    switchInCurve: Motion.easeReveal,
                    switchOutCurve: Motion.easeReveal,
                    child: switch (_hint(data, near, ready)) {
                      null => const SizedBox.shrink(key: ValueKey('no-hint')),
                      (final text, final color, final padH) => KeyedSubtree(
                          // Смена текста — затухание; толчок — внутри, по
                          // своему ключу, и затухания не вызывает.
                          key: ValueKey(text),
                          child: TweenAnimationBuilder<double>(
                            // Толчок: короткий подъём и возврат, и свет один
                            // раз обегает обводку (Border Trail, автор
                            // 11.09.2026 — «усилим подсказку»). Новый номер
                            // толчка перезапускает с нуля.
                            key: ValueKey(_hintNudge),
                            tween: Tween<double>(
                                begin: _hintNudge == 0 ? 1.0 : 0.0, end: 1.0),
                            duration: _Hint.trailLap,
                            builder: (context, t, _) {
                              final stilled = Motion.stilled(context);
                              // Подъём — первые 420 мс круга.
                              final lift =
                                  (t * _Hint.trailLap.inMilliseconds / 420)
                                      .clamp(0.0, 1.0);
                              return Transform.scale(
                                alignment: Alignment.bottomCenter,
                                scale: stilled
                                    ? 1
                                    : 1 + 0.06 * math.sin(math.pi * lift),
                                child: _Hint(
                                  text: text,
                                  color: color,
                                  padH: padH,
                                  // Бегущий свет — движение; при «уменьшить
                                  // движение» его нет.
                                  trail: stilled || t >= 1 ? null : t,
                                ),
                              );
                            },
                          ),
                        ),
                    },
                  ),
                ),
              ),
            ),
            // Собрали — справа над кнопками «Ура, находка в альбоме!»
            // и «Убрать (N)» (`792:7480`), на месте подсказки.
            Positioned(
              right: insets.right + Space.s12,
              bottom: infoBottom,
              child: DsToastFound(
                shown: _undoOpen,
                message: L.foundToast,
                actionLabel: L.removeFor(_undoLeft),
                onAction: _uncollect,
              ),
            ),
            // «Наводим камеру…» (`Service/AR — наводим камеру`, `401:2681`),
            // пока камера поднимается. Уходит затуханием, открывая кадр
            // и фигурки, а не сменяется ими рывком.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: ready || _failed,
                child: AnimatedOpacity(
                  opacity: ready || _failed ? 0 : 1,
                  duration: Motion.reveal,
                  curve: Motion.easeReveal,
                  child: ColoredBox(
                    color: S.surfaceOverlay,
                    child: TickerMode(
                      enabled: !ready && !_failed,
                      child: const _Aiming(),
                    ),
                  ),
                ),
              ),
            ),
            // Крестик — над всем, и над «Наводим камеру…»: закрыть можно
            // и пока камера не поднялась.
            Positioned(
              left: insets.left + Space.s16,
              top: insets.top + Space.s12,
              child: DsIconButton(
                icon: DsIconName.x,
                type: DsIconButtonType.glass,
                size: DsIconButtonSize.sm,
                onPressed: widget.onClose,
              ),
            ),
            if (ready)
              Positioned(
                right: insets.right + Space.s16,
                top: insets.top + Space.s12,
                child: DsIconButton(
                  icon: DsIconName.share2,
                  type: DsIconButtonType.glass,
                  size: DsIconButtonSize.sm,
                  onPressed: _share,
                ),
              ),
            // Сетка своих снимков и снимок во весь экран поверх неё.
            // Оба приходят и уходят затуханием с лёгким масштабом — плавно,
            // а не подменой кадра (автор: «и плавно!»).
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_gallery,
                child: AnimatedSwitcher(
                  duration: Motion.reveal,
                  switchInCurve: Motion.easeReveal,
                  switchOutCurve: Motion.easeReveal,
                  transitionBuilder: _softly,
                  child: _gallery
                      ? MyGallery(
                          key: _galleryKey,
                          photos: data.photos,
                          onOpen: (i) => setState(() => _viewing = i),
                          onClose: () => setState(() => _gallery = false),
                          onDownload: _downloadMany,
                          onShare: (paths) {
                            Analytics.share('мои фото', paths.length);
                            PhoneGallery.share(paths);
                          },
                          onDelete: (paths) {
                            Analytics.deletePhotos('мои фото', paths.length);
                            for (final path in paths) {
                              data.onPhotoDeleted(path);
                            }
                          },
                        )
                      : const SizedBox.shrink(key: ValueKey('no-gallery')),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _viewing == null,
                child: AnimatedSwitcher(
                  duration: Motion.reveal,
                  switchInCurve: Motion.easeReveal,
                  switchOutCurve: Motion.easeReveal,
                  transitionBuilder: _softly,
                  child: switch (_viewing) {
                    final index? when data.photos.isNotEmpty => PhotoViewer(
                        key: const ValueKey('viewer'),
                        images: [
                          for (final p in data.photos) FileImage(File(p.path)),
                        ],
                        initial: index.clamp(0, data.photos.length - 1),
                        onClose: () => setState(() => _viewing = null),
                        actions: myPhotoActions(
                          data,
                          data.photos,
                          // Удалили последний — снимок закрывается, сетка
                          // остаётся и говорит, что здесь будут снимки.
                          onLastDeleted: () => setState(() => _viewing = null),
                        ),
                      ),
                    _ => const SizedBox.shrink(key: ValueKey('no-viewer')),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _beginFigureGesture(ScaleStartDetails details, String fallbackId) {
    final id = _dragTarget?.id ?? _active ?? fallbackId;
    _scaleTarget = id;
    _scaleFrom = _scale[id] ?? 1;
    _turnFrom = _turn[id] ?? 0;
    _dragFocal = details.localFocalPoint;
    if (_dragTarget != null && !_pinching) {
      HapticFeedback.selectionClick();
      setState(() {
        _lifted = id;
        _pressed = null;
      });
    }
  }

  void _updateFigureGesture(ScaleUpdateDetails details) {
    if (details.pointerCount > 1) {
      final id = _scaleTarget;
      if (id == null) return;
      setState(() {
        _scale[id] = (_scaleFrom * details.scale).clamp(_minScale, _maxScale);
        _turnTo(id, _turnFrom + details.rotation);
      });
      return;
    }
    final target = _dragTarget;
    final from = _dragFocal;
    if (_pinching || target == null || from == null) return;
    final focal = details.localFocalPoint;
    _dragFocal = focal;
    final center =
        target.home + (_shift[target.id] ?? Offset.zero) + (focal - from);
    final inside = Offset(
      center.dx.clamp(0.0, target.frame.width),
      center.dy.clamp(0.0, target.frame.height),
    );
    setState(() => _shift[target.id] = inside - target.home);
  }

  void _endFigurePointer(PointerEvent event) {
    _gesturePointers.remove(event.pointer);
    if (_gesturePointers.isEmpty) {
      _pinching = false;
      _dragTarget = null;
      _scaleTarget = null;
      _dragFocal = null;
    }
  }

  Widget _figureGestures(List<Gorodovoy> near, Widget child) {
    if (_failed) return child;
    return Listener(
      onPointerDown: (event) {
        _gesturePointers.add(event.pointer);
        _dragTarget ??= _pointerTarget;
        _pointerTarget = null;
        if (_gesturePointers.length > 1) _pinching = true;
      },
      onPointerUp: _endFigurePointer,
      onPointerCancel: _endFigurePointer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (details) => _beginFigureGesture(
            details, near.isEmpty ? 'sleeping' : near.first.id),
        onScaleUpdate: _updateFigureGesture,
        onScaleEnd: (_) {
          if (_lifted != null) setState(() => _lifted = null);
        },
        child: child,
      ),
    );
  }

  Widget _viewfinder(List<Gorodovoy> near, Widget? feed) => ClipRect(
      child: _figureGestures(
        near,
        Stack(
          fit: StackFit.expand,
          children: [
            if (widget.debugFeed case final feed?) Positioned.fill(child: feed),
            if (feed != null) Positioned.fill(child: feed),
            // Слой, который снимают затвор и «поделиться»: фигурки или спящий.
            // Плашки и кнопки в него не входят — на снимке только город
            // и городовой. Спящего снимают так же, как фигурку (автор,
            // 11.09.2026: пустой экран тоже хочется снять и отправить).
            if (!_failed)
              Positioned.fill(
                child: RepaintBoundary(
                  key: _figuresKey,
                  child: near.isEmpty ? _emptyState() : _figures(near),
                ),
              ),
            // Вспышка затвора: кадр снят. Короткая и неяркая — отклик,
            // а не событие.
            if (_shots > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_shots),
                    tween: Tween(begin: 0.5, end: 0),
                    duration: Motion.reveal,
                    builder: (context, t, _) => ColoredBox(
                      color: const Color(0xFFFFFFFF).withValues(alpha: t),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

  /// Камера и слой фигурок имеют постоянную геометрию в координатах
  /// корпуса. При физическом повороте изображение меняется непрерывно.
  Widget _cameraFrame(List<Gorodovoy> near, CameraController? camera) {
    final size = camera?.value.previewSize;
    if (camera == null || !camera.value.isInitialized || size == null) {
      return _viewfinder(near, null);
    }
    final preview = _ios ? camera.buildPreview() : CameraPreview(camera);
    return _viewfinder(near, _coverFeed(size.flipped, preview));
  }

  Widget _coverFeed(Size size, Widget preview) => FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(width: size.width, height: size.height, child: preview),
      );

  /// Фигурки тех, кто рядом.
  ///
  /// **Стенд показывает оба варианта рядом** — 24 кадра/с при 384 точках
  /// и 15 кадров/с при 320, — чтобы автор выбрала глазами (11.09.2026).
  /// В продуктовой сборке — один основной.
  Widget _figures(List<Gorodovoy> near) {
    final who = near.first;
    if (kStand && who.arVariants.length > 1) {
      return LayoutBuilder(
        builder: (context, box) {
          final area = box.biggest;
          final side = math.max(
              0.0,
              math.min(
                math.min(area.width / 2 - Space.s16, area.height - Space.s48),
                240.0,
              ));
          return Align(
            alignment: const Alignment(0, 0.15),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final key in const ['24', '15'])
                  if (who.arVariants[key] case final url?)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _figure(who, url, side, area.center(Offset.zero), area),
                        const SizedBox(height: Space.s8),
                        _Plate(
                          text: key == '24'
                              ? '24 кадра/с · 384'
                              : '15 кадров/с · 320',
                          size: 15,
                          padding: const EdgeInsets.symmetric(
                              horizontal: Space.s12, vertical: Space.s4),
                        ),
                      ],
                    ),
              ],
            ),
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final area = box.biggest;
        final slots = figureSlots(area, near.length);
        return Stack(
          children: [
            for (var i = 0; i < slots.length; i++)
              Positioned.fromRect(
                rect: slots[i],
                child: _figure(
                  near[i],
                  near[i].arUrl,
                  slots[i].width,
                  slots[i].center,
                  area,
                ),
              ),
          ],
        );
      },
    );
  }

  /// Места фигурок в кадре, ближний первым.
  ///
  /// **Фигурки не перекрывают друг друга** (автор, 11.09.2026). Зоны GPS
  /// соседних городовых могут накладываться, и в кадр встают двое-трое
  /// разом. Одна — крупно и чуть правее середины, как белка в макете.
  /// Две — лесенкой: ближний крупнее внизу справа, второй выше слева,
  /// каждый в своей половине высоты. Три и больше — сеткой в два столбца.
  /// Больше четырёх разом не показываем: мельче фигурку не разглядеть
  /// и не нажать.
  @visibleForTesting
  static List<Rect> figureSlots(Size area, int count) {
    if (count <= 0 || area.isEmpty) return const [];
    const gap = Space.s16;
    final w = area.width;
    final h = area.height;
    if (count == 1) {
      final side = math.min(math.min(w * 0.64, h), 280.0);
      return [
        Rect.fromLTWH((w - side) / 2 * 1.2, (h - side) / 2 * 1.05, side, side),
      ];
    }
    if (count == 2) {
      final half = (h - gap) / 2;
      final side = math.min(math.min(w * 0.62, half), 260.0);
      final second = side * 0.8;
      return [
        Rect.fromLTWH(w - side - w * 0.06, half + gap, side, side),
        Rect.fromLTWH(w * 0.06, half - second, second, second),
      ];
    }
    final n = math.min(count, 4);
    final rows = (n / 2).ceil();
    final side = math.min(
        math.min((w - gap * 3) / 2, (h - gap * (rows - 1)) / rows), 220.0);
    final left = (w - (side * 2 + gap)) / 2;
    final top = (h - (side * rows + gap * (rows - 1))) / 2;
    return [
      for (var i = 0; i < n; i++)
        Rect.fromLTWH(
          // Нечётное число — последний встаёт посередине своего ряда.
          n.isOdd && i == n - 1
              ? (w - side) / 2
              : left + (i % 2) * (side + gap),
          top + (i ~/ 2) * (side + gap),
          side,
          side,
        ),
    ];
  }

  Widget _figure(
          Gorodovoy who, String? url, double side, Offset home, Size area) =>
      _drag(
        who.id,
        home,
        area,
        onDoubleTap: (at) => _collectFind(who, at),
        child: SizedBox.square(
          dimension: side,
          // Нет принятого клипа — стоит постер. Движения нет, но фигурка
          // на месте, и собрать её можно.
          child: url == null
              ? _poster(who)
              : MediaImage(
                  url,
                  bundled: AppData.of(context).snapshot?.inBundle(url) ?? true,
                  fit: BoxFit.contain,
                  // Фигурка ещё не скачалась — стоит постер, собрать можно.
                  placeholder: _poster(who),
                ),
        ),
      );

  Widget _poster(Gorodovoy who) => Image(
        image: SnapshotImage(who.posterUrl),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      );

  /// Никого рядом — спящий в центре кадра. Его тоже можно двигать.
  Widget _emptyState() => LayoutBuilder(
        builder: (context, box) {
          final area = box.biggest;
          return Center(
            child: _drag(
              'sleeping',
              area.center(Offset.zero),
              area,
              child: SizedBox.square(
                dimension: math.min(296.0, area.shortestSide),
                child: Image(
                  image: AssetImage(
                      'assets/figures/sleeping-$_sleeping.ar15.webp'),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          );
        },
      );

  /// Нижняя панель (`1120:6160`): галерея · затвор · разворот камеры.
  Widget _controls(MyPhoto? lastPhoto) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: Space.s64,
        children: [
          Semantics(
            label: MyGallery.title,
            button: true,
            child: DsIconButton(
              icon: DsIconName.image,
              type: DsIconButtonType.glass,
              size: DsIconButtonSize.sm,
              thumbnail: lastPhoto == null
                  ? null
                  : ResizeImage(
                      FileImage(File(lastPhoto.path)),
                      width: (Sizes.touchMin *
                              MediaQuery.devicePixelRatioOf(context))
                          .ceil(),
                    ),
              onPressed: _openGallery,
            ),
          ),
          DecoratedBox(
            // У затвора в макете своя тень `DS/Shadow/md`: он главный
            // и должен отрываться от любого кадра.
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: Shadows.md,
            ),
            child: DsIconButton(
              icon: DsIconName.camera,
              type: DsIconButtonType.secondary,
              size: DsIconButtonSize.lg,
              onPressed: () {
                _shoot();
              },
            ),
          ),
          DsIconButton(
            icon: DsIconName.rotate,
            type: DsIconButtonType.glass,
            size: DsIconButtonSize.sm,
            onPressed: _flip,
          ),
        ],
      );
}

/// Плашка с текстом поверх кадра (`Txt`, `264:1326` и `264:1317`).
///
/// Тёмное стекло: `surface-overlay` на 40 %, размытие фона 20, радиус 16.
/// Обводка в 1 точку — белая слева и растворяется к правому краю: так
/// плашка отделяется от светлого кадра, не превращаясь в рамку.
///
/// Кегли 15 и 17 в шкалу не входят — так в макете, стиля текста у плашек
/// нет. Насыщенность и интерлиньяж как у `Label`: 600 и 1.5.
class _Plate extends StatelessWidget {
  const _Plate({
    required this.text,
    required this.size,
    required this.padding,
  });

  final String text;
  final double size;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(Radii.base);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        // Радиус размытия Figma — это две сигмы.
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: CustomPaint(
          foregroundPainter: _FadingStroke(radius),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: S.surfaceOverlay.withValues(alpha: 0.4),
              borderRadius: radius,
            ),
            child: Padding(
              padding: padding,
              child: Text(
                typograph(text),
                textAlign: TextAlign.center,
                style: T.labelBase.copyWith(
                  fontSize: size,
                  height: 1.5,
                  letterSpacing: 0,
                  color: S.textOnAction,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Обводка плашки: белая слева, прозрачная справа, внутри контура.
class _FadingStroke extends CustomPainter {
  const _FadingStroke(this.radius);

  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
      ).createShader(rect);
    canvas.drawRRect(radius.toRRect(rect.deflate(0.5)), paint);
  }

  @override
  bool shouldRepaint(_FadingStroke old) => old.radius != radius;
}

/// «Наводим камеру…» и три точки. Точки идут волной — экран живой,
/// а не завис. При «уменьшить движение» стоят, как в макете: 100, 60, 30 %.
class _Aiming extends StatefulWidget {
  const _Aiming();

  @override
  State<_Aiming> createState() => _AimingState();
}

class _AimingState extends State<_Aiming> with SingleTickerProviderStateMixin {
  static const _text = 'Наводим камеру…';
  static const _rest = [1.0, 0.6, 0.3];

  late final AnimationController _wave = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.stilled(context)) {
      _wave.stop();
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  double _level(int i) {
    if (!_wave.isAnimating) return _rest[i];
    // Волна бежит слева направо: у каждой точки свой сдвиг по фазе.
    final t = _wave.value - i / 3;
    return 0.3 + 0.7 * (0.5 + 0.5 * math.cos(2 * math.pi * t));
  }

  @override
  Widget build(BuildContext context) {
    final white = InkMode.onDark.textDefault;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _wave,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: Space.s8),
                  Opacity(
                    opacity: _level(i),
                    child: SizedBox.square(
                      dimension: 10,
                      child: DecoratedBox(
                        decoration:
                            BoxDecoration(color: white, shape: BoxShape.circle),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.s16),
          Text(_text, style: T.bodyBase.copyWith(color: white)),
        ],
      ),
    );
  }
}

class _HintLayout extends SingleChildLayoutDelegate {
  const _HintLayout(this.preferredTop);

  final double preferredTop;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
        (size.width - childSize.width) / 2,
        math.min(preferredTop, size.height - childSize.height),
      );

  @override
  bool shouldRelayout(_HintLayout oldDelegate) =>
      preferredTop != oldDelegate.preferredTop;
}

/// Подсказка камеры над кнопками. Полупрозрачная заливка под блюром,
/// без обводки и без бегущего света: всё внимание на городового.
class _Hint extends StatelessWidget {
  const _Hint({
    required this.text,
    required this.color,
    required this.padH,
    this.trail,
  });

  final String text;
  final Color color;
  final double padH;

  /// Где бегущий свет на круге, 0…1. `null` — света нет.
  final double? trail;

  /// Один круг света по обводке.
  static const trailLap = Duration(milliseconds: 1100);

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(Radii.base);
    final bodySize = T.bodyBase.fontSize!;
    final enlarged = MediaQuery.textScalerOf(context).scale(bodySize) > bodySize;
    final style = enlarged ? T.bodyBase : T.bodyXs;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, borderRadius: radius),
          position: DecorationPosition.background,
          child: CustomPaint(
            foregroundPainter:
                trail == null ? null : _TrailPainter(radius, trail!),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: padH, vertical: Space.s8),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: style.copyWith(color: S.textOnAction),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Border Trail (motion-primitives): светлый отрезок бежит по контуру.
///
/// Длина — пятая часть контура, хвост гаснет к концу. Весь свет проявляется
/// в начале круга и тает к его концу — без вспышки и без обрыва.
class _TrailPainter extends CustomPainter {
  const _TrailPainter(this.radius, this.t);

  final BorderRadius radius;
  final double t;

  static const _pieces = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = radius.toRRect((Offset.zero & size).deflate(1));
    final metric = (Path()..addRRect(rrect)).computeMetrics().first;
    final length = metric.length;
    final head = t * length;
    final tail = length * 0.2;
    final fade = math.sin(math.pi * t);
    for (var i = 0; i < _pieces; i++) {
      final from = head - tail * (i + 1) / _pieces;
      final to = head - tail * i / _pieces;
      final alpha = fade * (1 - i / _pieces);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
      // Отрезок может пересечь начало контура — тогда рисуем в два куска.
      void segment(double a, double b) {
        if (b <= a) return;
        canvas.drawPath(metric.extractPath(a, b), paint);
      }

      if (from < 0) {
        segment(length + from, length);
        segment(0, to);
      } else {
        segment(from, to);
      }
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.t != t || old.radius != radius;
}

/// Кольцо на месте касания: расходится и гаснет. [echo] — второе, после
/// одиночного тапа: пунктиром подсказывает «ещё раз», чуть позже и тише.
class _Ripple extends StatelessWidget {
  const _Ripple({required this.at, required this.echo, required this.onDone});

  final Offset at;
  final bool echo;
  final VoidCallback onDone;

  static const _duration = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _duration,
      curve: Motion.easeOut,
      onEnd: onDone,
      builder: (context, t, _) {
        final radius = (echo ? 26.0 : 18.0) + 26.0 * t;
        final alpha = (echo ? 0.55 : 0.8) * (1 - t);
        return CustomPaint(
          painter: _RingPainter(at, radius, alpha),
          size: Size.infinite,
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.center, this.radius, this.alpha);

  final Offset center;
  final double radius;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFFFFFFF).withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.radius != radius || old.alpha != alpha || old.center != center;
}
