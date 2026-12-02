// Свои снимки сеткой — кнопка «Галерея» в камере.
//
// Раньше кнопка открывала сразу первый снимок во весь экран, и остальные
// приходилось листать вслепую. Автор, 11.09.2026: «стандартную галерею
// с превью». Макета пока нет, поэтому устроено как галерея телефона: сетка
// в три столбца с узкими зазорами, новые снимки первыми, тап по превью —
// снимок во весь экран, где его листают, удаляют, скачивают и отправляют.
//
// **Выбор нескольких** (автор, 11.09.2026) — тоже как в галерее телефона:
// долгое нажатие на превью начинает выбор, дальше тапы добавляют и убирают,
// внизу приезжает панель «скачать · поделиться · удалить». Крестик и
// системная «назад» сначала снимают выбор, потом закрывают сетку.
//
// Экран живёт поверх камеры, поэтому тёмный — тем же `surface-overlay`,
// что и её фон: переход из кадра в сетку не вспыхивает белым.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/finds.dart';
import '../ds/ds.dart';

class MyGallery extends StatefulWidget {
  const MyGallery({
    super.key,
    required this.photos,
    required this.onOpen,
    required this.onClose,
    required this.onDownload,
    required this.onShare,
    required this.onDelete,
  });

  /// Снимки, новые первыми.
  final List<MyPhoto> photos;
  final ValueChanged<int> onOpen;
  final VoidCallback onClose;

  /// Действия над выбранными — пути снимков в порядке сетки.
  final ValueChanged<List<String>> onDownload;
  final ValueChanged<List<String>> onShare;
  final ValueChanged<List<String>> onDelete;

  static const title = 'Мои фото';

  @override
  State<MyGallery> createState() => MyGalleryState();
}

class MyGalleryState extends State<MyGallery> {
  /// Зазор между превью — как в галерее телефона: сетка читается одним
  /// полотном, а не набором карточек.
  static const _gap = 2.0;

  /// Место под панель действий снизу — чтобы последний ряд не прятался
  /// под ней, и чтобы сетка не прыгала, когда панель приезжает.
  static const _barReserve = 96.0;

  final Set<String> _picked = {};

  bool get _selecting => _picked.isNotEmpty;

  /// Снять выбор. `true` — было что снимать: «назад» закрыла выбор,
  /// а сетка осталась.
  bool clearSelection() {
    if (!_selecting) return false;
    setState(_picked.clear);
    return true;
  }

  @override
  void didUpdateWidget(MyGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Удалённые снимки выпадают из выбора сами.
    final alive = {for (final p in widget.photos) p.path};
    _picked.removeWhere((path) => !alive.contains(path));
  }

  void _toggle(String path) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_picked.remove(path)) _picked.add(path);
    });
  }

  /// Выбранные в порядке сетки, а не в порядке нажатий.
  List<String> get _paths => [
        for (final p in widget.photos)
          if (_picked.contains(p.path)) p.path,
      ];

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final white = InkMode.onDark.textDefault;
    final photos = widget.photos;
    return ColoredBox(
      color: S.surfaceOverlay,
      child: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                    Space.s16, insets.top + Space.s12, Space.s16, Space.s12),
                child: Row(
                  children: [
                    DsIconButton(
                      icon: DsIconName.x,
                      type: DsIconButtonType.secondary,
                      size: DsIconButtonSize.sm,
                      // В выборе крестик снимает выбор, а не закрывает сетку.
                      onPressed: () {
                        if (!clearSelection()) widget.onClose();
                      },
                    ),
                    const SizedBox(width: Space.s12),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: Motion.reveal,
                        switchInCurve: Motion.easeReveal,
                        switchOutCurve: Motion.easeReveal,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, if (current != null) current],
                        ),
                        child: Text(
                          _selecting
                              ? 'Выбрано ${_picked.length}'
                              : MyGallery.title,
                          key: ValueKey(_selecting ? _picked.length : -1),
                          style: T.bodyBase.copyWith(color: white),
                        ),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: _selecting ? 0 : 1,
                      duration: Motion.reveal,
                      curve: Motion.easeReveal,
                      child: Text('${photos.length}',
                          style: T.bodySm
                              .copyWith(color: InkMode.onDark.textMuted)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: photos.isEmpty
                    ? const _Empty()
                    : GridView.builder(
                  padding: EdgeInsets.fromLTRB(
                      _gap, 0, _gap, insets.bottom + _barReserve),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: _gap,
                    crossAxisSpacing: _gap,
                  ),
                  itemCount: photos.length,
                  itemBuilder: (context, i) {
                    final path = photos[i].path;
                    return _Thumb(
                      key: ValueKey(path),
                      path: path,
                      selecting: _selecting,
                      picked: _picked.contains(path),
                      onTap: _selecting
                          ? () => _toggle(path)
                          : () => widget.onOpen(i),
                      onLongPress: () => _toggle(path),
                    );
                  },
                ),
              ),
            ],
          ),
          // Панель действий над выбранными — приезжает снизу, когда выбран
          // хоть один снимок, и уходит туда же.
          Positioned(
            left: 0,
            right: 0,
            bottom: insets.bottom + Space.s24,
            child: IgnorePointer(
              ignoring: !_selecting,
              child: AnimatedSlide(
                offset: _selecting ? Offset.zero : const Offset(0, 0.6),
                duration: Motion.reveal,
                curve: Motion.easeReveal,
                child: AnimatedOpacity(
                  opacity: _selecting ? 1 : 0,
                  duration: Motion.reveal,
                  curve: Motion.easeReveal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DsIconButton(
                        icon: DsIconName.download,
                        type: DsIconButtonType.glass,
                        size: DsIconButtonSize.sm,
                        onPressed: () {
                          widget.onDownload(_paths);
                          clearSelection();
                        },
                      ),
                      const SizedBox(width: Space.s48),
                      DsIconButton(
                        icon: DsIconName.share2,
                        type: DsIconButtonType.glass,
                        size: DsIconButtonSize.sm,
                        // После отправки выбор остаётся: часто шлют
                        // те же снимки ещё кому-то.
                        onPressed: () => widget.onShare(_paths),
                      ),
                      const SizedBox(width: Space.s48),
                      DsIconButton(
                        icon: DsIconName.trash,
                        type: DsIconButtonType.glass,
                        size: DsIconButtonSize.sm,
                        onPressed: () {
                          widget.onDelete(_paths);
                          clearSelection();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Превью снимка. Проявляется, когда картинка готова, — сетка не мигает
/// пустыми клетками; под пальцем чуть проседает. В выборе у каждого превью
/// кружок в углу, выбранное чуть уменьшается и притеняется.
class _Thumb extends StatefulWidget {
  const _Thumb({
    super.key,
    required this.path,
    required this.selecting,
    required this.picked,
    required this.onTap,
    required this.onLongPress,
  });

  final String path;
  final bool selecting;
  final bool picked;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  bool _down = false;

  /// Превью декодируется уменьшенным: снимок 1080 по ширине в клетку
  /// в треть экрана — лишняя память и дёрганая прокрутка.
  static const _decodeWidth = 360;

  @override
  Widget build(BuildContext context) {
    final duration = _down ? Motion.pressIn : Motion.pressOut;
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? Motion.pressScale : (widget.picked ? 0.9 : 1),
        duration: widget.picked ? Motion.reveal : duration,
        curve: Motion.easeOut,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: P.inkA30,
              child: Image(
                image: ResizeImage(FileImage(File(widget.path)),
                    width: _decodeWidth),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) => sync
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: Motion.reveal,
                        curve: Motion.easeReveal,
                        child: child,
                      ),
              ),
            ),
            // Выбранное притеняется: отметка читается на любом снимке.
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: widget.picked ? 1 : 0,
                duration: Motion.reveal,
                curve: Motion.easeReveal,
                child: const ColoredBox(color: P.inkA30),
              ),
            ),
            Positioned(
              top: Space.s8,
              right: Space.s8,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: widget.selecting ? 1 : 0,
                  duration: Motion.reveal,
                  curve: Motion.easeReveal,
                  child: _Mark(picked: widget.picked),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Кружок выбора: пустой с белой обводкой или залитый терракотой с галочкой.
class _Mark extends StatelessWidget {
  const _Mark({required this.picked});

  final bool picked;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.pressIn,
      curve: Motion.easeOut,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: picked ? S.surfaceAccent : const Color(0x00000000),
        border: Border.all(color: InkMode.onDark.textDefault, width: 1.5),
      ),
      child: picked
          ? Center(
              child: DsIcon(DsIconName.check,
                  size: 14, color: InkMode.onDark.textDefault),
            )
          : null,
    );
  }
}

/// Снимков пока нет. Сетка всё равно открывается и говорит, что здесь
/// будет: кнопка, которая молча ничего не делает, читается как поломка
/// (автор, 11.09.2026). **Текст черновой** — до слова автора.
class _Empty extends StatelessWidget {
  const _Empty();

  static const title = 'Здесь будут твои снимки';
  static const hint =
      'Сними городового затвором — снимок появится здесь и в галерее телефона';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.s32, 0, Space.s32, Space.s64),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DsIcon(DsIconName.image,
                size: Space.s32, color: InkMode.onDark.textMuted),
            const SizedBox(height: Space.s16),
            Text(typograph(title),
                textAlign: TextAlign.center,
                style: T.bodyBase.copyWith(color: InkMode.onDark.textDefault)),
            const SizedBox(height: Space.s8),
            Text(typograph(hint),
                textAlign: TextAlign.center,
                style: T.bodySm.copyWith(color: InkMode.onDark.textMuted)),
          ],
        ),
      ),
    );
  }
}
