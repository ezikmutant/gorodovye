// Карточка находки — доменный блок экрана «Находки».
//
// Директива (`directive_screens.md`, фаза 3) велит такие блоки держать
// **рядом с экраном**, а не тащить в дизайн-систему: в ДС они попадают
// только когда встретятся на втором экране. Карточка находки пока живёт
// на одном экране, поэтому лежит здесь.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/finds.dart';
import '../../../ds/ds.dart';

/// Оттиск: что выпало этой находке.
///
/// Считается один раз от имени и больше не меняется. Живость должна быть
/// однажды выпавшей, а дальше постоянной, иначе коллекция перестаёт
/// ощущаться своей (`ds/patterns.md`).
class FindStamp {
  const FindStamp({
    required this.ink,
    required this.form,
    required this.turn,
    required this.x,
    required this.textY,
  });

  final Color ink;
  final DsStampForm form;
  final double turn;

  /// Место оттиска — **долями квадрата фигурки**, а не пикселями
  /// и не долями карточки.
  ///
  /// Четыре захода, и каждый следующий чинит предыдущий:
  ///
  /// 1. В песочнице числа были абсолютные (x 68…96, y 108…132): там карточка
  ///    всегда 163.5×213, и пиксель равен доле. На телефоне ячейка шире —
  ///    на Galaxy S25 она 182, — и прибитые пиксели уехали вверх и влево.
  /// 2. Доли **карточки** это почти починили, но карточка тянется по имени:
  ///    у «Пегаса» она ниже, чем у «Белки с пистолетом», и одна и та же
  ///    доля попадала в разные места. Оттиск съезжал на имя.
  /// 3. Доли **фигурки** развязали оттиск с длиной имени: квадрат фигурки
  ///    равен ширине карточки, какой бы длины ни было название.
  /// 4. Но полоса всё ещё была общей на всех, и цифры ложились прямо
  ///    на городового. Теперь низ полосы считается **от самой фигурки**:
  ///    от края её непрозрачных пикселей, который приезжает из снапшота
  ///    (`figureBox`). У Улитки фигурка кончается высоко, у Крылатого
  ///    волка почти достаёт до низа — и оттиск у каждого встаёт по-своему.
  final double x;

  /// Куда попадает **середина цифр**, долями квадрата фигурки.
  ///
  /// Именно цифр, а не всего оттиска: у круглой формы рамка спокойно
  /// заходит на городового, а вот числа должны читаться, и для этого
  /// им нужен ровный светлый фон.
  final double textY;

  /// Оттиски для всего списка разом: соседи не должны совпасть.
  ///
  /// Сид берётся от **id городового**, а не от имени: имя автор правит
  /// в лаборатории, и опечатка, найденная через месяц, перекрасила бы
  /// человеку оттиск в уже собранном альбоме. Id не меняется.
  static List<FindStamp> forAll(List<({String id, double figureBottom})> who) {
    const inks = [S.inkPrimary, S.inkSecondary, S.inkTertiary, S.inkNeutral];
    const forms = DsStampForm.values;
    final out = <FindStamp>[];
    for (final item in who) {
      final rnd = math.Random(stableSeed(item.id));
      var ink = rnd.nextInt(inks.length);
      var form = rnd.nextInt(forms.length);
      // Сосед не повторяется ни формой, ни чернилом — берём следующие
      // по кругу, а не гоняем генератор до несовпадения.
      if (out.isNotEmpty) {
        if (inks[ink] == out.last.ink) ink = (ink + 1) % inks.length;
        if (forms[form] == out.last.form) form = (form + 1) % forms.length;
      }
      // Полоса для цифр: от низа фигурки до низа квадрата. Внизу оставляем
      // немного, чтобы цифры не упёрлись в имя, — потолок считает уже
      // карточка, ей известна её собственная ширина.
      final floor = item.figureBottom.clamp(0.0, 0.98);
      final room = math.max(0.0, 0.99 - floor);
      out.add(FindStamp(
        ink: inks[ink],
        form: forms[form],
        turn: (rnd.nextDouble() * 24 - 12) * math.pi / 180,
        // По горизонтали полоса прежняя, снятая с шести ячеек макета:
        // оттиск смещён от центра, морду фигурки не закрывает.
        x: (68 + rnd.nextDouble() * 28) / _figureSide,
        textY: floor + rnd.nextDouble() * room,
      ));
    }
    return out;
  }

  /// Макетная ячейка, от которой снята горизонтальная полоса:
  /// ширина карточки 163.5.
  static const _figureSide = 163.5;
}

/// Ячейка альбома: фигурка, оттиск поверх неё, имя на белом блоке.
class FindCard extends StatelessWidget {
  const FindCard({
    super.key,
    required this.name,
    required this.date,
    required this.stamp,
    required this.figure,
    required this.breathPhase,
    this.onTap,
  });

  /// Карточка-заглушка: `founded_object State=skeleton`.
  ///
  /// Повторяет геометрию настоящей — квадрат фигурки, полоса на месте
  /// имени, — а не рисует абстрактный прямоугольник: форма будущего
  /// содержимого видна до того, как оно пришло (`ds/screens/service.md`).
  /// Оттиска на ней нет: он ставится на находку, а находки ещё нет.
  const FindCard.skeleton({super.key})
      : name = '',
        date = '',
        stamp = null,
        figure = null,
        onTap = null,
        breathPhase = 0;

  final String name;
  final String date;

  /// `null` — карточка-заглушка.
  final FindStamp? stamp;

  /// Постер городового из снапшота. `null` у заглушки.
  final ImageProvider? figure;

  /// Открыть шторку находки.
  final VoidCallback? onTap;

  /// С какой точки цикла начинает дышать эта фигурка.
  final double breathPhase;

  bool get _isSkeleton => stamp == null;

  /// Белый блок занимает нижние 63.6 % карточки: фигурка стоит выше
  /// и торчит над ним.
  static const _cardTop = 0.364;

  @override
  Widget build(BuildContext context) {
    // Заглушка не отвечает на нажатие: нажимать нечего, находки ещё нет.
    // Просадка под пальцем у неотзывчивого блока обещает переход,
    // которого не случится.
    if (_isSkeleton) return _body(context);
    // Нажатие карточка отыгрывает просадкой, а не цветом: `DsTilt`.
    // Цвет в альбоме занят чернилами оттисков, и подсветка карточки
    // спорила бы с ними. Наклоняется вся ячейка вместе с оттиском:
    // он **на** находке, а не рядом.
    //
    // Тап отдан самому `DsTilt` с `minPress`: шторка открывалась в тот же
    // миг, что поднимался палец, и короткий тап уходил под неё раньше,
    // чем просадку можно было увидеть (автор, 11.09.2026: «никакой
    // реакции на тап»). Теперь просадка доигрывает `press-in` до конца.
    return DsTilt(
      sink: Motion.cardPressScale,
      minPress: Motion.pressIn,
      onTap: onTap,
      child: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    // Оттиск вылезает за карточку — обрезать нельзя, иначе он перестаёт
    // читаться как оттиск и становится картинкой внутри рамки.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: FractionallySizedBox(
            alignment: Alignment.bottomCenter,
            heightFactor: 1 - _cardTop,
            // Тень слушает нажатие: карточка вдавливается — тень
            // поджимается и уезжает под поднятый край.
            child: DsPressShadow(
              shadow: Shadows.md,
              builder: (context, shadow) => DecoratedBox(
                decoration: BoxDecoration(
                  color: S.surfaceDefault,
                  borderRadius: BorderRadius.circular(Radii.card),
                  boxShadow: shadow,
                ),
              ),
            ),
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: Space.s4),
            // Фигурка из снапшота. Квадрат от ширины карточки: высоту
            // ячейки задаёт содержимое, а не наоборот — ряд равняется
            // по самой высокой карточке.
            //
            // Плитки под фигуркой нет, она стоит прямо на белой карточке.
            AspectRatio(
              aspectRatio: 1,
              child: figure == null
                  ? _skeletonBox(Radii.full)
                  // Фигурки в альбоме **дышат**. Видео сюда не пускаем —
                  // двадцать играющих клипов дают рябь (`ds/motion.md`), —
                  // а дыхание стоит одного трансформа на карточку
                  // и делает сетку живой.
                  //
                  // Каждая со своей фазой: в один такт шесть фигурок
                  // читаются как один механизм. Фаза от того же вечного
                  // сида, что цвет оттиска, — значит не пляшет при
                  // перерисовке и закреплена за находкой.
                  : DsBreath(
                      phase: breathPhase,
                      child: Image(
                        image: figure!,
                        fit: BoxFit.contain,
                        // Постер в снапшоте квадратный и с альфой; при
                        // изменении масштаба сглаживание обязательно,
                        // иначе на телефоне у фигурки рвутся края.
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
            ),
            const SizedBox(height: Space.s4),
            // Имя занимает столько строк, сколько ему нужно — одну, две
            // или три. Ограничения сверху нет: обрезать имя городового
            // многоточием значит спрятать, кого именно нашли.
            Padding(
              padding:
                  const EdgeInsets.fromLTRB(Space.s12, 0, Space.s12, Space.s16),
              child: figure == null
                  // Полоса на месте имени — в одну строку, по высоте
                  // строки `label-sm`. Двух полос не рисуем: обещать
                  // длинное имя, когда оно может быть коротким, значит
                  // дёрнуть раскладку в момент прихода данных.
                  ? SizedBox(
                      height: T.labelSm.fontSize! * T.labelSm.height!,
                      child: _skeletonBox(Radii.sm),
                    )
                  : Text(name,
                      style:
                          T.labelSm.copyWith(color: InkMode.light.textDefault)),
            ),
          ],
        ),
        // Доли превращаются в пиксели здесь, от настоящего размера
        // фигурки. Фигурка квадратная и равна ширине карточки, поэтому
        // мерить надо ширину — и только её. Высота карточки в расчёт
        // не входит: она гуляет вместе с длиной имени.
        if (stamp != null)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                final side = box.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: stamp!.x * side,
                      // Из доли — в пиксели, и с поправкой на форму:
                      // ставим так, чтобы **середина цифр** попала
                      // в намеченную точку, а не верх рамки.
                      //
                      // Потолок считается здесь, а не в генераторе:
                      // только карточке известна её ширина, а значит
                      // и то, где начинается имя.
                      top: math.min(
                        Space.s4 +
                            stamp!.textY * side -
                            DsInkStamp.textCentre(stamp!.form),
                        // Имя начинается сразу под квадратом фигурки;
                        // цифрам оставляем над ним `space-4`.
                        Space.s4 +
                            side -
                            Space.s4 -
                            DsInkStamp.textCentre(stamp!.form),
                      ),
                      child: Transform.rotate(
                        angle: stamp!.turn,
                        child: DsInkStamp(
                            date: date, form: stamp!.form, ink: stamp!.ink),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  /// Серое поле заглушки. Заливка `surface-subtle` — тот же серый, на
  /// котором лежит альбом; на белой карточке он читается, но не спорит
  /// с настоящим содержимым соседей.
  static Widget _skeletonBox(double radius) => DecoratedBox(
        decoration: BoxDecoration(
          color: S.surfaceSubtle,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}
