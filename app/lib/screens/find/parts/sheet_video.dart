// Фигурка в движении на шторке и на сервисных страницах.
//
// ## Почему клип обычный, а не прозрачный
//
// Прозрачное видео во Flutter не собирается. `video_player` отдаёт кадр
// **платформенной текстурой**: её нельзя ни замаскировать, ни положить
// в offscreen-слой — движок рисует на её месте чёрный прямоугольник.
// Пробовали 2026-09-10 упакованный клип (цвет сверху, маска снизу) плюс
// `dstIn` — почернела вся шапка шторки, и это не настройка, а граница
// платформы.
//
// Решение автора того же дня: «можно не на прозрачном фоне, а на фоне
// шторки F6F5F3». Фон подмешан в клип в конвейере, и квадрат видео
// совпадает с подложкой тон в тон. Сервисным страницам прозрачность тоже
// не нужна (автор, 11.09.2026): клип заливается фоном своей страницы.
//
// ## Бесшовный старт
//
// Плеер заводится не мгновенно, и пока он заводится, на месте фигурки
// что-то стоит. Раньше это был дышащий постер — другой масштаб, другая
// поза, — и в момент подмены фигурка дёргалась: «противная секунда»
// (автор, 11.09.2026). Теперь на этом месте **точный первый кадр клипа**,
// снятый с того самого файла, неподвижно. Видео проявляется, только когда
// реально пошли кадры, а до тех пор кадр лежит поверх: ни чёрной вспышки
// пустой текстуры, ни рывка.
//
// ## Чего здесь нет
//
// Звука: у клипов его нет и не будет — фигурка дышит, а не разговаривает.
// Управления: петля крутится сама, останавливать её человеку незачем.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../data/media.dart';

class SheetVideo extends StatefulWidget {
  const SheetVideo({
    super.key,
    required this.asset,
    required this.poster,
    this.play = true,
    this.bundled = true,
    this.alignment = Alignment.center,
  });

  /// Какую часть кадра держать, если слот не квадратный и края срезаются.
  /// Онбординг на коротких экранах режет картинку по высоте — фигура
  /// должна остаться в кадре.
  final Alignment alignment;

  /// Путь к клипу внутри бандла.
  final String asset;

  /// Лежит ли клип в сборке. Нет — берётся из кэша на телефоне или
  /// скачивается (`data/media.dart`).
  final bool bundled;

  /// Что стоит, пока видео не пошло, и что останется, если оно не заведётся
  /// вовсе. Для бесшовного старта — первый кадр этого же клипа.
  final Widget poster;

  /// Крутить ли петлю. Выключается, когда фигурку всё равно не видно.
  final bool play;

  @override
  State<SheetVideo> createState() => _SheetVideoState();
}

class _SheetVideoState extends State<SheetVideo> {
  VideoPlayerController? _player;

  /// Пошли ли настоящие кадры. До этого поверх лежит [SheetVideo.poster].
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final VideoPlayerController player;
    if (widget.bundled) {
      player = VideoPlayerController.asset(widget.asset);
    } else if (kIsWeb) {
      // Телеграм (веб): клип — прямо с хостинга, браузер кэширует сам.
      final url = MediaStore.instance.url(widget.asset);
      if (url == null) return;
      player = VideoPlayerController.networkUrl(url);
    } else {
      final store = MediaStore.instance;
      final file = store.cached(widget.asset) ?? await store.fetch(widget.asset);
      if (file == null || !mounted) return;
      player = VideoPlayerController.file(file);
    }
    try {
      await player.initialize();
    } catch (_) {
      // Кодек не взял файл — остаёмся с кадром. Пустой квадрат на месте
      // главного объекта карточки был бы хуже неподвижной фигурки.
      await player.dispose();
      return;
    }
    if (!mounted) {
      await player.dispose();
      return;
    }
    await player.setLooping(true);
    await player.setVolume(0);
    player.addListener(_onTick);
    if (widget.play) await player.play();
    setState(() => _player = player);
  }

  /// Кадр сменится на видео, когда позиция уйдёт от нуля: значит, декодер
  /// уже отдал картинку, и текстура не пустая.
  void _onTick() {
    final player = _player;
    if (_started || player == null) return;
    if (player.value.position > Duration.zero) {
      player.removeListener(_onTick);
      setState(() => _started = true);
    }
  }

  @override
  void didUpdateWidget(SheetVideo old) {
    super.didUpdateWidget(old);
    final player = _player;
    if (player == null) return;
    if (widget.play && !player.value.isPlaying) {
      player.play();
    } else if (!widget.play && player.value.isPlaying) {
      player.pause();
    }
  }

  @override
  void dispose() {
    _player
      ?..removeListener(_onTick)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player == null) return widget.poster;
    // Клип квадратный, слот тоже — растягиваем на весь слот без полей.
    // `FittedBox` с `cover` подстрахует, если конвейер однажды отдаст
    // кадр другой пропорции: лучше срезать края, чем показать полосы
    // другого тона по бокам.
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.cover,
          alignment: widget.alignment,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: player.value.size.width,
            height: player.value.size.height,
            // В вебе (Телеграм) клип — HTML-элемент `<video>`, вставленный
            // платформенным видом, а такой вид забирает касание себе:
            // тройной тап по фигурке на «О Городовых» не доходил до счётчика,
            // и тайный слой не включался. `AbsorbPointer` принимает касание
            // за клип и отдаёт его тому, кто над ним. На телефоне клип —
            // текстура, жесты и так проходят, там обёртка не нужна.
            child: kIsWeb
                ? AbsorbPointer(child: VideoPlayer(player))
                : VideoPlayer(player),
          ),
        ),
        if (!_started) widget.poster,
      ],
    );
  }
}
