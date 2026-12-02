// Выпадающая панель фильтров. Figma `MapFilters` (`474:5189`).
//
// Имя историческое: панель завелась на карте, а в макете фильтров альбома
// (`716:5669`) стоит **тот же инстанс** — меняется только содержимое групп.
// Отсюда и требование автора: «поведение коллекций аналогично карте, чтоб
// компонент был один» (09.09.2026). Поэтому панель здесь, в базе, а не
// собирается заново на каждом экране.

import 'package:flutter/widgets.dart';

import '../tokens/motion.dart';
import '../tokens/primitives.dart';
import '../tokens/semantics.dart';
import '../tokens/shadows.dart';
import '../tokens/typography.dart';
import 'elements.dart';
import 'foundation.dart';

/// Группа панели. Их две, и форма кодирует тип выбора: строка с галочкой
/// читается как «один из», чип — как «сколько угодно». Объяснять это текстом
/// не нужно, если форма уже показывает правило.
sealed class DsFilterGroup {
  const DsFilterGroup({required this.title});

  /// Заголовок группы: называет, что она настраивает.
  final String title;
}

/// Один из. Строки с галочкой: «Показывать» на карте, «Сортировка» в альбоме.
class DsFilterChoice extends DsFilterGroup {
  const DsFilterChoice({
    required super.title,
    required this.options,
    required this.selected,
    this.counts,
    this.onPick,
  });

  final List<String> options;
  final String selected;

  /// Число у строки: «Все 15». Есть на карте, нет у сортировки альбома.
  final Map<String, int>? counts;
  final ValueChanged<String>? onPick;
}

/// Чипы с переносом и кнопкой сброса при выборе двух или более чипов.
class DsFilterChips extends DsFilterGroup {
  const DsFilterChips({
    required super.title,
    required this.options,
    required this.selected,
    this.onToggle,
    this.onClear,
  });

  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String>? onToggle;
  final VoidCallback? onClear;
}

/// Панель целиком. Группы разделены линией; пустых групп не бывает —
/// не по чему фильтровать, значит группу не передают вовсе.
class DsFilterPanel extends StatelessWidget {
  const DsFilterPanel({super.key, required this.groups});

  final List<DsFilterGroup> groups;

  /// Снято с узла: 240 в ширину, `radius-base`, `shadow-lg`, поля по 8
  /// сверху и снизу.
  static const width = 240.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: Space.s8),
      decoration: BoxDecoration(
        color: S.surfaceDefault,
        borderRadius: BorderRadius.circular(Radii.base),
        boxShadow: Shadows.lg,
      ),
      child: Column(
        // Панель обжимает содержимое: в макете она 346 при потолке 420
        // со скроллом, а не во всю высоту слоя.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const _Rule(),
            _heading(groups[i].title),
            switch (groups[i]) {
              final DsFilterChoice g => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in g.options)
                      DsFilterRow(
                        label: option,
                        selected: g.selected == option,
                        count: g.counts?[option],
                        onTap:
                            g.onPick == null ? null : () => g.onPick!(option),
                      ),
                  ],
                ),
              final DsFilterChips g => _Chips(group: g),
            },
          ],
        ],
      ),
    );
  }

  /// В макете (`474:5190`) это `DS/Label/xs` цветом `text-muted`: заголовок
  /// называет группу и не спорит по весу со строками выбора.
  static Widget _heading(String text) => Padding(
        padding:
            const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s4),
        child: Text(text,
            style: T.labelXs.copyWith(color: InkMode.light.textMuted)),
      );
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: S.borderDefault)),
          ),
          child: SizedBox(width: double.infinity),
        ),
      );
}

class _Chips extends StatefulWidget {
  const _Chips({required this.group});

  final DsFilterChips group;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> with SingleTickerProviderStateMixin {
  /// Сброс держим на своём контроллере, а не на неявной анимации: пока он
  /// уезжает, виджет обязан оставаться в списке, иначе `Wrap` выкинет его
  /// мгновенно и чипы всё равно прыгнут.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.popIn,
    reverseDuration: Motion.popOut,
    value: _needed ? 1 : 0,
  );

  /// Кривая живёт здесь, а не внутри `DsPop`: контроллер один и на монтаж,
  /// и на вид, иначе два таймера расходятся и появление рвётся.
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Motion.easeOutBack,
    reverseCurve: Motion.easeOut,
  );

  bool get _needed => widget.group.selected.length >= 2;

  @override
  void didUpdateWidget(_Chips old) {
    super.didUpdateWidget(old);
    if (_needed) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Сброс. Встаёт **первым** в ряду: место у него постоянное, и его не надо
  /// искать глазами в конце — а конец ещё и переезжает при переносе строк.
  Widget _reset() => DsPop.driven(
        animation: _t,
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.group.onClear,
          child: Container(
            width: Space.s32,
            height: Space.s32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: S.borderDefault),
            ),
            child: DsIcon(DsIconName.x, color: InkMode.light.textMuted),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s16, Space.s8),
      // Перестраиваем сам список, а не одного ребёнка в нём. `Wrap` ставит
      // зазор между детьми независимо от их ширины, поэтому «пустой» крестик
      // — `SizedBox.shrink` на месте — всё равно отодвигал первый чип от края
      // на восемь пикселей. Ушедший должен исчезнуть из списка, а не сжаться.
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Wrap(
          spacing: Space.s8,
          runSpacing: Space.s8,
          // Круг сброса ниже чипа: 32 против 37. Ряд равняем по середине,
          // иначе он повиснет на верхней кромке.
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // В списке, пока не доехал до нуля: выкинутый на полпути крестик
            // увёл бы чипы скачком.
            if (_c.value != 0) _reset(),
            for (final option in g.options)
              DsChip(
                label: option,
                selected: g.selected.contains(option),
                onTap: g.onToggle == null ? null : () => g.onToggle!(option),
              ),
          ],
        ),
      ),
    );
  }
}

/// Выпадающее: панель фильтров, календарь.
///
/// Разворачивается от того угла, из которого выпало, и туда же сворачивается.
/// Точка роста — не украшение: она показывает, чьё это выпадающее. Панель,
/// возникшая кадром, читается как подмена экрана, а не как раскрытие —
/// глаз не успевает связать её с кнопкой и начинает искать, что изменилось.
///
/// **Ничего не появляется резко** — общее правило, сказано 09.09.2026.
///
/// Закрытое не занимает места и не ловит палец: пока идёт сворачивание,
/// оно ещё в дереве, а доехав до нуля — исчезает.
class DsPopover extends StatefulWidget {
  const DsPopover({
    super.key,
    required this.open,
    required this.child,
    this.from = Alignment.topRight,
  });

  final bool open;

  /// Угол, из которого разворачивается. У панели под кнопкой справа это
  /// правый верхний.
  final Alignment from;

  final Widget child;

  @override
  State<DsPopover> createState() => _DsPopoverState();
}

class _DsPopoverState extends State<DsPopover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.panelIn,
    reverseDuration: Motion.panelOut,
    value: widget.open ? 1 : 0,
  );

  /// Закрытие проигрывает ту же кривую заново, а не её же задом наперёд —
  /// то же правило, что у спойлера и у плашки сбоя.
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Motion.easeOut,
    reverseCurve: FlippedCurve(Motion.easeOut),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Системное «уменьшить движение»: раскрытие остаётся, движение уходит.
    final stilled = Motion.stilled(context);
    _c.duration = stilled ? Duration.zero : Motion.panelIn;
    _c.reverseDuration = stilled ? Duration.zero : Motion.panelOut;
  }

  @override
  void didUpdateWidget(DsPopover old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) {
      widget.open ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _t,
        builder: (context, child) {
          final t = _t.value;
          if (t == 0) return const SizedBox.shrink();
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: Motion.panelFrom + (1 - Motion.panelFrom) * t,
              alignment: widget.from,
              child: child,
            ),
          );
        },
        child: widget.child,
      );
}
