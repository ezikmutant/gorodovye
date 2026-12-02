// Проверки тайного слоя.
//
// Слой один на всё приложение: жест на «О городовых» зажигает его и гасит,
// при включённом видно значок на маркере и блок тайного текста в шторке
// (`ds/patterns.md`, раздел «Тайный слой»).
//
// Тайного текста в снапшоте пока нет — контент заводит автор. Поэтому
// блок и значок проверяются как виджеты, на выдуманных блоках: проверяем
// раскладку и условие показа, а не чужие тексты.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/content.dart';
import 'package:gorodovye/data/app_data.dart';
import 'package:gorodovye/ds/ds.dart';
import 'package:gorodovye/screens/about/about_screen.dart';
import 'package:gorodovye/screens/find/parts/secret_block.dart';
import 'package:gorodovye/screens/find/parts/sheet_video.dart';

import 'fonts.dart';

const _blocks = [
  StoryBlock(kind: StoryKind.paragraph, spans: [StorySpan(text: 'тайная строка')]),
];

Widget _wrap(Widget child, {Size size = const Size(375, 812)}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: true),
        child: DsInk(mode: InkMode.light, child: child),
      ),
    );

void main() {
  setUpAll(loadDsFonts);

  testWidgets('блок тайного: сова, заголовок, текст и полоска снизу',
      (tester) async {
    await tester.pumpWidget(_wrap(const Center(
      child: SizedBox(
        width: 343,
        child: SecretBlock(title: 'Заголовок тайного', blocks: _blocks),
      ),
    )));

    expect(find.byType(SecretOwl), findsOneWidget);
    expect(find.text('Заголовок тайного'), findsOneWidget);
    expect(find.text('тайная строка'), findsOneWidget);

    // Полоска — нижняя граница блока, а не отдельный разделитель.
    final box = tester.widget<Container>(find.descendant(
        of: find.byType(SecretBlock), matching: find.byType(Container)));
    final border = (box.decoration as BoxDecoration).border as Border;
    expect(border.bottom.color, S.borderStrong);
  });

  testWidgets('без заголовка блок начинается сразу с текста', (tester) async {
    await tester.pumpWidget(_wrap(const Center(
      child: SizedBox(width: 343, child: SecretBlock(title: '', blocks: _blocks)),
    )));
    expect(find.text('тайная строка'), findsOneWidget);
    expect(find.byType(SecretOwl), findsOneWidget);
  });

  testWidgets('значок совы на маркере — только с включённым слоем',
      (tester) async {
    for (final type in [DsMarkerType.fresh, DsMarkerType.found]) {
      await tester.pumpWidget(_wrap(Center(child: DsMapMarker(type: type))));
      expect(find.byType(SecretOwl), findsNothing,
          reason: 'слой выключен — значка нет ни у кого');

      await tester.pumpWidget(
          _wrap(Center(child: DsMapMarker(type: type, secret: true))));
      // Значок встречается трижды: само тело маркера и два слоя тени,
      // которые рисуют его силуэт (`DsMapMarker._silhouette`).
      expect(find.byType(SecretOwl), findsWidgets);
    }
  });

  testWidgets('три касания фигурки на «О городовых» зажигают и гасят тайное',
      (tester) async {
    await tester.pumpWidget(_wrap(AppDataHost(
      ready: const Snapshot(version: 0, gorodovye: []),
      child: AboutScreen(onClose: () {}),
    )));
    await tester.pumpAndSettle();

    // Одно и два касания не считаются: слой не включается ненароком.
    await tester.tap(find.byType(SheetVideo));
    await tester.tap(find.byType(SheetVideo));
    await tester.pump();
    expect(find.text('Тайное видно'), findsNothing);

    await tester.tap(find.byType(SheetVideo));
    await tester.pump();
    expect(find.text('Тайное видно'), findsOneWidget);

    // С включённым слоем на странице стоит тайный клип, а не обычный.
    // Ждём конца перетекания: пока оно идёт, оба клипа в дереве —
    // уходящий гаснет поверх приходящего.
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('about-secret')), findsOneWidget);
    expect(find.byKey(const ValueKey('about')), findsNothing);

    // Тот же жест гасит — и гасит молча: сообщение уходит, нового нет.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byType(SheetVideo));
    }
    await tester.pumpAndSettle();
    expect(find.text('Тайное видно'), findsNothing);
    // И фигурка вернулась обычная.
    expect(find.byKey(const ValueKey('about')), findsOneWidget);
    expect(find.byKey(const ValueKey('about-secret')), findsNothing);
  });

  testWidgets('ссылка в тайном тексте нажимается', (tester) async {
    // Автор завела ссылки в тайных текстах 28.09.2026. До этого ссылка
    // была только покрашена и подчёркнута: выглядела нажимаемой, но
    // палец на ней ничего не делал.
    const withLink = [
      StoryBlock(kind: StoryKind.paragraph, spans: [
        StorySpan(text: 'Подробнее — '),
        StorySpan(text: 'Юнити', href: 'https://unity-wod-serial.ru/'),
      ]),
    ];
    await tester.pumpWidget(
        _wrap(const SecretBlock(title: '', blocks: withLink)));

    final rich = tester.widget<Text>(find.byType(Text).last);
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    final link = spans.firstWhere((s) => s.text == 'Юнити');
    final plain = spans.firstWhere((s) => s.text == 'Подробнее — ');

    expect(link.recognizer, isNotNull, reason: 'по ссылке можно нажать');
    expect(plain.recognizer, isNull, reason: 'обычный текст жест не ловит');
    expect(link.style?.decoration, TextDecoration.underline,
        reason: 'подчёркивание — сам признак ссылки, не оформление');
  });
}
