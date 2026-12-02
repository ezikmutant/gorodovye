// Снимки во весь экран: `Screen/PhotoViewer` (`498:5266`), со своими
// снимками — `Просмотр снимка МОИ фото` (`698:4079`).
//
// Общий для своих снимков. Шторка для фото «Как выглядит» пока держит свою
// копию того же устройства (`find/find_sheet.dart`, `_photoViewer`) — её
// стоит перевести сюда, чтобы правки жестов жили в одном месте.
//
// **Кадр не кадрируется никогда.** Снимок ложится целиком, с полями
// по краям, если они нужны. Счётчик, а не точки: «2 / 7» читается при
// любом числе снимков.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../ds/ds.dart';

/// Кнопка внизу просмотра. Получает номер открытого снимка.
class PhotoAction {
  const PhotoAction(this.icon, this.onPressed);

  final DsIconName icon;
  final void Function(int index) onPressed;
}

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.images,
    required this.onClose,
    this.initial = 0,
    this.actions = const [],
  });

  final List<ImageProvider> images;
  final VoidCallback onClose;
  final int initial;

  /// Кнопки внизу: у своих снимков — удалить, скачать, поделиться.
  /// Пусто — кнопок нет, как у фото места.
  final List<PhotoAction> actions;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  final _zoom = TransformationController();
  bool _zoomed = false;

  /// Пальцев на снимке. Два — щипок, и листание выключается сразу, а не
  /// когда снимок уже увеличен: иначе лента забирает жест себе
  /// (автор, 11.09.2026 — увеличивалось только под одним углом).
  int _fingers = 0;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onZoom);
  }

  @override
  void didUpdateWidget(PhotoViewer old) {
    super.didUpdateWidget(old);
    // Снимок удалили — открытым остаётся соседний, а не пустое место.
    final last = widget.images.length - 1;
    if (last >= 0 && _index > last) {
      _index = last;
      if (_pages.hasClients) _pages.jumpToPage(last);
    }
  }

  @override
  void dispose() {
    _zoom.removeListener(_onZoom);
    _zoom.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _finger(int delta) {
    final pinching = _fingers > 1;
    _fingers = math.max(0, _fingers + delta);
    if ((_fingers > 1) != pinching) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final count = widget.images.length;
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: S.surfaceOverlay)),
        Positioned.fill(
          child: Listener(
            onPointerDown: (_) => _finger(1),
            onPointerUp: (_) => _finger(-1),
            onPointerCancel: (_) => _finger(-1),
            child: PageView.builder(
              controller: _pages,
              itemCount: count,
              physics: _zoomed || _fingers > 1
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              onPageChanged: (i) {
                // Соседний снимок открывается целиком, а не тем куском,
                // до которого дощипали предыдущий.
                _zoom.value = Matrix4.identity();
                setState(() {
                  _index = i;
                  _zoomed = false;
                });
              },
              itemBuilder: (context, i) => InteractiveViewer(
                transformationController: i == _index ? _zoom : null,
                minScale: 1,
                maxScale: 4,
                // Ребёнок во весь кадр: щипок мимо снимка — а мимо него
                // почти всё поле — тоже должен увеличивать. Снимок во всю
                // ширину, без полей: так в макете.
                child: SizedBox.expand(
                  child: Center(
                    child: Image(
                      image: widget.images[i],
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: Space.s16,
          top: insets.top + Space.s12,
          child: DsIconButton(
            icon: DsIconName.x,
            type: DsIconButtonType.glass,
            size: DsIconButtonSize.sm,
            onPressed: widget.onClose,
          ),
        ),
        if (count > 0)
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
                  // На стекле тёмный текст — `text-default`, как в макете.
                  child: Text(
                    '${_index + 1} / $count',
                    style: T.labelSm.copyWith(color: InkMode.light.textDefault),
                  ),
                ),
              ),
            ),
          ),
        if (widget.actions.isNotEmpty && count > 0)
          Positioned(
            left: 0,
            right: 0,
            // В макете 32 от низа экрана — здесь от системной панели.
            bottom: insets.bottom + Space.s32,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (i, action) in widget.actions.indexed) ...[
                  if (i > 0) const SizedBox(width: Space.s48),
                  DsIconButton(
                    icon: action.icon,
                    type: DsIconButtonType.glass,
                    size: DsIconButtonSize.sm,
                    onPressed: () => action.onPressed(_index),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
