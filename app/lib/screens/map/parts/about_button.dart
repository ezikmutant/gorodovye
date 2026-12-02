// Кнопка «О Городовых» на карте. Figma `About` (`920:5866`, 01.10.2026).
//
// Замена обычной круглой кнопки с вопросом: в тот же круг 44 из-за края
// выглядывает сам Городовой, а вопрос стоит поверх него на белой подложке.
// Автор назвала это «кастомной заменой кнопке О городовых» — в кит она
// не входит, живёт одна на одном экране, поэтому и лежит здесь, рядом
// с картой, а не в `ds/`.
//
// Числа сняты с узла: круг 44, `surface-default`, обводка 1 `border-default`,
// всё лишнее обрезается кругом. Фигурка — квадрат 49.7, повёрнутый
// на 13.83°, центр рамки поворота в (31.2, 27.9). Вопрос — свой, крупнее
// китового `question`: контур из узла `920:6278`, обводка 1.5; под ним
// тот же контур белым толщиной 5 (`920:5867`) — чтобы знак читался
// поверх красной шапки.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ds/ds.dart';

class AboutButton extends StatefulWidget {
  const AboutButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<AboutButton> createState() => _AboutButtonState();
}

class _AboutButtonState extends State<AboutButton> {
  bool _down = false;

  /// Рамка повёрнутой картинки в макете: левый верх и сторона.
  static const _frameLeft = 1.12;
  static const _frameTop = -2.16;
  static const _frameSide = 60.153;

  /// Сама картинка и её поворот.
  static const _figureSide = 49.711;
  static const _turn = 13.83 * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'О Городовых',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onPressed,
        // Нажатие — лёгкое проседание на `pressScale`: отклик пальцу,
        // а не событие. Вниз быстрее, обратно мягче — как у карточек.
        child: AnimatedScale(
          scale: _down ? Motion.pressScale : 1,
          duration: _down ? Motion.pressIn : Motion.pressOut,
          curve: Motion.easeOut,
          child: Container(
            width: Sizes.touchMin,
            height: Sizes.touchMin,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: S.surfaceDefault,
              shape: BoxShape.circle,
              border: Border.all(color: S.borderDefault),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: _frameLeft,
                  top: _frameTop,
                  width: _frameSide,
                  height: _frameSide,
                  child: Center(
                    child: Transform.rotate(
                      angle: _turn,
                      child: Image.asset(
                        'assets/figures/about-button.webp',
                        width: _figureSide,
                        height: _figureSide,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  left: 14,
                  top: 13,
                  width: 16,
                  height: 16,
                  child: AboutQuestion(halo: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Вопрос «О Городовых» — крупнее китового `question`: тот занимает две
/// трети поля 16, и рядом со значком фильтров, который заполняет поле
/// целиком, читался мелким (автор, 01.10.2026). Этот нарисован автором
/// для кнопки с Городовым (`920:6278`) и стоит в обеих кнопках —
/// с выглядывающим Городовым и в обычной, после первого открытия.
class AboutQuestion extends StatelessWidget {
  const AboutQuestion({super.key, this.halo = false});

  /// Белая подложка толщиной 5 — нужна только поверх фигурки.
  final bool halo;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 16,
        child: CustomPaint(painter: _QuestionPainter(halo)),
      );
}

class _QuestionPainter extends CustomPainter {
  const _QuestionPainter(this.halo);

  final bool halo;

  // Контуры из `920:6278`, приведены `tool/icons_from_figma.py` к M/L/C/Z.
  static final _hook = Path()
    ..moveTo(3.609, 5.35)
    ..cubicTo(3.609, 2.762, 5.478, 1.036, 7.635, 1.036)
    ..cubicTo(9.936, 1.036, 11.662, 2.618, 11.662, 4.775)
    ..cubicTo(11.662, 7.075, 8.354, 7.794, 8.354, 9.52)
    ..lineTo(8.354, 11.389);

  static final _dot = Path()
    ..addOval(
        Rect.fromCircle(center: const Offset(8.401, 14.921), radius: 1.078));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 16);
    Paint line(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = c;

    // Подложка: белая, толщиной 5 — и у крючка, и у точки.
    if (halo) {
      final under = line(S.surfaceDefault, 5);
      canvas
        ..drawPath(_hook, under)
        ..drawPath(_dot, under)
        ..drawPath(_dot, Paint()..color = S.surfaceDefault);
    }

    final ink = InkMode.light.textDefault;
    canvas
      ..drawPath(_hook, line(ink, 1.5))
      ..drawPath(_dot, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_QuestionPainter old) => old.halo != halo;
}
