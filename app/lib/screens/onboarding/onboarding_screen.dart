// Онбординг — первый вход.
//
// **Макет:** секция «Onboarding» (`512:4062`): шаги `512:4063`, `512:4093`,
// `512:4120`, `756:6345`. Пересобран автором 12.09.2026 — вместо серого
// круга картинка шага во всю ширину.
// **Тексты:** выписаны дословно. Править их здесь нельзя: только в Figma,
// потом сюда.
//
// ## Устройство по макету
//
// Сверху — картинка шага квадратом во всю ширину, заходит под системную
// строку. На её нижний край наезжает белая «шторка»: прямоугольник высотой
// 24 со скруглением 24 сверху. Это отдельный слой поверх картинки, а не
// край видео (автор, 12.09.2026). От низа картинки до заголовка 41, внизу
// точки и кнопка. «Пропустить» на первых трёх шагах, на последнем вместо
// «Дальше» — «Начать». Между шагами можно и листать пальцем, и жать
// кнопку: палец быстрее, кнопку находят глазами.
//
// ## Картинка шага
//
// На всех четырёх шагах по умолчанию играет клип. Клипы подрезаны: паузы,
// где ничего не двигается, вырезаны,
// у шага 4 конец сведён в начало, чтобы петля не прыгала (12.09.2026,
// исходники — `img/onboarding/`). Пока клип заводится, стоит его точный
// первый кадр, как на шторке находки. Анимации в системе выключены —
// только кадр.
//
// ## Короткие и узкие экраны
//
// Раскладка одна на все шаги и считается по самому длинному тексту: иначе
// при листании картинка меняла бы высоту. Квадрат по высоте не помещается —
// картинка режется по высоте, фигура шага остаётся в кадре, но не ниже
// половины ширины. Не хватает и так — текст уменьшается ступенями: сначала
// заголовок, потом основной текст (автор, 11.09.2026). Уже 360 — картинка
// кружком по центру и без клипа (автор, 12.09.2026: «На 320 можно картинку
// превратить в кружок и поставить по центру или как-то еще урезать
// функционал»).

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../ds/ds.dart';
import '../find/parts/sheet_video.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  /// Онбординг пройден или пропущен. Второй раз его не покажут.
  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _step = 0;

  /// Шаги — тексты дословно из макета (`512:4062`).
  static const _steps = [
    _Step(
      'Городовые живут в городе',
      'Необычные памятники, детали фасадов и статуэтки Москвы здесь '
          'изображены в виде мультяшных фигурок — городовых. Почти как '
          'домовых, только в городе.',
      poster: 'assets/onboarding/01.webp',
      clip: 'assets/onboarding/01.mp4',
      // Кот сидит в верхней трети кадра.
      focus: Alignment(0, -0.6),
    ),
    _Step(
      'Находить стоит вживую',
      'Карта подскажет, где находятся объекты. Приходишь на место, видишь '
          'городового своими глазами и отмечаешь находку.',
      poster: 'assets/onboarding/02.webp',
      clip: 'assets/onboarding/02.mp4',
      // Городовой стоит ниже центра.
      focus: Alignment(0, 0.4),
    ),
    _Step(
      // Было «Находки остаются с тобой» — без входа в аккаунт находки
      // не переезжают на новый телефон, обещать этого нельзя (автор,
      // 03.10.2026; заголовок — из макета).
      'Находки собираются в альбом',
      // В Телеграме камеры нет — второе предложение про неё там не
      // показывается (08.10.2026). Первое — дословно то же.
      kIsWeb
          ? 'Каждая находка получает штампик с датой и собирается в альбом.'
          : 'Каждая находка получает штампик с датой и собирается в альбом. '
              'А если включить камеру рядом с городовым — можно увидеть его '
              'в AR и сфотографировать, даже сделать селфи.',
      poster: 'assets/onboarding/03.webp',
      clip: 'assets/onboarding/03.mp4',
      // Городовой справа, ниже центра; карточки находок — слева вверху.
      focus: Alignment(0, 0.2),
    ),
    _Step(
      'Радость открытий в твоем ритме',
      'Подними глаза на фасад, мимо которого проходил каждую неделю. '
          'Сверни во дворик, которого не замечал. Никаких гонок, рейтингов '
          'и проверок.',
      poster: 'assets/onboarding/04.webp',
      clip: 'assets/onboarding/04.mp4',
      // Городовой на скамейке и утки — чуть ниже центра.
      focus: Alignment(0, 0.1),
    ),
  ];

  /// Уже этого — картинка кружком.
  static const _roundBelow = 360.0;

  /// Картинка во всю ширину режется по высоте не ниже этой доли ширины.
  static const _minArtShare = 0.5;

  /// От низа картинки до заголовка — по макету (416 − 375).
  static const _textGap = 41.0;

  /// На сколько шторка заходит ниже края картинки — прячет шов.
  static const _lipOverlap = 2.0;

  /// От кружка до заголовка.
  static const _circleGap = 36.0;

  /// Самый маленький кружок. 96, а не 120: на 320×568 длинный текст шага 3
  /// при 120 доходил до точек вплотную (прогон вёрстки 12.09.2026).
  static const _minCircle = 96.0;
  static const _maxCircle = 300.0;

  /// Высота кнопки `DsButton` размера lg.
  static const _buttonHeight = 56.0;

  /// Низ под точки и кнопку: воздух над точками 32, точки 8, от точек до
  /// кнопки 32, кнопка, снизу 32 (макет `512:4062`).
  static const _bottomBlock =
      Space.s32 + Space.s8 + Space.s32 + _buttonHeight + Space.s32;

  /// Ступени кегля — от макетного к мельче.
  static const _fontSteps = [
    (FontStep.title3xl, FontStep.bodyBase),
    (FontStep.title2xl, FontStep.bodyBase),
    (FontStep.title2xl, FontStep.bodySm),
  ];

  bool get _last => _step == _steps.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Кадры — заранее: шаг не должен открываться пустым местом.
    for (final step in _steps) {
      precacheImage(AssetImage(step.poster), context);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) {
      widget.onDone();
      return;
    }
    _pages.nextPage(duration: Motion.reveal, curve: Motion.easeReveal);
  }

  /// Насколько протянуть палец за последний шаг, чтобы войти.
  static const _swipeToStart = 48.0;

  /// Быстрое смахивание входит и с меньшего протягивания, точек в секунду.
  static const _flingToStart = 300.0;

  /// Насколько палец ушёл за последний шаг в текущем жесте.
  double _pull = 0;

  /// Вход уже случился — второй раз не зовём.
  bool _done = false;

  bool _onScroll(ScrollNotification n) {
    if (!_last || _done) return false;
    if (n is ScrollStartNotification) {
      _pull = 0;
    } else if (n is OverscrollNotification) {
      // Android: страница упёрлась в край, палец тянет дальше.
      if (n.dragDetails != null && n.overscroll > 0) _pull += n.overscroll;
    } else if (n is ScrollUpdateNotification) {
      // iOS: страница пружинит за край.
      final beyond = n.metrics.pixels - n.metrics.maxScrollExtent;
      if (n.dragDetails != null && beyond > _pull) _pull = beyond;
    } else if (n is ScrollEndNotification) {
      final flung = (n.dragDetails?.primaryVelocity ?? 0) < -_flingToStart;
      if (_pull >= _swipeToStart || (_pull > 0 && flung)) {
        _done = true;
        widget.onDone();
      }
      _pull = 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: S.surfaceDefault,
      child: LayoutBuilder(
        builder: (context, box) {
          final plan = _plan(box.biggest, insets);
          return Stack(
            children: [
              Positioned.fill(
                // Смахивание дальше последнего шага тоже открывает
                // приложение: люди листают, а не жмут «Начать» (автор,
                // 12.09.2026).
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: _steps.length,
                    onPageChanged: (i) => setState(() => _step = i),
                    itemBuilder: (context, i) => plan.round
                        ? _roundPage(i, plan, insets)
                        : _widePage(i, plan, insets, play: i == _step),
                  ),
                ),
              ),
              // «Пропустить» справа сверху, сразу под системной строкой.
              // На последнем шаге пропускать нечего.
              Positioned(
                top: insets.top,
                right: Space.s16,
                height: Sizes.touchMin,
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: _last
                      ? const SizedBox.shrink()
                      : DsButton(
                          label: L.skip,
                          type: DsButtonType.ghost,
                          size: DsButtonSize.sm,
                          onPressed: widget.onDone,
                        ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      Space.s20, 0, Space.s20, Space.s32 + insets.bottom),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _dots(),
                      const SizedBox(height: Space.s32),
                      DsButton(
                        label: _last ? L.start : L.next,
                        // «Начать» — терракотовая: единственный призыв
                        // к действию (Figma `756:6345`, автор 11.09.2026).
                        // «Дальше» — чёрная.
                        surface: _last ? S.surfaceAccent : null,
                        expand: true,
                        onPressed: _next,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Раскладка под экран — одна на все шаги, по самому длинному тексту.
  _Plan _plan(Size screen, EdgeInsets insets) {
    final scaler = MediaQuery.textScalerOf(context);
    final bottom = _bottomBlock + insets.bottom;
    final width = screen.width - Space.s20 * 2;

    TextPainter lay(String text, TextStyle style) => TextPainter(
          text: TextSpan(text: text, style: style),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout(maxWidth: width);

    double measure(String text, TextStyle style) {
      final painter = lay(text, style);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    // Одно слово на последней строке заголовка не остаётся: тогда последние
    // два слова склеиваются неразрывным пробелом. На 360×640 уменьшенный
    // заголовок шага 4 ломался «Радость открытий в твоем / ритме» (прогон
    // вёрстки 12.09.2026). Склеивать всегда нельзя: «Находки остаются /
    // с тобой» из макета превращалось в «Находки / остаются с тобой».
    // Слова те же — меняется только перенос.
    String title(_Step step, TextStyle style) {
      final text = typograph(step.title);
      final painter = lay(text, style);
      final line =
          painter.getLineBoundary(TextPosition(offset: text.length - 1));
      painter.dispose();
      final lastLine = text.substring(line.start, line.end).trim();
      final alone = line.start > 0 &&
          !lastLine.contains(' ') &&
          !lastLine.contains('\u00A0');
      final space = text.lastIndexOf(' ');
      if (!alone || space < 0) return text;
      return '${text.substring(0, space)}\u00A0${text.substring(space + 1)}';
    }

    List<String> titles(FontStep font) =>
        [for (final step in _steps) title(step, font.style)];

    double textHeight((FontStep, FontStep) fonts, List<String> heads) => [
          for (var i = 0; i < _steps.length; i++)
            measure(heads[i], fonts.$1.style) +
                Space.s12 +
                measure(typograph(_steps[i].body), fonts.$2.style),
        ].reduce(math.max);

    if (screen.width >= _roundBelow) {
      for (final fonts in _fontSteps) {
        final heads = titles(fonts.$1);
        final room =
            screen.height - bottom - _textGap - textHeight(fonts, heads);
        if (room >= screen.width * _minArtShare) {
          return _Plan(
            round: false,
            art: math.min(screen.width, room).floorToDouble(),
            title: fonts.$1,
            body: fonts.$2,
            titles: heads,
          );
        }
      }
    }

    final top = _roundTop(insets);
    final largest = math.min(_maxCircle, width);
    for (final fonts in _fontSteps) {
      final heads = titles(fonts.$1);
      final room =
          screen.height - top - _circleGap - textHeight(fonts, heads) - bottom;
      if (room >= _minCircle) {
        return _Plan(
          round: true,
          art: math.min(room, largest).floorToDouble(),
          title: fonts.$1,
          body: fonts.$2,
          titles: heads,
        );
      }
    }
    // Не влезло и при самом мелком: кружок наименьший, текст прокрутится.
    final (font, body) = _fontSteps.last;
    return _Plan(
      round: true,
      art: _minCircle,
      title: font,
      body: body,
      titles: titles(font),
    );
  }

  /// Кружок начинается под строкой с «Пропустить».
  static double _roundTop(EdgeInsets insets) =>
      insets.top + Space.s8 + Sizes.touchMin + Space.s8;

  Widget _widePage(int i, _Plan plan, EdgeInsets insets,
          {required bool play}) =>
      SingleChildScrollView(
        padding: EdgeInsets.only(bottom: _bottomBlock + insets.bottom),
        child: Column(
          children: [
            SizedBox(
              height: plan.art,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  _art(_steps[i], play: play),
                  // «Шторка»: белый край со скруглением наезжает на картинку.
                  // Опущена на 2 точки ниже края картинки: край картинки
                  // ложится между пикселями экрана, и ровно под шторкой
                  // просвечивала полоска видео — на тёмном шаге 4 заметно
                  // (автор, 12.09.2026).
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: -_lipOverlap,
                    height: Radii.card + _lipOverlap,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: S.surfaceDefault,
                        borderRadius: BorderRadius.vertical(
                            top: Radius.circular(Radii.card)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: _textGap),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s20),
              child: _text(i, plan),
            ),
          ],
        ),
      );

  Widget _roundPage(int i, _Plan plan, EdgeInsets insets) =>
      SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.s20, _roundTop(insets), Space.s20,
            _bottomBlock + insets.bottom),
        child: Column(
          children: [
            ClipOval(
              child: SizedBox.square(
                dimension: plan.art,
                child: Image.asset(_steps[i].poster, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: _circleGap),
            _text(i, plan),
          ],
        ),
      );

  /// Клип шага или его кадр.
  Widget _art(_Step step, {required bool play}) {
    final frame = Image.asset(
      step.poster,
      fit: BoxFit.cover,
      alignment: step.focus,
      gaplessPlayback: true,
    );
    final clip = step.clip;
    if (clip == null || Motion.stilled(context)) return frame;
    return SheetVideo(
      asset: clip,
      poster: frame,
      play: play,
      alignment: step.focus,
    );
  }

  Widget _text(int i, _Plan plan) => Column(
        children: [
          Text(
            plan.titles[i],
            textAlign: TextAlign.center,
            style: plan.title.style.copyWith(color: InkMode.light.textDefault),
          ),
          const SizedBox(height: Space.s12),
          Text(
            typograph(_steps[i].body),
            textAlign: TextAlign.center,
            style: plan.body.style.copyWith(color: InkMode.light.textSubtle),
          ),
        ],
      );

  /// Точки: 8 в диаметре, шаг 16, текущая — чёрная.
  Widget _dots() => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _steps.length; i++) ...[
            if (i > 0) const SizedBox(width: Space.s8),
            AnimatedContainer(
              duration: Motion.reveal,
              width: Space.s8,
              height: Space.s8,
              decoration: BoxDecoration(
                color: i == _step ? S.surfaceActionPrimary : S.borderStrong,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      );
}

/// Шаг онбординга: тексты из макета и картинка к ним.
class _Step {
  const _Step(
    this.title,
    this.body, {
    required this.poster,
    this.clip,
    this.focus = Alignment.center,
  });

  final String title;
  final String body;

  /// Картинка шага. У шага с клипом — точный первый кадр клипа.
  final String poster;

  /// Клип шага, если он есть.
  final String? clip;

  /// Что держать в кадре, когда картинка режется по высоте.
  final Alignment focus;
}

/// Раскладка онбординга под экран.
class _Plan {
  const _Plan({
    required this.round,
    required this.art,
    required this.title,
    required this.body,
    required this.titles,
  });

  /// Кружок по центру вместо картинки во всю ширину.
  final bool round;

  /// Высота картинки или диаметр кружка.
  final double art;

  final FontStep title;
  final FontStep body;

  /// Заголовки шагов под эту ширину и кегль — с переносом без одинокого
  /// слова на последней строке.
  final List<String> titles;
}

/// Ступени кегля онбординга на мелких экранах — от макетного к мельче.
enum FontStep {
  title3xl,
  title2xl,
  bodyBase,
  bodySm;

  TextStyle get style => switch (this) {
        FontStep.title3xl => T.heading3xl,
        FontStep.title2xl => T.heading2xl,
        FontStep.bodyBase => T.bodyBase,
        FontStep.bodySm => T.bodySm,
      };
}
