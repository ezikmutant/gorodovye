// Отладочный переключатель наборов находок.
//
// Зачем. Альбом рисует четыре разных вида — пустой до первой находки,
// «фильтр ничего не нашёл», одну карточку и полную сетку. Судить их надо
// на телефоне пальцем, а не по скриншоту: макетный набор подобран красиво,
// и дефект видно только на настоящих данных. Пересобирать приложение
// ради каждого вида — терять полчаса на состояние.
//
// Почему не панель со списком. Панель заняла бы место и сдвинула бы
// раскладку ровно в тот момент, когда её и оценивают. Долгий тап по
// счётчику переключает на следующий набор, имя набора показывается
// на месте счётчика полторы секунды и уходит. Ни одного лишнего пикселя.
//
// **В обычную сборку не попадает.** Ветка живёт под `kStand`, константой
// из `--dart-define=stand=true`; без флага она `false`, и компилятор
// выбрасывает её целиком.
//
//     flutter run --release --dart-define=stand=true

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/app_data.dart';
import '../data/finds.dart';
import '../ds/ds.dart';

class StandSwitch extends StatefulWidget {
  const StandSwitch({super.key, required this.data, required this.child});

  final AppData data;

  /// Что показывать обычно — счётчик альбома.
  final Widget child;

  @override
  State<StandSwitch> createState() => _StandSwitchState();
}

class _StandSwitchState extends State<StandSwitch> {
  Timer? _hide;
  bool _showing = false;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _next() {
    final all = FindsScenario.values;
    final next = all[(all.indexOf(widget.data.scenario) + 1) % all.length];
    widget.data.onScenario(next);
    setState(() => _showing = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!kStand) return widget.child;
    return GestureDetector(
      // `opaque` — счётчик это текст, и без него долгий тап ловился бы
      // только по самим буквам.
      behavior: HitTestBehavior.opaque,
      onLongPress: _next,
      child: _showing
          ? Text('стенд: ${widget.data.scenario.title}',
              style: T.bodySm.copyWith(color: S.textAccent))
          : widget.child,
    );
  }
}
