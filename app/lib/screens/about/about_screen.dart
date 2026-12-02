// «О Городовых» — страница за кнопкой-вопросом на карте.
//
// **Макет:** `Service/Что это` (`404:3075`). Тексты авторские и выписаны
// из макета дословно — править их здесь нельзя, только в Figma и потом сюда.
//
// Это слой, а не экран: открывается поверх карты и закрывается крестиком
// слева сверху или системной «назад». Вкладка под ним не меняется.

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/app_data.dart';
import '../../ds/ds.dart';
import '../find/parts/sheet_video.dart';
import '../../data/analytics.dart';
import '../../telegram/telegram.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  /// Ссылка на личный телеграм автора. Уходит наружу, в приложение
  /// Telegram или в браузер, — внутренних переходов из текста нет.
  static final _telegram = Uri.parse('http://t.me/itiel');

  late final _link = TapGestureRecognizer()
    ..onTap = () {
      Analytics.link('telegram');
      // В Телеграме ссылку открывает он сам (`telegram/telegram.dart`).
      if (Telegram.openLink(_telegram)) return;
      launchUrl(_telegram, mode: LaunchMode.externalApplication);
    };

  /// Две обязательные ссылки внизу (02.10.2026). Политика — требование
  /// App Store: ссылка нужна и в карточке, и в самом приложении. Условия
  /// Яндекс Карт — требование бесплатного MapKit: «ссылка в разделе
  /// „О приложении“». Обе уходят наружу, в браузер.
  static final _privacy =
      Uri.parse('https://storage.yandexcloud.net/gorodovye/privacy.html');
  static final _mapsTerms = Uri.parse('https://yandex.ru/legal/maps_api/ru/');

  // ── жест тайного слоя ─────────────────────────────────────────────────
  //
  // Три касания фигурки зажигают слой и тем же жестом гасят
  // (`ds/patterns.md`, «Тайный слой»). Считаются только касания подряд:
  // пауза длиннее _betweenTaps — счёт с нуля, иначе слой включался бы у того,
  // кто просто трогает картинку в разные минуты.
  //
  // Отклик тихий: щелчок под пальцем и короткая строка под фигуркой
  // при включении. Гашение молчит. Ни экрана, ни плашки с кнопкой —
  // слой не событие, а состояние.
  static const _tapsNeeded = 3;
  static const _betweenTaps = Duration(milliseconds: 800);
  static const _messageStays = Duration(seconds: 2);

  int _taps = 0;
  DateTime? _lastTap;
  String? _message;
  Timer? _hideMessage;

  void _tapFigure() {
    final now = DateTime.now();
    final last = _lastTap;
    _taps =
        (last != null && now.difference(last) <= _betweenTaps) ? _taps + 1 : 1;
    _lastTap = now;
    if (_taps < _tapsNeeded) return;
    _taps = 0;
    _lastTap = null;

    final data = AppData.of(context);
    final on = !data.secretLayer;
    data.toggleSecretLayer();
    HapticFeedback.selectionClick();
    _hideMessage?.cancel();
    // Включение — короткая строка, выключение молчит: человек уже знает,
    // что сделал (`ds/patterns.md`, «Тайный слой»).
    setState(() => _message = on ? 'Тайное видно' : null);
    if (!on) return;
    _hideMessage = Timer(_messageStays, () {
      if (mounted) setState(() => _message = null);
    });
  }

  @override
  void dispose() {
    _hideMessage?.cancel();
    _link.dispose();
    super.dispose();
  }

  /// Сторона фигурки — из макета `404:3075`.
  static const _figureSide = 300.0;

  /// Городовой на странице: обычный и тайный. Ключ обязателен — по нему
  /// `AnimatedSwitcher` понимает, что клип сменился, и заводит перетекание.
  Widget _figure(bool secret) {
    final name = secret ? 'about-secret' : 'about';
    return SheetVideo(
      key: ValueKey(name),
      asset: 'assets/figures/$name.mp4',
      poster: Image(
        image: AssetImage('assets/figures/$name.first.webp'),
        fit: BoxFit.cover,
        gaplessPlayback: true,
      ),
    );
  }

  // ── тексты экрана, ds/screens/service.md ──────────────────────────────

  static const _intro =
      '«Городовые» — это некоммерческое приложение про исследование Москвы. '
      'На карте живут персонажи — памятники, детали фасадов, статуэтки. '
      'Как домовые, только в городе. Ты листаешь карту, находишь их вживую '
      'и собираешь свой альбом находок.';

  static const _aloneTitle = 'Один человек';
  static const _alone = '«Городовых» делаю я одна, чтобы делиться радостью '
      'маленьких открытий в городе с теми, кому это тоже интересно.';

  static const _realTitle = 'Места настоящие';
  static const _real = 'Все места я обошла, выбрала и сфотографировала сама. '
      'ИИ помогает мне вайбкодить и создавать картинки, '
      'но тексты — человеческие.';

  static const _writeTitle = 'Пиши';
  static const _write = 'Если что-то не работает, хочешь предложить место '
      'или просто сказать что угодно, пиши в телеграм';
  static const _handle = '@itiel';

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final body = T.bodyBase.copyWith(color: InkMode.light.textSubtle);

    return ColoredBox(
      color: S.surfaceDefault,
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              // Поля из макета: 20 по бокам, 48 снизу, между блоками 24.
              padding: EdgeInsets.fromLTRB(
                  Space.s20, insets.top, Space.s20, Space.s48 + insets.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Городовой с автором движется — клип на белом, фоне этой
                  // страницы, и точный первый кадр под ним, пока он
                  // заводится (автор 11.09.2026, «с автором — это
                  // О городовых»). Раньше тут стояла сборка из картинки
                  // и детали поверх неё.
                  Align(
                    child: Stack(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _tapFigure,
                          child: SizedBox.square(
                            dimension: _figureSide,
                            // Клипы меняются размером и прозрачностью:
                            // уходящий уменьшается и тает, приходящий
                            // вырастает из прозрачности (автор, 28.09.2026).
                            // Доля 0.8, кривая и длительность — готовый приём
                            // появления из ДС (`Motion.appearFrom`), своих
                            // чисел здесь не заводим.
                            child: AnimatedSwitcher(
                              duration: Motion.reveal,
                              switchInCurve: Motion.easeReveal,
                              switchOutCurve: Motion.easeReveal,
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  // Уходящий клип `AnimatedSwitcher` играет тем
                                  // же переходом задом наперёд — он сам собой
                                  // уменьшается до 0.8 и гаснет.
                                  scale: animation.drive(Tween<double>(
                                      begin: Motion.appearFrom, end: 1)),
                                  child: child,
                                ),
                              ),
                              layoutBuilder: (current, previous) => Stack(
                                fit: StackFit.expand,
                                children: [
                                  ...previous,
                                  if (current != null) current,
                                ],
                              ),
                              child: _figure(AppData.of(context).secretLayer),
                            ),
                          ),
                        ),
                        // Отклик на жест: строка проявляется и уходит сама.
                        // Стоит поверх нижнего края картинки — фигурка до него
                        // не доходит, — и места в колонке не занимает: текст
                        // ниже не прыгает, а зазор до заголовка честные 12
                        // (автор, 01.10.2026: «картинка ведь на самом деле не
                        // упирается в край»). Нажатия пропускает к фигурке.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: _message == null ? 0 : 1,
                              duration: Motion.toastOut,
                              curve: Motion.easeOut,
                              child: Text(
                                _message ?? '',
                                textAlign: TextAlign.center,
                                style: T.bodySm
                                    .copyWith(color: InkMode.light.textMuted),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Картинка — квадрат с полем вокруг фигурки, поэтому
                  // зазор меньше обычных 24 между блоками.
                  const SizedBox(height: Space.s12),
                  Text('О Городовых',
                      style: T.heading3xl
                          .copyWith(color: InkMode.light.textDefault)),
                  const SizedBox(height: Space.s24),
                  Text(typograph(_intro), style: body),
                  const SizedBox(height: Space.s24),
                  _block(_aloneTitle, Text(typograph(_alone), style: body)),
                  const SizedBox(height: Space.s24),
                  _block(_realTitle, Text(typograph(_real), style: body)),
                  const SizedBox(height: Space.s24),
                  _block(
                    _writeTitle,
                    Text.rich(TextSpan(
                      style: body,
                      children: [
                        TextSpan(text: '${typograph(_write)}$nbsp'),
                        // Подчёркивание обязательно: цвет ссылки против
                        // соседнего текста не дотягивает до 3:1, и одной
                        // краской ссылку не отличить (`ds/patterns.md`).
                        TextSpan(
                          text: _handle,
                          recognizer: _link,
                          style: body.copyWith(
                            color: S.textLink,
                            decoration: TextDecoration.underline,
                            decorationColor: S.textLink,
                          ),
                        ),
                        const TextSpan(text: '.'),
                      ],
                    )),
                  ),
                  const SizedBox(height: Space.s48),
                  _footerLink('Политика конфиденциальности', _privacy),
                  const SizedBox(height: Space.s8),
                  _footerLink('Условия использования Яндекс Карт', _mapsTerms),
                  // Стенд: сброс к первому запуску. В продуктовой сборке
                  // `kStand` — константа `false`, и кнопки нет вовсе.
                  if (kStand) ...[
                    const SizedBox(height: Space.s48),
                    Align(
                      child: DsButton(
                        label: 'Стенд: сбросить к первому запуску',
                        type: DsButtonType.secondary,
                        size: DsButtonSize.sm,
                        onPressed: AppData.of(context).reset,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // «Назад» слева сверху: на 12 ниже системной строки (56 при
          // строке 44). По макету (`434:6660`) — стрелка влево на белой
          // кнопке с обводкой, а не крестик: текст скроллится под ней,
          // и призрачная кнопка на тексте терялась бы.
          Positioned(
            left: Space.s16,
            top: insets.top + Space.s12,
            child: DsIconButton(
              icon: DsIconName.arrowLeft,
              type: DsIconButtonType.secondary,
              size: DsIconButtonSize.sm,
              onPressed: widget.onClose,
            ),
          ),
        ],
      ),
    );
  }

  /// Служебная ссылка внизу: мельче и тише текста страницы, но
  /// с подчёркиванием — одной краской ссылку не отличить (`ds/patterns.md`).
  Widget _footerLink(String label, Uri to) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Analytics.link(to == _privacy ? 'политика' : 'условия карт');
          if (Telegram.openLink(to)) return;
          launchUrl(to, mode: LaunchMode.externalApplication);
        },
        child: Padding(
          // Палец промахивается мимо строки в 14 px — добираем высоту.
          padding: const EdgeInsets.symmetric(vertical: Space.s4),
          child: Text(label,
              style: T.bodySm.copyWith(
                color: InkMode.light.textMuted,
                decoration: TextDecoration.underline,
                decorationColor: InkMode.light.textMuted,
              )),
        ),
      );

  Widget _block(String title, Widget text) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: T.headingXl.copyWith(color: InkMode.light.textDefault)),
          const SizedBox(height: Space.s8),
          text,
        ],
      );
}
