// Служебные экраны отказа: геолокация и камера.
//
// **Макеты:** `Service/Гео запрещено` (`401:2635`), `Service/Камера
// запрещена` (`401:2658`). Тексты авторские и выписаны из макета дословно —
// править их здесь нельзя, только в Figma и потом сюда.
//
// Полный экран, а не плашка: без доступа раздел не работает, и человеку
// надо объяснить, зачем доступ нужен. **У отказа всегда второй выход** —
// листать карту руками или вернуться к ней (`ds/screens/service.md`).
//
// Фигурки пока картинками из макета; клипы автор сгенерирует позже
// (11.09.2026), тогда сюда встанет `SheetVideo` с первым кадром, как
// в «О Городовых».

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../ds/ds.dart';

class ServiceScreen extends StatelessWidget {
  const ServiceScreen._({
    super.key,
    required this.figure,
    required this.title,
    required this.body,
    required this.escape,
    required this.onSettings,
    required this.onEscape,
  });

  /// «Не видим, где ты».
  factory ServiceScreen.geo({
    Key? key,
    required VoidCallback? onSettings,
    required VoidCallback onEscape,
  }) =>
      ServiceScreen._(
        key: key,
        figure: 'assets/figures/service-geo.webp',
        title: 'Не видим, где ты',
        body: 'Без геолокации не поймём, каких городовых показать рядом. '
            'Карту можно листать и так — просто придётся искать глазами.',
        escape: 'Листать карту без геолокации',
        onSettings: onSettings,
        onEscape: onEscape,
      );

  /// «Камера выключена».
  factory ServiceScreen.camera({
    Key? key,
    required VoidCallback onSettings,
    required VoidCallback onEscape,
  }) =>
      ServiceScreen._(
        key: key,
        figure: 'assets/figures/service-camera.webp',
        title: 'Камера выключена',
        body: 'Снимать городовых — необязательная часть. Находку можно '
            'отметить и без камеры, а доступ включить когда захочется.',
        escape: 'Вернуться к карте',
        onSettings: onSettings,
        onEscape: onEscape,
      );

  static const settings = 'Открыть настройки';

  final String figure;
  final String title;
  final String body;
  final String escape;
  /// Открыть настройки. `null` — открыть их нечем (Телеграм без своей
  /// геолокации, `Location.canOpenSettings`), и кнопки нет вовсе:
  /// нерабочая кнопка хуже отсутствующей.
  final VoidCallback? onSettings;
  final VoidCallback onEscape;

  /// Фигурка в макете — 220.
  static const _figureSide = 220.0;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    // Экран белый: значки системной строки тёмные.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Color(0x00000000),
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Color(0x00000000),
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: ColoredBox(
        color: S.surfaceDefault,
        child: Padding(
          padding: EdgeInsets.only(top: insets.top, bottom: insets.bottom),
          child: Column(
            children: [
              Expanded(
                // Текст крупным кеглем на узком экране может не влезть —
                // тогда он листается, а кнопки остаются на месте.
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: Space.s24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              figure,
                              width: _figureSide,
                              height: _figureSide,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(height: Space.s24),
                            Text(
                              typograph(title),
                              textAlign: TextAlign.center,
                              style: T.heading3xl
                                  .copyWith(color: InkMode.light.textDefault),
                            ),
                            const SizedBox(height: Space.s24),
                            Text(
                              typograph(body),
                              textAlign: TextAlign.center,
                              style: T.bodyBase
                                  .copyWith(color: InkMode.light.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                // Поля блока действий из макета: 16 по бокам, 24 сверху и снизу.
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.s16, vertical: Space.s24),
                child: Column(
                  children: [
                    if (onSettings case final open?) ...[
                      DsButton(
                        label: settings,
                        expand: true,
                        onPressed: open,
                      ),
                      const SizedBox(height: Space.s8),
                    ],
                    DsButton(
                      label: escape,
                      type: DsButtonType.ghost,
                      expand: true,
                      onPressed: onEscape,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
