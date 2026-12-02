// Секция Foundation каталога: Button, IconButton, Input, Badge, Navbar,
// StatusBar, Handle. Плюс Icon-заглушка.
//
// Матрицы вариантов повторяют Figma один в один. Прибитых значений нет:
// всё через токены (`ds/CONTRACT.md`, главное правило).

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../ink_mode.dart';
import '../tokens/motion.dart';
import '../tokens/primitives.dart';
import '../tokens/semantics.dart';
import '../tokens/shadows.dart';
import '../tokens/typography.dart';
import 'icon_names.dart';
import 'icon_paths.dart';
import '../tokens/typograph.dart';

export 'icon_names.dart';

/// Состояние управляющего элемента.
///
/// Figma называет первое `default`; в Dart это ключевое слово, поэтому здесь
/// [normal]. Остальные имена совпадают.
enum DsState { normal, pressed, disabled }

enum DsButtonType { primary, secondary, ghost }

enum DsButtonSize { lg, md, sm }

/// Геометрия размеров — снята с Figma по узлам `29:4` / `328:2084` / `77:16`.
extension on DsButtonSize {
  double get height => switch (this) {
        DsButtonSize.lg => 56,
        DsButtonSize.md => 48,
        DsButtonSize.sm => Sizes.touchMin,
      };

  double get padH => switch (this) {
        DsButtonSize.lg => Space.s24,
        DsButtonSize.md => Space.s20,
        DsButtonSize.sm => Space.s16,
      };

  TextStyle get labelStyle => switch (this) {
        DsButtonSize.lg => T.labelLg,
        DsButtonSize.md => T.labelSm,
        DsButtonSize.sm => T.labelSm,
      };
}

/// Заливка от точки нажатия.
///
/// Нажатое состояние приходит не вспышкой по всей кнопке, а пятном, которое
/// расходится из-под пальца и накрывает кнопку целиком. Пятно доходит до
/// дальнего угла, поэтому у края оно идёт быстрее — и это правильно:
/// расстояние, а не время, говорит, откуда началось.
///
/// **Край жёсткий, рост равномерный.** Первая сборка читалась не пятном,
/// а резкой протиркой поперёк кнопки — но виновата была кривая, а не край:
/// `ease-out` здесь почти экспонента и проходит четыре пятых пути за первую
/// пятую времени. Размытую кайму пробовали и отказались: край границы
/// оставлен чётким, а читаемость дало равномерное движение и 280 мс.
///
/// Собрано двумя слоями одного и того же содержимого: нижний нарисован
/// в покое, верхний — в нажатом виде и обрезан кругом. Подпись из-за этого
/// не мигает: она белая ровно там, где под ней уже терракота, а не по всей
/// кнопке сразу. Тот же приём держит подписи навбара внутри пилюли.
///
/// Отпускание — гашение на месте. Круг не втягивается обратно в палец:
/// обратный ход привлекал бы внимание к отпусканию, а внимание тут не нужно.
class DsPressWash extends StatefulWidget {
  const DsPressWash({
    super.key,
    required this.pressed,
    required this.origin,
    required this.resting,
    required this.washed,
    required this.borderRadius,
  });

  final bool pressed;

  /// Точка касания в координатах кнопки. `null` — из центра: так рисуются
  /// витринные ячейки с `forceState`, где пальца не было вовсе.
  final Offset? origin;

  /// Один и тот же ребёнок в двух видах: в покое и под пальцем.
  final Widget resting;
  final Widget washed;

  final BorderRadius borderRadius;

  @override
  State<DsPressWash> createState() => _DsPressWashState();
}

class _DsPressWashState extends State<DsPressWash>
    with TickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: Motion.washIn,
    value: widget.pressed ? 1 : 0,
  );

  /// Гашение отдельным контроллером, а не обратным ходом того же: пятно
  /// продолжает расходиться, пока гаснет.
  late final AnimationController _out =
      AnimationController(vsync: this, duration: Motion.washFade);

  @override
  void didUpdateWidget(DsPressWash old) {
    super.didUpdateWidget(old);
    if (widget.pressed == old.pressed) return;
    if (widget.pressed) {
      _out.value = 0;
      _grow.forward(from: 0);
    } else {
      // Пятно доводит путь до конца и гаснет медленнее, чем добегает:
      // видно, как цвет разлился по всей кнопке, и только потом отступил.
      // Раньше рост здесь просто останавливался, и короткий тап оставлял
      // кляксу на четверть кнопки — «нажал, убрал».
      _grow.animateTo(1, duration: Motion.washFinish, curve: Motion.easeOut);
      _out.forward(from: 0).then((_) {
        // Сброс только если за время гашения не нажали снова.
        if (mounted && !widget.pressed) _grow.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Stack(
        children: [
          widget.resting,
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_grow, _out]),
              builder: (context, child) {
                final t = Motion.washGrowth.transform(_grow.value);
                final opacity = 1 - Motion.washFading.transform(_out.value);
                if (t == 0 || opacity == 0) return const SizedBox.shrink();
                return ClipPath(
                  clipper: _WashClipper(origin: widget.origin, t: t),
                  child: Opacity(opacity: opacity, child: child),
                );
              },
              child: widget.washed,
            ),
          ),
        ],
      ),
    );
  }
}

class _WashClipper extends CustomClipper<Path> {
  const _WashClipper({required this.origin, required this.t});

  final Offset? origin;
  final double t;

  @override
  Path getClip(Size size) {
    final o = origin ?? size.center(Offset.zero);
    // До самого дальнего угла: пятно обязано накрыть кнопку целиком,
    // из какого бы места его ни начали.
    final dx = math.max(o.dx, size.width - o.dx);
    final dy = math.max(o.dy, size.height - o.dy);
    return Path()
      ..addOval(
          Rect.fromCircle(center: o, radius: math.sqrt(dx * dx + dy * dy) * t));
  }

  @override
  bool shouldReclip(_WashClipper old) => old.t != t || old.origin != origin;
}

/// Где палец и насколько глубоко вдавлен предмет. Наружу — для того,
/// кто рисует под ним тень: без её ответа наклон читается как «висит».
@immutable
class DsTiltPress {
  const DsTiltPress(this.lean, this.depth);

  /// Палец относительно центра, −0.5…0.5 по каждой оси.
  final Offset lean;

  /// 0 — предмет лежит, 1 — прижат пальцем.
  final double depth;
}

class _TiltScope extends InheritedWidget {
  const _TiltScope({required this.press, required super.child});

  final ValueListenable<DsTiltPress> press;

  @override
  bool updateShouldNotify(_TiltScope old) => press != old.press;
}

/// Тень, которая отвечает на нажатие: палец давит — предмет идёт
/// к поверхности, тень поджимается и уходит под поднятый край.
///
/// Вне [DsTilt] рисует покой, то есть [shadow] как есть: класть её
/// в общие раскладки безопасно.
class DsPressShadow extends StatelessWidget {
  const DsPressShadow({super.key, required this.shadow, required this.builder});

  /// Тень в покое. Под пальцем считается из неё, а не задаётся отдельно:
  /// у предмета одна тень, у нажатия — только её состояние.
  final List<BoxShadow> shadow;

  final Widget Function(BuildContext context, List<BoxShadow> shadow) builder;

  @override
  Widget build(BuildContext context) {
    final press =
        context.dependOnInheritedWidgetOfExactType<_TiltScope>()?.press;
    if (press == null) return builder(context, shadow);
    return ValueListenableBuilder<DsTiltPress>(
      valueListenable: press,
      builder: (context, p, _) => builder(
        context,
        Shadows.press(shadow, depth: p.depth, lean: p.lean),
      ),
    );
  }
}

/// Нажатие карточки, лежащей на поверхности. Начато как порт `Tilt`
/// из motion-primitives (Basic Tilt Card) и от образца отошло.
///
/// Карточка не меняет цвет, а проседает: точка касания переводится в долю
/// от центра (−0.5…+0.5), вся карточка уходит вниз на общую просадку
/// [Motion.pressScale], а нажатый угол — ещё на [Motion.tiltDegrees]
/// глубже соседних. Перспектива 1000 пикселей — как в образце.
///
/// **Чем отличается от образца.** У Basic Tilt Card поворот живёт один,
/// и карточка качается вокруг центра: угол под пальцем вниз,
/// противоположный вверх. Так ведёт себя предмет, подвешенный в воздухе, —
/// а рядом с кнопкой, которая просто вжимается, это спорит: предметы одной
/// поверхности не могут вести себя по-разному. Сказано 09.09.2026:
/// «как будто они висят в воздухе, а кнопка — лежит».
///
/// Поэтому поворот оставлен как есть, но к нему добавлена общая просадка,
/// и она перевешивает подъём: ниже плоскости покоя уходят **оба** края,
/// просто под пальцем — вдвое с лишним глубже. Плюс тень отвечает на
/// нажатие ([DsPressShadow]): без неё наклон одинаково читается и как
/// «нажали сюда», и как «приподняли оттуда», и «висит» возвращается.
///
/// Палец ловится [Listener], а не жестом: `Listener` не участвует в арене
/// жестов и не отнимает тап у того, на чём лежит. Карточку по-прежнему можно
/// нажать, наклон живёт поверх.
///
/// Возврат — пружиной, от текущего положения и с текущей скоростью: палец
/// можно вести, наклон следует за ним без рывков. Пружин две: наклон идёт
/// упругой из образца ([Motion.tiltSpring]), просадка — критической
/// ([Motion.tiltSinkSpring]), чтобы карточка не отпрыгивала от стола.
class DsTilt extends StatefulWidget {
  const DsTilt({
    super.key,
    required this.child,
    this.degrees = Motion.tiltDegrees,
    this.sink = Motion.pressScale,
    this.onTap,
    this.minPress = Duration.zero,
  });

  final Widget child;

  /// Тап по предмету. Отдан сюда, а не `GestureDetector` снаружи, чтобы
  /// тап знал, когда палец коснулся, и мог дождаться [minPress].
  final VoidCallback? onTap;

  /// Сколько просадка держится при самом коротком тапе.
  ///
  /// Короткий тап короче самой просадки. Если по нему сразу что-то
  /// открывается — шторка, экран, — нажатие уходит под новый слой, так
  /// и не став видимым: глазами «никакой реакции на палец» (автор,
  /// 10.09 и 11.09.2026, карточка альбома). Здесь просадка доигрывает
  /// до конца, и только потом срабатывает [onTap].
  final Duration minPress;

  /// Во сколько раз предмет ужимается, прижатый до дна.
  ///
  /// По умолчанию — общая просадка системы, как у кнопки и чипа.
  /// Карточка альбома берёт глубже (`Motion.cardPressScale`): её жмут
  /// пальцем посередине, и палец закрывает ровно ту часть, что проседает
  /// сильнее всего. Видны только края, а при общей просадке они сдвигаются
  /// на пару точек — глазами это «не реагирует» (автор, 10.09.2026).
  final double sink;

  /// Наибольший угол по каждой оси.
  final double degrees;

  @override
  State<DsTilt> createState() => _DsTiltState();
}

class _DsTiltState extends State<DsTilt>
    with TickerProviderStateMixin
    implements ValueListenable<DsTiltPress> {
  // Три оси на **одних часах**, а не три `AnimationController`.
  //
  // Живой палец на стекле шлёт движение каждый кадр, даже неподвижный.
  // Контроллер на каждое движение перезапускал пружину, а перезапуск
  // обнуляет его часы: первый кадр новой пружины — её начало, и значение
  // не сдвигается. Движения шли чаще кадров, и карточка стояла, пока палец
  // лежал на ней, — просадка проигрывалась только после отпускания, уже под
  // шторкой. Три дня «никакой реакции на тап» (автор, 09–11.09.2026);
  // тесты и тапы через adb её не видели — у них движений нет. Замер на
  // Galaxy S25 Ultra 11.09.2026: удержание 400 мс без движений просаживало
  // край на 18 точек, с движениями — ни на одну.
  //
  // Здесь часы идут, пока хоть одна ось в пути, и новая цель только
  // заводит пружину из текущего положения на текущем времени. Та же цель
  // пружину не трогает вовсе.
  late final Ticker _clock = createTicker(_tick);
  double _now = 0;

  final _TiltAxis _x = _TiltAxis(Motion.tiltSpring);
  final _TiltAxis _y = _TiltAxis(Motion.tiltSpring);

  /// Просадка: 0 лежит, 1 прижата. Отдельно от наклона, потому что живёт
  /// по другой пружине — наклону упругость идёт, просадке нет.
  final _TiltAxis _down = _TiltAxis(Motion.tiltSinkSpring);

  /// Кадр движения — для тех, кто рисует: карточка и тень под ней.
  final ValueNotifier<int> _all = ValueNotifier(0);

  // Состояние наружу — тени под карточкой. Значение считаем на месте:
  // хранить копию значит держать её в согласии с тремя осями.
  @override
  DsTiltPress get value =>
      DsTiltPress(Offset(_x.value, _y.value), _down.value.clamp(0.0, 1.0));

  @override
  void addListener(VoidCallback listener) => _all.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _all.removeListener(listener);

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    // Без короткого замыкания: каждая ось обязана сделать свой шаг.
    final moving = _x.step(_now) | _y.step(_now) | _down.step(_now);
    _all.value++;
    if (!moving) _clock.stop();
  }

  /// Часы стоят, пока всё в покое. Пошли заново — время снова с нуля,
  /// и пружины, заведённые сейчас, заводятся на этом нуле.
  void _wake() {
    if (_clock.isActive) return;
    _now = 0;
    _clock.start();
  }

  void _follow(Offset local) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    _wake();
    _x.aim(local.dx / size.width - 0.5, _now);
    _y.aim(local.dy / size.height - 0.5, _now);
    _down.aim(1, _now);
  }

  void _release() {
    _wake();
    _x.aim(0, _now);
    _y.aim(0, _now);
    _down.aim(0, _now);
  }

  /// Часы короткого тапа: идут от касания ровно [DsTilt.minPress].
  /// На кадрах, а не на `DateTime`: их двигает и подменённое время тестов,
  /// и отпускание с тапом ждут одно и то же.
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: widget.minPress)
        ..addStatusListener((status) {
          if (status != AnimationStatus.completed) return;
          if (_releaseAfterHold) {
            _releaseAfterHold = false;
            _release();
          }
          final taps = List.of(_tapsAfterHold);
          _tapsAfterHold.clear();
          for (final tap in taps) {
            tap();
          }
        });

  bool _releaseAfterHold = false;
  final _tapsAfterHold = <VoidCallback>[];

  void _lift() {
    if (_hold.isAnimating) {
      _releaseAfterHold = true;
    } else {
      _release();
    }
  }

  void _tap() {
    final onTap = widget.onTap;
    if (onTap == null) return;
    if (_hold.isAnimating) {
      _tapsAfterHold.add(onTap);
    } else {
      onTap();
    }
  }

  @override
  void dispose() {
    _hold.dispose();
    _clock.dispose();
    _all.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tilt = Listener(
      // Непрозрачный для хит-теста: по умолчанию `Listener` ждёт попадания
      // в ребёнка, а пустое место карточки хит-тест не проходит — палец
      // в углу не доходил вовсе. Дети события всё равно получают: `opaque`
      // добавляет слушателя к результату, а не отбирает у них.
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        // Новое касание отменяет отложенное отпускание прошлого: палец
        // снова на предмете. Отложенный тап остаётся — он уже случился.
        _releaseAfterHold = false;
        if (widget.minPress > Duration.zero) _hold.forward(from: 0);
        _follow(e.localPosition);
      },
      onPointerMove: (e) => _follow(e.localPosition),
      onPointerUp: (_) => _lift(),
      onPointerCancel: (_) => _release(),
      child: AnimatedBuilder(
        animation: _all,
        builder: (context, child) {
          final rad = widget.degrees * 2 * math.pi / 180;
          // Просадка — общая для всей системы: та же, что у кнопки и чипа.
          // Карточка обязана нажиматься как всё остальное, иначе рядом
          // с лежащей кнопкой она читается как парящая.
          final sink = 1 - (1 - widget.sink) * value.depth;
          return Transform(
            alignment: Alignment.center,
            // Знаки обратны образцу, и это не описка: у CSS перспектива
            // записана как −1/d, у Flutter принято +1/d — ось z смотрит
            // в разные стороны, и один и тот же угол даёт зеркальный
            // наклон. В таком виде нажатый угол уходит от глаза.
            //
            // Поворот один, а смысл ему задаёт просадка. Сам по себе он
            // качает карточку вокруг центра: угол под пальцем вниз,
            // противоположный вверх — так ведёт себя подвешенный предмет.
            // Общая просадка опускает оба края ниже плоскости покоя, и
            // остаётся только разница между ними: под пальцем глубже.
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateX(_y.value * rad)
              ..rotateY(-_x.value * rad)
              ..multiply(Matrix4.diagonal3Values(sink, sink, 1)),
            child: child,
          );
        },
        child: _TiltScope(press: this, child: widget.child),
      ),
    );
    // Тап — снаружи `Listener`: тот в арене жестов не участвует и тап
    // не отнимает, просадка и тап уживаются.
    return widget.onTap == null
        ? tilt
        : GestureDetector(onTap: _tap, child: tilt);
  }
}

/// Одна ось нажатия: положение, скорость и пружина к цели.
///
/// Время даёт [_DsTiltState] — общее на три оси и не обнуляемое новой
/// целью; почему это важно, написано там.
class _TiltAxis {
  _TiltAxis(this.spring);

  final SpringDescription spring;
  double value = 0;
  double velocity = 0;
  double target = 0;

  SpringSimulation? _run;
  double _from = 0;

  /// Новая цель. Та же, что была, — ничего: пружина уже туда идёт,
  /// и перезапуск только сбил бы её.
  void aim(double to, double now) {
    if (to == target) return;
    target = to;
    _run = SpringSimulation(spring, value, to, velocity);
    _from = now;
  }

  /// Шаг к моменту [now]. `false` — ось пришла и стоит.
  bool step(double now) {
    final run = _run;
    if (run == null) return false;
    final t = now - _from;
    if (run.isDone(t)) {
      value = target;
      velocity = 0;
      _run = null;
      return false;
    }
    value = run.x(t);
    velocity = run.dx(t);
    return true;
  }
}

/// Дыхание: предмет живёт, пока ждёт своё содержимое.
///
/// Стоит на месте фигурки, **у которой нет клипа**. Пока клип заводится,
/// дыхания нет: там стоит его точный первый кадр, неподвижно, иначе в момент
/// подмены фигурка дёргалась (бесшовный старт, автор 11.09.2026). Мёртвый
/// серый круг вместо фигурки сообщает о поломке; дышащий сообщает, что тут
/// вообще-то живое, просто показано неподвижно.
///
/// **Единственное бесконечное движение в системе,** и обходиться с ним
/// надо иначе, чем с остальными. Всё прочее запускается действием
/// и кончается — у этого конца нет, поэтому нет и момента, когда оно
/// перестанет мешать. Отсюда два выключателя, а не один:
///
/// - системное «уменьшить движение» ([Motion.stilled]). Это обязательство,
///   а не любезность: бесконечная пульсация первой мешает тем, у кого
///   от движения кружится голова, и уходить она должна совсем, а не
///   становиться помягче;
/// - [play] от того, кто показывает, — чтобы не дышать в закрытой шторке
///   и не тратить кадры за пределами экрана.
///
/// Масштаб, а не прозрачность: мигание читается как поломка, рост и спад —
/// как жизнь.
class DsBreath extends StatefulWidget {
  const DsBreath({
    super.key,
    required this.child,
    this.play = true,
    this.phase = 0,
  });

  final Widget child;

  /// Сдвиг по фазе, доля цикла от 0 до 1.
  ///
  /// Нужен там, где дышат несколько фигурок разом: в альбоме их шесть
  /// на экране, и в один такт они читаются как один механизм, а не как
  /// шесть живых существ. Сдвиг разводит их по времени.
  ///
  /// Берётся от находки — тем же вечным сидом, что цвет оттиска, — и
  /// поэтому не пляшет при перерисовке.
  final double phase;

  /// Дышать ли сейчас. Выключенное дыхание — это покой, а не застывший
  /// вдох: масштаб возвращается к единице.
  final bool play;

  @override
  State<DsBreath> createState() => _DsBreathState();
}

class _DsBreathState extends State<DsBreath>
    with SingleTickerProviderStateMixin {
  /// Половина цикла: контроллер ходит туда-обратно, и полный вдох-выдох
  /// складывается из двух проходов.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.breathPeriod ~/ 2,
  );

  /// Синус, а не `ease-in-out` из набора: наш токен (0.77, 0, 0.175, 1)
  /// почти ступенька — он для переездов по экрану, где важно быстро
  /// проскочить середину. У дыхания середина и есть всё движение,
  /// а на краях оно должно замирать.
  late final Animation<double> _t =
      CurvedAnimation(parent: _c, curve: Curves.easeInOutSine);

  bool _stilled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stilled = Motion.stilled(context);
    _sync();
  }

  @override
  void didUpdateWidget(DsBreath old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final live = widget.play && !_stilled;
    if (live && !_c.isAnimating) {
      // Стартуем не с нуля, а со своей точки цикла: `repeat` продолжает
      // с текущего значения.
      _c.value = widget.phase.clamp(0.0, 1.0);
      _c.repeat(reverse: true);
    } else if (!live && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0;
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
        builder: (context, child) => Transform.scale(
          scale: 1 + (Motion.breathScale - 1) * _t.value,
          child: child,
        ),
        child: widget.child,
      );
}

/// Появление по очереди. Порт `AnimatedGroup` из motion-primitives,
/// пресет `scale`.
///
/// Группой это не оформлено намеренно: раскладку держит тот, кто строит
/// список — колонка, сетка, лента, — а сюда приходит уже готовый ребёнок
/// со своим номером в очереди. Так приём работает в любой раскладке
/// и ничего о ней не знает.
///
/// [play] — не «показать», а «сыграть»: пока false, ребёнок висит
/// невидимым и место не занимает мигая. Так группа внутри спойлера ждёт,
/// пока его откроют, а не проигрывает появление в закрытом виде.
class DsAppear extends StatefulWidget {
  const DsAppear({
    super.key,
    required this.child,
    this.index = 0,
    this.play = true,
  });

  final Widget child;

  /// Номер в очереди: задержка — [Motion.appearStagger] на каждого.
  final int index;

  final bool play;

  @override
  State<DsAppear> createState() => _DsAppearState();
}

class _DsAppearState extends State<DsAppear> with TickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: Motion.reveal,
    value: widget.play ? 0 : 0,
  );

  /// Масштаб идёт пружиной, а прозрачность кривой — как в образце. Это
  /// не прихоть: у Motion разные значения по умолчанию для трансформных
  /// и нетрансформных величин, и на глаз разница как раз заметна.
  late final AnimationController _scale =
      AnimationController.unbounded(vsync: this, value: Motion.appearFrom);

  @override
  void initState() {
    super.initState();
    if (widget.play) _start();
  }

  @override
  void didUpdateWidget(DsAppear old) {
    super.didUpdateWidget(old);
    if (widget.play && !old.play) _start();
    if (!widget.play && old.play) {
      _fade.value = 0;
      _scale.stop();
      _scale.value = Motion.appearFrom;
    }
  }

  void _start() {
    final delay = Motion.appearStagger * widget.index;
    Future<void>.delayed(delay, () {
      if (!mounted || !widget.play) return;
      _fade.forward(from: 0);
      _scale.animateWith(
          SpringSimulation(Motion.appearSpring, _scale.value, 1, 0));
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_fade, _scale]),
      builder: (context, child) => Opacity(
        opacity: Motion.easeReveal.transform(_fade.value).clamp(0.0, 1.0),
        child: Transform.scale(scale: _scale.value, child: child),
      ),
      child: widget.child,
    );
  }
}

/// Текстовое действие. Figma `Button` (`29:11`), 27 ячеек.
///
/// Нажатое состояние у всех трёх типов одинаковое — терракота и белый текст.
/// Это и есть правило «цвет приходит в момент действия»: в покое интерфейс
/// почти монохромный, акцент вспыхивает только под пальцем.
class DsButton extends StatefulWidget {
  const DsButton({
    super.key,
    required this.label,
    this.onPressed,
    this.type = DsButtonType.primary,
    this.surface,
    this.size = DsButtonSize.lg,
    this.subtitle,
    this.icon,
    this.forceState,
    this.expand = false,
    this.inline = false,
  });

  final String label;

  /// Вторая строка под подписью. Нужна там, где условие объясняется на самой
  /// кнопке: «Я нашел, поверить мне» + «По GPS городовой далеко».
  final String? subtitle;

  final DsIconName? icon;
  final VoidCallback? onPressed;
  final DsButtonType type;

  /// Перекрасить заливку вопреки типу.
  ///
  /// Нужен ровно там, где так нарисовано в макете: на карте «Включить
  /// камеру» белая (`323:7274`), хотя кит красит вторичную бежевой;
  /// в онбординге «Начать» на последнем шаге терракотовая
  /// (`surface-accent`, `756:6345`) — единственный призыв к действию
  /// на весь продукт (автор, 11.09.2026).
  /// В Figma это переопределение инстанса — здесь тоже. Вместе с белым
  /// приходит обводка, иначе кнопка исчезнет на белом фоне.
  ///
  /// **Не для настроения.** Появится третий такой экран — заводим тип
  /// в ките, а не красим по месту (`ds/components.md`).
  final Color? surface;
  final DsButtonSize size;

  /// Занять всю доступную ширину. В Figma это решает раскладка экрана,
  /// в коде — флаг.
  final bool expand;

  /// Кнопка в потоке текста: без боковых полей и высотой 32, подпись
  /// встаёт вровень с текстом над ней. Так нарисована «Маршрут
  /// в Яндекс.Картах» в шторке (`323:7276`) — ghost, у которого поля
  /// сняты в инстансе. Только для ghost и без подзаголовка: у заливки
  /// без полей подпись упёрлась бы в край.
  final bool inline;

  /// Показать конкретную ячейку матрицы, не трогая палец. Только для витрины:
  /// в продукте состояние определяется взаимодействием и наличием [onPressed].
  final DsState? forceState;

  @override
  State<DsButton> createState() => _DsButtonState();
}

class _DsButtonState extends State<DsButton> {
  bool _down = false;

  /// Где палец коснулся кнопки. Живёт между нажатиями: после отпускания
  /// заливка ещё гаснет, и точка ей нужна до конца гашения.
  Offset? _origin;

  DsState get _state {
    if (widget.forceState != null) return widget.forceState!;
    if (widget.onPressed == null) return DsState.disabled;
    return _down ? DsState.pressed : DsState.normal;
  }

  /// У ghost фона нет ни в одном состоянии — включая нажатое. Он живёт
  /// поверх содержимого, и вспышка заливки вырезала бы в нём дыру.
  Color _background(DsState s) => switch ((widget.type, s)) {
        (DsButtonType.ghost, _) => const Color(0x00000000),
        // Перекрашенная основная жмётся на ступень темнее: общая нажатая
        // заливка сама терракотовая, и на терракотовой кнопке нажатия
        // не было бы видно.
        (DsButtonType.primary, DsState.pressed) when widget.surface != null =>
          P.accent700,
        (_, DsState.pressed) => S.surfaceActionPressed,
        (_, DsState.disabled) => S.surfaceActionDisabled,
        (DsButtonType.primary, _) => widget.surface ?? S.surfaceActionPrimary,
        // Вторичная бежевая — это кит, и он верен: на шторке «Отмена
        // находки» (`451:5147`) кнопка в `BottomAction` именно бежевая.
        //
        // Белой она бывает **на карте** — там инстанс перекрашен, чтобы
        // встать в один ряд с иконочными кнопками (у `IconButton` тип
        // с тем же именем белый). Это переопределение экрана, а не другое
        // значение кита, поэтому живёт в `surface`, а не в новом типе.
        (DsButtonType.secondary, _) =>
          widget.surface ?? S.surfaceActionSecondary,
      };

  /// Обводка появляется только вместе с перекраской в белое: белая кнопка
  /// на белом фоне без неё исчезает. У бежевой обводки нет — она и так
  /// отделяется от фона цветом.
  Border? _border(DsState s) => widget.type == DsButtonType.secondary &&
          widget.surface != null &&
          s != DsState.pressed
      ? Border.all(color: S.borderDefault)
      : null;

  /// Режим, в котором рисуется содержимое кнопки. На чёрной и на терракотовой
  /// заливке — «на тёмном», в выключенном состоянии — «выключено». Это тот же
  /// механизм, что красит глиф иконки целиком, из скольких бы кусков он ни был
  /// собран.
  InkMode _ink(DsState s) => switch ((widget.type, s)) {
        (_, DsState.disabled) => InkMode.disabled,
        (DsButtonType.ghost, _) => InkMode.light,
        (_, DsState.pressed) => InkMode.onDark,
        (DsButtonType.primary, _) => InkMode.onDark,
        _ => InkMode.light,
      };

  /// Цвет подписи и глифа. От чернильного режима отличается ровно в одном
  /// месте: у ghost нажатие красит содержимое терракотой вместо того, чтобы
  /// заливать фон. Правило «цвет приходит в момент действия» остаётся —
  /// меняется только носитель цвета.
  Color _content(DsState s) =>
      widget.type == DsButtonType.ghost && s == DsState.pressed
          ? S.textAccent
          : _ink(s).textDefault;

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final enabled = widget.onPressed != null && widget.forceState == null;

    // Содержимое строится дважды — по разу на слой заливки. Дублирование
    // здесь дешевле полумер: красить подпись усреднённым цветом, пока под
    // ней ползёт граница, значит на полпути получить серый текст.
    // Подпись длиннее кнопки — уменьшается, а не вылезает за край. Только
    // у растянутой кнопки: её ширина задана, и есть во что вписывать.
    // Поймано прогоном вёрстки 11.09.2026 — «Листать карту без геолокации»
    // на экранах шириной 360 и уже переполняла кнопку.
    Widget fit(Widget labels) => widget.expand
        ? Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: labels))
        : labels;

    Widget content(DsState s) => Row(
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon != null) ...[
              DsIcon(widget.icon!, size: 16, color: _content(s)),
              const SizedBox(width: Space.s8),
            ],
            fit(Column(
              mainAxisSize: MainAxisSize.min,
              // Обе строки по центру. Подзаголовок объясняет условие на самой
              // кнопке и читается вместе с подписью — прижатый влево, он
              // разваливал бы блок надвое.
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(typograph(widget.label),
                    style: widget.size.labelStyle.copyWith(color: _content(s)),
                    textAlign: TextAlign.center),
                // Гэп между строками — space-0: подпись и подзаголовок
                // читаются одним блоком, а не двумя строками.
                // Подзаголовок той же краской, что подпись, и `DS/Body/sm`:
                // так в макете. Приглушённый серый на чёрной кнопке читался
                // хуже, а мельче — вовсе терялся.
                if (widget.subtitle != null)
                  Text(typograph(widget.subtitle!),
                      style: T.bodySm.copyWith(color: _content(s)),
                      textAlign: TextAlign.center),
              ],
            )),
          ],
        );

    // Скругление снято с заливки и отдано обрезке: круг, который растёт
    // из-под пальца, обязан подрезаться по форме кнопки.
    Widget layer(DsState s) => DsInk(
          mode: _ink(s),
          child: Container(
            // Высота одна и та же с подзаголовком и без. Кнопка на месте
            // «Нашёл!» подменяется на «Убрать из находок · Ещё 10 секунд»,
            // и если бы вторая строка её раздувала, кнопка прыгала бы
            // под пальцем ровно в момент награды (автор, 10.09.2026).
            // Две строки помещаются в любой размер: у крупной 25 + 21
            // при высоте 56, у средней и малой 20 + 21 при 48 и 44.
            height: widget.inline ? Space.s32 : widget.size.height,
            padding: EdgeInsets.symmetric(
                horizontal: widget.inline ? 0 : widget.size.padH),
            // alignment здесь не ставим: Container с выравниванием
            // растягивается на всю разрешённую ширину, и кнопка «Нашёл!»
            // уезжает во весь экран. Ширину задаёт Row — min по содержимому
            // или max при expand.
            decoration: BoxDecoration(
              color: _background(s),
              border: _border(s),
              // Скругление обязано быть **здесь**, а не только во внешней
              // обрезке. Заливке хватало и обрезки — она всё равно
              // подрезается по форме кнопки. А обводка рисуется по контуру
              // самой коробки: без радиуса это прямоугольник, у которого
              // обрезка съедает углы, и рамка обрывается на скруглениях.
              // У `IconButton` этого не было видно — там `shape: circle`.
              borderRadius: BorderRadius.circular(Radii.base),
            ),
            child: content(s),
          ),
        );

    // Вид нажатия ведёт `Listener`, а не распознаватель жеста.
    //
    // `onTapDown` приходит не в момент касания, а когда распознаватель
    // выиграл арену или истекли 100 мс. Тап короче этого не показывал
    // ответа **вовсе**: нажатие и отпускание приходили в один кадр, и
    // заливка не успевала родиться. `Listener` в арене не участвует,
    // тап у `GestureDetector` не отбирает, но срабатывает сразу.
    return Listener(
      // Точка касания нужна заливке: цвет расходится оттуда, куда нажали.
      onPointerDown: enabled
          ? (e) => setState(() {
                _down = true;
                _origin = e.localPosition;
              })
          : null,
      onPointerUp: enabled ? (_) => setState(() => _down = false) : null,
      onPointerCancel: enabled ? (_) => setState(() => _down = false) : null,
      child: GestureDetector(
        onTap: enabled ? widget.onPressed : null,
        // Просадка под пальцем — на нажатии, не на отпускании. Вход 120 мс,
        // возврат 180 мс: система отвечает мгновенно, отпускание может быть
        // спокойным (`ds/motion.md`, «Остальные компоненты»).
        //
        // Просадка привязана к пальцу, а не к состоянию: forceState — витринный
        // приём, он показывает ячейку матрицы, а не нажатие. Иначе снимок
        // витрины поехал бы вместе с ней.
        child: AnimatedScale(
          scale: _down ? Motion.pressScale : 1,
          duration: _down ? Motion.pressIn : Motion.pressOut,
          curve: Motion.easeOut,
          child: DsPressWash(
            pressed: state == DsState.pressed,
            origin: _origin,
            borderRadius: BorderRadius.circular(Radii.base),
            resting: layer(state == DsState.pressed ? DsState.normal : state),
            washed: layer(DsState.pressed),
          ),
        ),
      ),
    );
  }
}

enum DsIconButtonType { primary, secondary, ghost, glass }

enum DsIconButtonSize { lg, sm }

/// Действие без текста. Figma `IconButton` (`77:49`), 22 ячейки.
///
/// `glass` — полупрозрачная белая заливка для карты и камеры. У него нет
/// состояния `disabled`: стеклянные кнопки в продукте не выключаются, поэтому
/// [onPressed] у него обязателен.
class DsIconButton extends StatefulWidget {
  const DsIconButton({
    super.key,
    required this.icon,
    this.glyph,
    this.thumbnail,
    this.onPressed,
    this.type = DsIconButtonType.primary,
    this.size = DsIconButtonSize.lg,
    this.active = false,
    this.dot = false,
    this.forceState,
    this.surface,
  }) : assert(
          type != DsIconButtonType.glass || forceState != DsState.disabled,
          'у glass нет состояния disabled: стеклянные кнопки не выключаются',
        );

  final DsIconName icon;

  /// Заливка вторичной кнопки, если в макете инстанс перекрашен. Камера
  /// в шторке — `surface-action-secondary`, бежевая, как вторичные кнопки
  /// (Figma `331:1306`); по умолчанию вторичная белая.
  final Color? surface;

  /// Знак вместо глифа из кита.
  ///
  /// Нужен ровно там, где знака в ките ещё нет: плюс, минус и прицел
  /// «показать меня» на карте (заказаны автором 09.09.2026, в Figma
  /// не нарисованы). Рисуются на месте простыми линиями — это геометрия,
  /// а не фирменная графика, и подделкой глифа не притворяется.
  ///
  /// **Появятся в макете — свойство уходит.** Оно временное, и это
  /// написано здесь затем, чтобы через месяц его не приняли за штатный
  /// способ вставлять картинки в кнопку.
  final Widget? glyph;

  /// Круглое превью для кнопки галереи. При загрузке и ошибке виден глиф.
  final ImageProvider<Object>? thumbnail;

  final VoidCallback? onPressed;
  final DsIconButtonType type;
  final DsIconButtonSize size;

  /// Кнопка держит что-то открытым — панель фильтров, календарь.
  ///
  /// В макете это нарисовано **нажатым видом** (`surface-action-pressed`),
  /// и на карте (`474:5221`), и в альбоме (`716:5669`): своей краски
  /// у «открыто» пока нет, и это осознанно — «посмотрим, как выглядит
  /// вживую, если что, сделаем другого цвета» (09.09.2026).
  ///
  /// Свойство всё равно своё, а не `forceState`, по двум причинам.
  /// `forceState` — приём витрины, и он **отбирает у кнопки палец**:
  /// принудительное состояние выключает жесты, а закрыть панель тем же
  /// нажатием обязательно. И когда краска у «открыто» появится, менять
  /// придётся одну строку здесь, а не все места вызова.
  final bool active;

  /// Точка на углу: то, что кнопка открывает, сейчас **не в исходном виде**.
  ///
  /// Нужна затем, что свёрнутая панель ничего о себе не сообщает: человек
  /// возвращается на экран, видит половину городовых и не понимает, почему
  /// (`ds/screens/map.md`). Двенадцать пикселей, `surface-accent` — тот же
  /// цвет, что у точки пользователя, но вдвое меньше: одинаковая краска,
  /// разный размер, спутать нельзя.
  ///
  /// Рисуется **только у неактивной кнопки**. Пока панель открыта, состояние
  /// видно в ней самой, а на терракотовой заливке точка того же цвета всё
  /// равно бы пропала.
  final bool dot;

  final DsState? forceState;

  @override
  State<DsIconButton> createState() => _DsIconButtonState();
}

class _DsIconButtonState extends State<DsIconButton> {
  bool _down = false;

  /// Точка касания — заливке. См. [DsPressWash].
  Offset? _origin;

  double get _side =>
      widget.size == DsIconButtonSize.lg ? Sizes.controlMd : Sizes.touchMin;

  DsState get _state {
    if (widget.forceState != null) return widget.forceState!;
    if (widget.onPressed == null) return DsState.disabled;
    return _down || widget.active ? DsState.pressed : DsState.normal;
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    // Заливки сняты с вариантов кита (`77:49`) поштучно 09.09.2026, после
    // «те кнопки, которые у тебя коричневые, — в фигме белые».
    //
    // Иконочная кнопка **не повторяет текстовую**: у `Button` вторичная
    // бежевая (`surface-action-secondary`), у `IconButton` — белая
    // (`surface-default`) с обводкой. Имя типа одно, краска разная; в коде
    // стояло по аналогии, и вторичные кнопки выходили коричневыми.
    //
    // Призрачная не имеет заливки вовсе — ни в покое, ни выключенной.
    // Ей ставили белую, и она читалась как вторичная.
    Color background(DsState s) => switch ((widget.type, s)) {
          (DsIconButtonType.glass, DsState.pressed) => S.surfaceGlassPressed,
          (DsIconButtonType.glass, _) => S.surfaceGlass,
          (_, DsState.pressed) => S.surfaceActionPressed,
          (DsIconButtonType.ghost, _) => const Color(0x00000000),
          (_, DsState.disabled) => S.surfaceActionDisabled,
          (DsIconButtonType.primary, _) => S.surfaceActionPrimary,
          (DsIconButtonType.secondary, _) => widget.surface ?? S.surfaceDefault,
        };

    InkMode ink(DsState s) => switch ((widget.type, s)) {
          (DsIconButtonType.glass, _) => InkMode.light,
          (_, DsState.disabled) => InkMode.disabled,
          (_, DsState.pressed) => InkMode.onDark,
          (DsIconButtonType.primary, _) => InkMode.onDark,
          _ => InkMode.light,
        };

    // Слои заливки: нижний в покое, верхний нажатый. Обводка ghost есть
    // в обоих — она не про состояние, а про форму.
    Widget layer(DsState s) => Container(
          width: _side,
          height: _side,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background(s),
            shape: BoxShape.circle,
            // Обводка — **у вторичной**, и только пока она не нажата:
            // на терракоте её в макете нет. У призрачной обводки нет вовсе;
            // в коде она стояла именно у неё, зеркально неверно.
            border: widget.type == DsIconButtonType.secondary &&
                    s != DsState.pressed
                ? Border.all(color: S.borderDefault)
                : null,
          ),
          // Глиф 16 в любом размере — так во всех 22 ячейках макета.
          // Крупнее он был по недосмотру: у большой кнопки растёт круг,
          // а не значок.
          // Знак рисует вызывающий и красит сам: чернильный режим кнопки
          // ему известен — на карте он всегда светлый.
          child: widget.glyph ?? DsIcon(widget.icon, color: ink(s).textDefault),
        );

    final enabled = widget.onPressed != null && widget.forceState == null;

    // Вид нажатия ведёт `Listener` — по той же причине, что у `DsButton`:
    // `onTapDown` приходит через 100 мс или на выигрыше арены, и короткий
    // тап оставался без ответа вовсе.
    return Listener(
      onPointerDown: enabled
          ? (e) => setState(() {
                _down = true;
                _origin = e.localPosition;
              })
          : null,
      onPointerUp: enabled ? (_) => setState(() => _down = false) : null,
      onPointerCancel: enabled ? (_) => setState(() => _down = false) : null,
      child: GestureDetector(
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _down ? Motion.pressScale : 1,
          duration: _down ? Motion.pressIn : Motion.pressOut,
          curve: Motion.easeOut,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              DsPressWash(
                pressed: state == DsState.pressed,
                origin: _origin,
                borderRadius: BorderRadius.circular(_side / 2),
                resting:
                    layer(state == DsState.pressed ? DsState.normal : state),
                washed: layer(DsState.pressed),
              ),
              if (widget.thumbnail case final thumbnail?)
                Positioned.fill(
                  child: _DsIconButtonThumbnail(image: thumbnail),
                ),
              // Числа сняты с кадра `Map — фильтр применён` (`479:5273`):
              // эллипс 12 в точке (28, 2) на кнопке 44, обводка **белая, 2,
              // по центру контура**.
              //
              // Обводка здесь не украшение. Без белого зазора точка сливается
              // с краем кнопки, и глаз читает это как задиру на круге,
              // а не как отметку. Я сперва двигала точку глубже — «неприятно
              // касается края» лечится зазором, а не положением; глубже она
              // вдобавок наезжала на глиф (09.09.2026).
              if (widget.dot && !widget.active)
                Positioned(
                  right: _dotRight,
                  top: _dotTop,
                  child: SizedBox(
                    width: _dotSize,
                    height: _dotSize,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: S.surfaceAccent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: S.surfaceDefault,
                          width: _dotRing,
                          // По центру контура, как в макете: половина
                          // обводки ложится наружу, половина внутрь.
                          strokeAlign: BorderSide.strokeAlignCenter,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Двенадцать — из `ds/screens/map.md`: вдвое меньше точки пользователя.
  static const _dotSize = 12.0;

  /// Белый зазор между точкой и кнопкой. Два, по центру контура (`479:5273`).
  static const _dotRing = 2.0;

  /// Отступы с кадра: точка стоит в (28, 2) на кнопке 44 — четыре справа
  /// и два сверху. Большого размера в макете нет; берём те же отступы,
  /// точка одна и та же и от угла стоит одинаково.
  static const _dotRight = 4.0;
  static const _dotTop = 2.0;
}

class _DsIconButtonThumbnail extends StatefulWidget {
  const _DsIconButtonThumbnail({required this.image});

  final ImageProvider<Object> image;

  @override
  State<_DsIconButtonThumbnail> createState() => _DsIconButtonThumbnailState();
}

class _DsIconButtonThumbnailState extends State<_DsIconButtonThumbnail> {
  ImageProvider<Object>? _visible;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepare(widget.image);
  }

  @override
  void didUpdateWidget(_DsIconButtonThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) _prepare(widget.image);
  }

  Future<void> _prepare(ImageProvider<Object> image) async {
    var failed = false;
    // Меняем превью после первого декодированного кадра, чтобы между
    // фотографиями не мелькала иконка.
    await precacheImage(image, context, onError: (_, __) => failed = true);
    if (!mounted || widget.image != image) return;
    final next = failed ? null : image;
    if (next != _visible) setState(() => _visible = next);
  }

  @override
  Widget build(BuildContext context) => ClipOval(
        child: AnimatedSwitcher(
          duration: Motion.pressOut,
          switchInCurve: Motion.easeOut,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
          child: switch (_visible) {
            final image? => Image(
                key: ValueKey(image),
                image: image,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            null => null,
          },
        ),
      );
}

/// Поле формы. Figma `Input` (`29:18`), матрица `State=default/focus/error/disabled`.
///
/// Контроллер и фокус компонент заводит сам, если их не передали, и сам же
/// освобождает: поле, создающее их в `build`, течёт при каждой перерисовке.
class DsInput extends StatefulWidget {
  const DsInput({
    super.key,
    this.controller,
    this.placeholder,
    this.state = DsState.normal,
    this.error = false,
    this.onChanged,
  });

  final TextEditingController? controller;
  final String? placeholder;
  final DsState state;
  final bool error;
  final ValueChanged<String>? onChanged;

  @override
  State<DsInput> createState() => _DsInputState();
}

class _DsInputState extends State<DsInput> {
  TextEditingController? _ownController;
  late final FocusNode _focus = FocusNode()..addListener(_onFocus);

  TextEditingController get _controller =>
      widget.controller ?? (_ownController ??= TextEditingController());

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.state == DsState.disabled;
    final borderColor = widget.error
        ? S.borderError
        : _focus.hasFocus
            ? S.borderFocusRing
            : disabled
                ? S.borderDefault
                : S.borderStrong;
    final empty = _controller.text.isEmpty;

    // Обводка переезжает в фокусное кольцо и обратно за 120 мс: фокус —
    // такое же событие, как нажатие, и появляться рывком ему незачем.
    return AnimatedContainer(
      duration: Motion.pressIn,
      curve: Motion.easeOut,
      height: Sizes.controlMd,
      padding: const EdgeInsets.symmetric(horizontal: Space.s16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: disabled ? S.surfaceActionDisabled : S.surfaceSunken,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: borderColor),
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (empty && widget.placeholder != null)
            Text(widget.placeholder!,
                style: T.bodyBase.copyWith(color: InkMode.light.textMuted)),
          EditableText(
            controller: _controller,
            focusNode: _focus,
            readOnly: disabled,
            onChanged: (v) {
              setState(() {});
              widget.onChanged?.call(v);
            },
            style: T.bodyBase.copyWith(
                color: disabled ? S.textDisabled : InkMode.light.textDefault),
            cursorColor: S.borderFocusRing,
            backgroundCursorColor: S.borderDefault,
            selectionColor: S.surfaceAccentSubtle,
          ),
        ],
      ),
    );
  }
}

enum DsBadgeVariant { success, warning, error, info }

/// Статус. Figma `Badge` (`29:31`).
///
/// Вертикальные поля приведены к шкале 2026-08-11: 6 → 8 (`space-8`), плашка
/// перестала выглядеть поджатой.
class DsBadge extends StatelessWidget {
  const DsBadge({super.key, required this.label, required this.variant});

  final String label;
  final DsBadgeVariant variant;

  @override
  Widget build(BuildContext context) {
    final background = switch (variant) {
      DsBadgeVariant.success => S.bgSuccess,
      DsBadgeVariant.warning => S.bgWarning,
      DsBadgeVariant.error => S.bgError,
      DsBadgeVariant.info => S.bgInfo,
    };
    // Жёлтый под белым текстом не читается — у warning своя пара. В макете
    // это `text-on-soft`, а не `text-on-warning`: значения совпадают
    // (gray-950), но токен берём тот, что стоит на узле.
    final color =
        variant == DsBadgeVariant.error ? S.textOnStatus : S.textOnSoft;

    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.s12, vertical: Space.s8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Radii.full),
      ),
      child: Text(label, style: T.labelXs.copyWith(color: color)),
    );
  }
}

enum DsTab { map, finds }

/// Нижний таб-бар. Figma `Navbar` (`84:122`).
class DsNavbar extends StatefulWidget {
  const DsNavbar({super.key, required this.active, this.onChanged});

  final DsTab active;
  final ValueChanged<DsTab>? onChanged;

  @override
  State<DsNavbar> createState() => _DsNavbarState();
}

class _DsNavbarState extends State<DsNavbar>
    with SingleTickerProviderStateMixin {
  /// Снято с Figma (`29:48`): два инстанса `Button` размера md, 120×48,
  /// зазор `space-8`. Ширина одинаковая у обоих — от этого зависит переезд
  /// пилюли, и подгонять её по длине слова нельзя.
  static const _tabW = 120.0;
  static const _tabH = 48.0;
  static const _row = _tabW * 2 + Space.s8;
  static const _shift = _tabW + Space.s8;

  /// Наклона нет: панель проседает ровно, без стороны.
  ///
  /// Было 4° (половина карточного) — «многовато» (09.09.2026). Причина
  /// в размере: те же градусы на объекте 264×64 дают куда больший ход края,
  /// чем на карточке 164×228, и панель начинает качаться, как доска.
  /// Направление нажатия при этом всё равно остаётся — его показывает тень,
  /// а она стоит дешевле поворота.
  static const _lean = 0.0;

  // Контроллер без границ: пружина обязана уметь проскочить за 0 и 1, иначе
  // отскока не получится — обычный AnimationController обрежет перелёт и
  // движение снова станет упором.
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: widget.active == DsTab.map ? 0 : 1,
  );

  @override
  void didUpdateWidget(DsNavbar old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      final target = widget.active == DsTab.map ? 0.0 : 1.0;
      // Текущая скорость передаётся в пружину: если таб перещёлкнули на
      // полпути, пилюля не начинает с нуля, а доворачивает с хода.
      _c.animateWith(
          SpringSimulation(Motion.tabSpring, _c.value, target, _c.velocity));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Навбар — предмет, лежащий на карте, и под пальцем он проседает, как
    // карточка находки: общая просадка, чуть глубже с той стороны, куда
    // нажали, и тень поджимается вслед.
    //
    // Просаживается панель целиком, а не таб. Так вышло не из красоты:
    // у невыбранного таба нет ни заливки, ни рамки — одно слово, и три
    // процента просадки на нём никак не видно. Нажатие по невыбранному
    // табу и есть обычный случай в таб-баре, так что отвечать должно то,
    // у чего есть поверхность. Пилюля лежит на панели и проседает с ней.
    //
    // `DsTilt` ловит палец `Listener`, а тот не участвует в арене жестов —
    // тапы по табам ниже по стеку доходят как доходили.
    return DsTilt(
      degrees: _lean,
      child: DsPressShadow(
        shadow: Shadows.lg,
        builder: (context, shadow) => Container(
          padding: const EdgeInsets.all(Space.s8),
          decoration: BoxDecoration(
            color: S.surfaceDefault,
            borderRadius: BorderRadius.circular(Radii.card),
            boxShadow: shadow,
          ),
          child: SizedBox(
            width: _row,
            height: _tabH,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                // Пилюля просто едет: перелёта нет, деформации нет. Отскок
                // и растяжение здесь были и оказались навязчивыми — микродвижение
                // повторяется десятки раз за сеанс, и то, что в одиночном показе
                // читается как живость, в руках читается как суета.
                final t = _c.value.clamp(0.0, 1.0);
                final dx = t * _shift;

                return Stack(
                  children: [
                    _labels(InkMode.light),
                    // Переезд — трансформацией, не отступом и не шириной:
                    // `ds/motion.md` разрешает в анимации только transform
                    // и opacity.
                    Transform.translate(
                      offset: Offset(dx, 0),
                      child: SizedBox(
                        width: _tabW,
                        height: _tabH,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Radii.base),
                          child: Stack(
                            children: [
                              const Positioned.fill(
                                child:
                                    ColoredBox(color: S.surfaceActionPrimary),
                              ),
                              // Ширина задаётся явно: без неё Stack зажал бы
                              // строку подписей по ширине пилюли, и вторая
                              // подпись не поместилась бы.
                              Positioned(
                                left: 0,
                                top: 0,
                                width: _row,
                                height: _tabH,
                                child: Transform.translate(
                                  offset: Offset(-dx, 0),
                                  child: _labels(InkMode.onDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Нажатия ловим поверх всего: пилюля и обрезка ниже по стеку
                    // до пальца бы их не донесли.
                    Row(
                      children: [
                        _hit(DsTab.map),
                        const SizedBox(width: Space.s8),
                        _hit(DsTab.finds),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Обе подписи разом, одним чернильным режимом. Иконок нет — их нет и в
  /// макете: два слова читаются быстрее, чем слово со значком.
  Widget _labels(InkMode ink) => Row(
        children: [
          _label('Карта', ink),
          const SizedBox(width: Space.s8),
          _label('Находки', ink),
        ],
      );

  Widget _label(String text, InkMode ink) => SizedBox(
        width: _tabW,
        height: _tabH,
        child: Center(
          child: Text(text, style: T.labelSm.copyWith(color: ink.textDefault)),
        ),
      );

  Widget _hit(DsTab tab) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onChanged == null ? null : () => widget.onChanged!(tab),
        child: const SizedBox(width: _tabW, height: _tabH),
      );
}

enum DsStatusBarTheme { light, dark }

/// Системная строка. Figma `StatusBar` (`113:166`).
///
/// В продукте её рисует система; компонент нужен, чтобы витрина и макеты
/// экранов совпадали по высоте и по цвету содержимого.
class DsStatusBar extends StatelessWidget {
  const DsStatusBar({super.key, this.theme = DsStatusBarTheme.light});

  final DsStatusBarTheme theme;

  @override
  Widget build(BuildContext context) {
    final color = theme == DsStatusBarTheme.light
        ? InkMode.light.textDefault
        : InkMode.onDark.textDefault;
    return SizedBox(
      height: Sizes.touchMin,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.s16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('9:41', style: T.bodySmMedium.copyWith(color: color)),
            Text('▮▮▮', style: T.labelXs.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

/// Ручка шторки. Figma `Handle` (`301:741`).
class DsHandle extends StatelessWidget {
  const DsHandle({super.key});

  @override
  Widget build(BuildContext context) {
    // Блок 16 высотой: 12 сверху и полоска 44×4 (`301:741`). Снизу поля
    // нет — под ручкой сразу начинается содержимое шторки.
    return Padding(
      padding: const EdgeInsets.only(top: Space.s12),
      child: Container(
        width: Sizes.touchMin,
        height: Space.s4,
        decoration: BoxDecoration(
          color: S.borderStrong,
          borderRadius: BorderRadius.circular(Radii.full),
        ),
      ),
    );
  }
}

/// Имена глифов из Figma `Icon` (`68:14`), 19 штук.
/// Глиф. Figma `Icon` (`68:14`).
///
/// Контуры сняты с макета и лежат в `icon_paths.dart`; здесь только отрисовка.
/// Глиф красится целиком, сколько бы кусков в нём ни было
/// (`ds/CONTRACT.md`, пункт 9). Цвет ищется в три шага:
///
/// 1. переданный [color] — так делают кнопки и строки, где цвет задаёт фон;
/// 2. собственный цвет глифа, если он есть, — `check`, `warning`, `info`
///    носят статусный и не выцветают на чужой плашке;
/// 3. чернильный режим — остальные шестнадцать.
class DsIcon extends StatelessWidget {
  const DsIcon(this.name, {super.key, this.size = 16, this.color});

  final DsIconName name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? glyphTint[name] ?? DsInk.of(context).textDefault;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GlyphPainter(name, resolved)),
    );
  }
}

/// Разбор контура. Команд всего четыре: генератор приводит к ним всё
/// остальное, что встречается в экспорте Figma, — дуги, прямоугольники,
/// окружности и сокращённые H/V.
final _token = RegExp(r'([MLCZ])|(-?\d+(?:\.\d+)?)');

Path _glyphPath(String d) {
  final path = Path();
  final tokens = _token.allMatches(d).toList();
  var i = 0;
  // Порядок вычисления аргументов в Dart слева направо — на этом здесь всё
  // и держится.
  double next() => double.parse(tokens[i++].group(0)!);

  while (i < tokens.length) {
    switch (tokens[i++].group(0)!) {
      case 'M':
        path.moveTo(next(), next());
      case 'L':
        path.lineTo(next(), next());
      case 'C':
        path.cubicTo(next(), next(), next(), next(), next(), next());
      case 'Z':
        path.close();
    }
  }
  return path;
}

/// Разобранные контуры переживают перерисовку: строк много, а меняются они
/// только при пересборке из Figma.
final _parsed = <DsIconName, List<Path>>{};

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.name, this.color);

  final DsIconName name;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final parts = glyphs[name];
    if (parts == null) return;
    final paths = _parsed[name] ??= [for (final p in parts) _glyphPath(p.d)];

    canvas.save();
    // Контуры заданы в системе 16×16; обводка масштабируется вместе с ними,
    // поэтому глиф на любом размере выглядит так же, как в макете.
    canvas.scale(size.width / kGlyphBox);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = kGlyphStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final fill = Paint()..color = color;

    for (var i = 0; i < paths.length; i++) {
      canvas.drawPath(paths[i], parts[i].filled ? fill : stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.name != name || old.color != color;
}
