// Календарь выбора диапазона.
//
// В Figma его нет и не будет: «календарик можно рисовать сразу в коде»
// (09.09.2026). Ориентир — выбор даты в телеграме: месяц сеткой, диапазон
// сплошной полосой, концы кружками. Взято оттуда именно устройство, а не
// оформление: краски, шрифты и радиусы наши.

import 'package:flutter/widgets.dart';

import '../tokens/primitives.dart';
import '../tokens/semantics.dart';
import '../tokens/typography.dart';
import 'foundation.dart';

/// Выбранный отрезок дат.
///
/// [to] пуст, пока выбран только один край: это законное состояние, а не
/// недоделка. Человек ткнул в один день и ещё не решил, до какого.
@immutable
class DsDateRange {
  const DsDateRange(this.from, [this.to]);

  final DateTime from;
  final DateTime? to;

  /// Отрезок из одного дня — тоже отрезок.
  DateTime get last => to ?? from;

  bool contains(DateTime day) => !day.isBefore(from) && !day.isAfter(last);

  @override
  bool operator ==(Object other) =>
      other is DsDateRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// Месяц сеткой с выбором диапазона.
///
/// Компонент **без памяти**: и показанный месяц, и выбранный отрезок приходят
/// снаружи, как у [DsChip] с его `selected`. Логика «первый тап — начало,
/// второй — конец» при этом живёт здесь: она про календарь, а не про экран,
/// и повторять её на каждом месте вызова означало бы разъехаться.
class DsCalendar extends StatelessWidget {
  const DsCalendar({
    super.key,
    required this.month,
    required this.marked,
    this.range,
    this.onRangeChanged,
    this.onMonthChanged,
    this.last,
  });

  /// Какой месяц показан. День значения не имеет.
  final DateTime month;

  /// Дни, когда что-то нашли. Точка под числом.
  final Set<DateTime> marked;

  final DsDateRange? range;

  /// Отдаёт `null`, когда выбор сняли: отдельной кнопки сброса нет,
  /// её работу делает повторный тап.
  final ValueChanged<DsDateRange?>? onRangeChanged;
  final ValueChanged<DateTime>? onMonthChanged;

  /// Последний доступный день, обычно сегодня. Дальше выбирать нечего:
  /// в будущем находок не бывает, и открытые дни там обещали бы обратное.
  final DateTime? last;

  /// Понедельник первый: календарь русский, и неделя начинается с него.
  static const _week = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  /// Родительный падеж: заголовок читается как «Сентябрь 2026», но месяц
  /// в подписи дня — «12 сентября». Здесь нужен первый.
  static const _months = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];

  static DateTime day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Что станет с отрезком, если ткнуть в [d].
  ///
  /// **Повторный тап по краю отжимает выбор.** Отдельной кнопки «Сбросить»
  /// нет и не нужно: снять выбор тем же движением, каким его поставили, —
  /// то же правило, что у чипа, который снимается повторным тапом.
  ///
  /// Тап по чужому дню при закрытом отрезке начинает новый, а не растягивает
  /// старый: иначе из выбранной недели невозможно выйти.
  DsDateRange? _next(DateTime d) {
    final r = range;
    if (r == null) return DsDateRange(d);
    if (d == r.from || d == r.to) return null;
    if (r.to != null) return DsDateRange(d);
    if (d.isBefore(r.from)) return DsDateRange(d, r.from);
    return DsDateRange(r.from, d);
  }

  bool _blocked(DateTime d) => last != null && d.isAfter(day(last!));

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    // `weekday` считает понедельник единицей, значит пустых клеток перед
    // первым числом ровно столько, сколько дней недели до него.
    final lead = first.weekday - 1;
    final cells = lead + days;
    final rows = (cells / 7).ceil();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(),
        const SizedBox(height: Space.s8),
        Row(
          children: [
            for (final w in _week)
              Expanded(
                child: Center(
                  child: Text(w,
                      style:
                          T.labelXs.copyWith(color: InkMode.light.textMuted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: Space.s4),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: () {
                    final n = row * 7 + col - lead + 1;
                    if (n < 1 || n > days) {
                      return const SizedBox(height: Sizes.touchMin);
                    }
                    return _cell(DateTime(month.year, month.month, n));
                  }(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _header() => Row(
        children: [
          _arrow(back: true),
          Expanded(
            child: Center(
              child: Text('${_months[month.month - 1]} ${month.year}',
                  style:
                      T.headingLg.copyWith(color: InkMode.light.textDefault)),
            ),
          ),
          _arrow(back: false),
        ],
      );

  /// Стрелка перелистывания. Глиф один и тот же, «назад» — его отражение:
  /// зеркалить шеврон принято и в вебе, и в обеих мобильных системах,
  /// а второй файл ради этого в наборе не нужен.
  Widget _arrow({required bool back}) {
    final blocked = onMonthChanged == null ||
        (!back &&
            last != null &&
            DateTime(month.year, month.month + 1)
                .isAfter(DateTime(last!.year, last!.month)));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: blocked
          ? null
          : () => onMonthChanged!(
              DateTime(month.year, month.month + (back ? -1 : 1))),
      child: SizedBox(
        width: Sizes.touchMin,
        height: Sizes.touchMin,
        child: Center(
          child: Transform.scale(
            scaleX: back ? -1 : 1,
            child: DsIcon(
              DsIconName.chevronRight,
              color: blocked
                  ? InkMode.disabled.textDefault
                  : InkMode.light.textDefault,
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(DateTime d) {
    final r = range;
    final blocked = _blocked(d);
    final inside = r != null && r.contains(d);
    final edge = r != null && (d == r.from || d == r.to);
    // Одиночный день — кружок, а не обрубок полосы: пока второй край
    // не выбран, полосе не от чего до чего идти.
    final alone = r != null && r.to == null && d == r.from;

    final ink = blocked
        ? InkMode.disabled.textDefault
        : edge
            ? InkMode.onDark.textDefault
            : InkMode.light.textDefault;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: blocked || onRangeChanged == null
          ? null
          : () => onRangeChanged!(_next(d)),
      child: SizedBox(
        height: Sizes.touchMin,
        child: Stack(
          children: [
            // Полоса отрезка тянется во всю ширину клетки — соседние дни
            // смыкаются в сплошную ленту. Скругление только по концам.
            if (inside && !alone)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: S.surfaceSubtle,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(d == r.from ? Radii.full : 0),
                        right: Radius.circular(d == r.to ? Radii.full : 0),
                      ),
                    ),
                  ),
                ),
              ),
            Center(
              child: SizedBox(
                width: Sizes.touchMin - Space.s8,
                height: Sizes.touchMin - Space.s8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color:
                        edge ? S.surfaceActionPrimary : const Color(0x00000000),
                    shape: BoxShape.circle,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text('${d.day}', style: T.bodySm.copyWith(color: ink)),
                      // Точка сбора живёт под числом, а не подменяет его:
                      // календарь показывает даты, а отметка — добавка
                      // к дате, а не другая сущность.
                      if (marked.contains(d))
                        Positioned(
                          bottom: Space.s4,
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: edge ? S.textOnAction : S.iconAccent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
