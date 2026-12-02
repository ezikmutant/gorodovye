// Картинка тяжёлого слоя: фото «Как выглядит», фигурка для камеры.
//
// Тяжёлый слой в сборке — обычный ассет. Не в сборке — файл из кэша
// на телефоне, а пока его нет, заглушка на его месте
// (`directives/directive_content_admin.md`, «Два слоя»).

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../data/media.dart';
import '../ds/ds.dart';

class MediaImage extends StatefulWidget {
  const MediaImage(
    this.path, {
    super.key,
    required this.bundled,
    this.fit = BoxFit.contain,
    this.width,
    this.placeholder,
  });

  /// Путь внутри сборки, как в снапшоте.
  final String path;

  /// Лежит ли тяжёлый слой в сборке (`Snapshot.heavyBundled`).
  final bool bundled;

  final BoxFit fit;
  final double? width;

  /// Что стоит, пока файла нет: не скачался, нет сети, нет хостинга.
  final Widget? placeholder;

  @override
  State<MediaImage> createState() => _MediaImageState();
}

class _MediaImageState extends State<MediaImage> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(MediaImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.bundled != widget.bundled) {
      _file = null;
      _resolve();
    }
  }

  void _resolve() {
    if (widget.bundled) return;
    final store = MediaStore.instance;
    // Уже скачанное — сразу, без кадра заглушки.
    _file = store.cached(widget.path);
    if (_file != null) return;
    final path = widget.path;
    store.fetch(path).then((file) {
      if (mounted && file != null && widget.path == path) {
        setState(() => _file = file);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ImageProvider image;
    if (widget.bundled) {
      image = AssetImage(widget.path);
    } else if (kIsWeb && MediaStore.instance.url(widget.path) != null) {
      // Телеграм (веб): файлов на телефоне нет, картинка — по адресу.
      image = NetworkImage(MediaStore.instance.url(widget.path).toString());
    } else if (_file case final file?) {
      image = FileImage(file);
    } else {
      return widget.placeholder ?? SizedBox(width: widget.width);
    }
    return Image(
      image: image,
      width: widget.width,
      fit: widget.fit,
      // Анимированный WebP фигурки не должен мигать пустотой между
      // сменой источника.
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      // Скачанное проявляется, а не выскакивает поверх заглушки.
      // Из сборки картинка приходит сразу — ей проявляться незачем.
      frameBuilder: widget.bundled
          ? null
          : (context, child, frame, sync) => sync
              ? child
              : AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: Motion.reveal,
                  curve: Motion.easeReveal,
                  child: child,
                ),
    );
  }
}
