// Плюс, минус и прицел — знаки, которых в ките ещё нет.
//
// **Это временно, и так и задумано.** Автор попросила кнопки зума
// и «показать меня» 09.09.2026; в Figma они не нарисованы, а выдумывать
// фирменный глиф за дизайнера нельзя. Плюс и минус — не графика,
// а геометрия: две палки под прямым углом, и нарисовать их линиями
// честнее, чем притворяться, будто они приехали из кита.
//
// Прицел сложнее и ближе к настоящему глифу: круг с четырьмя рисками
// и точкой посередине. Он тоже здесь до тех пор, пока не появится
// в макете, — и тогда весь файл уходит целиком, а кнопки берут
// `DsIconName` как все остальные.
//
// Геометрия — та же, что у остальных глифов кита: поле 16×16, обводка
// 1.5, скруглённые концы (`ds/flutter.md`). Так знаки встают в один ряд
// с китовыми и не выбиваются толщиной.

import 'package:flutter/widgets.dart';

import '../../../ds/ds.dart';

/// Какой знак нарисовать.
enum MapGlyph { plus, minus, locate }

class MapGlyphIcon extends StatelessWidget {
  const MapGlyphIcon(this.glyph, {super.key, this.color});

  final MapGlyph glyph;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _side,
        height: _side,
        child: CustomPaint(
          painter: _Painter(glyph, color ?? InkMode.light.textDefault),
        ),
      );

  static const _side = 16.0;
}

class _Painter extends CustomPainter {
  const _Painter(this.glyph, this.color);

  final MapGlyph glyph;
  final Color color;

  /// Обводка у глифов кита — 1.5 при поле 16.
  static const _stroke = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final c = Offset(size.width / 2, size.height / 2);

    switch (glyph) {
      case MapGlyph.plus:
        // Плечи по 5 от середины: у поля 16 это отступ 3 от края —
        // столько же воздуха, сколько у китовых глифов.
        canvas.drawLine(Offset(c.dx - 5, c.dy), Offset(c.dx + 5, c.dy), paint);
        canvas.drawLine(Offset(c.dx, c.dy - 5), Offset(c.dx, c.dy + 5), paint);
      case MapGlyph.minus:
        canvas.drawLine(Offset(c.dx - 5, c.dy), Offset(c.dx + 5, c.dy), paint);
      case MapGlyph.locate:
        // Круг с четырьмя рисками наружу и точкой в середине —
        // общепринятый знак «найди меня». Своего изобретать не стали:
        // на карте человек ищет его глазами, а не разгадывает.
        canvas.drawCircle(c, 4.5, paint);
        for (final d in const [
          Offset(0, -1),
          Offset(0, 1),
          Offset(-1, 0),
          Offset(1, 0),
        ]) {
          canvas.drawLine(
            c + Offset(d.dx * 5.5, d.dy * 5.5),
            c + Offset(d.dx * 7.5, d.dy * 7.5),
            paint,
          );
        }
        canvas.drawCircle(c, 1.25, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Painter old) => old.glyph != glyph || old.color != color;
}
