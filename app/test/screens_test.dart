// Проверки боевых экранов.
//
// Учебная директива `directive_screens.md` тестов не требует вовсе — она
// проверяет экран глазами и растягиванием окна. Для веба этого мало, а для
// телефона мало вдвойне: окно там не тянут, зато экран бывает узким, текст
// увеличенным, а сверху и снизу у системы свои поля. Проверяем то, что
// глазами на одном размере не видно.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart' show CameraImage;
// Подменяем нативный слой, оставляя настоящий CameraController.
// ignore: depend_on_referenced_packages
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/app_data.dart';
import 'package:gorodovye/data/network.dart';
import 'package:gorodovye/data/content.dart';
import 'package:gorodovye/data/finds.dart';
import 'package:gorodovye/screens/find/find_sheet.dart';
import 'package:gorodovye/ds/ds.dart';
import 'package:gorodovye/screens/ar/ar_screen.dart';
import 'package:gorodovye/screens/collection/collection_screen.dart';
import 'package:gorodovye/screens/collection/parts/find_card.dart';
import 'package:gorodovye/screens/onboarding/onboarding_screen.dart';
import 'package:gorodovye/screens/map/parts/about_button.dart';
import 'package:gorodovye/screens/registry.dart';
import 'package:gorodovye/screens/shell.dart';

import 'fonts.dart';
import 'finders.dart';

/// Обернуть экран так, как его видит приложение, и задать поля системы.
///
/// `AppDataHost` здесь не для галочки: экран читает **настоящий снапшот**
/// из `assets/snapshot/`, тот же, что уезжает на телефон. Подсунуть сюда
/// выдуманный набор значило бы проверять раскладку на ровных именах —
/// а ломается она ровно на неровных, «Горгулье, которая боится высоты».
///
/// `ready` — для проверок, которым нужен не состав альбома, а заведомо
/// длинное или короткое имя (`snapshotNamed`). По умолчанию боевой.
Widget onPhone(Widget screen,
        {EdgeInsets insets = EdgeInsets.zero,
        FindsScenario scenario = FindsScenario.usual,
        Snapshot? ready,
        bool disableAnimations = true,
        TextScaler textScaler = TextScaler.noScaling,
        Size size = const Size(375, 812)}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        // **Размер экрана обязателен.** `MediaQueryData()` без него отдаёт
        // `Size.zero`, и всё, что считается от высоты экрана, выходит
        // бессмыслицей: шторка получала долю 0.1 вместо 0.9 и оказывалась
        // высотой в сто пикселей. Тесты при этом не падали — они мерили
        // то, что выше ста пикселей, и туда попадала шапка.
        //
        // Та же грабля, что была с нулевыми системными полями: проверка
        // на экране, которого не бывает, ничего не проверяет.
        // `disableAnimations`: фигурки в альбоме **дышат**, и дыхание
        // бесконечное — `pumpAndSettle` ждал бы тишины на экране вечно.
        // Системное «уменьшить движение» дыхание честно выключает, так что
        // тест проверяет раскладку в том виде, в каком её видит человек
        // с этой настройкой. Просадку карточки флаг не трогает.
        data: MediaQueryData(
          size: size,
          padding: insets,
          disableAnimations: disableAnimations,
          textScaler: textScaler,
        ),
        child: AppDataHost(
            ready: ready ?? snapshot, scenario: scenario, child: screen),
      ),
    );

/// Настоящий снапшот, прочитанный один раз на весь файл.
late Snapshot snapshot;

class _LifecycleCamera extends CameraPlatform {
  var opened = 0;
  var released = 0;
  final settings = <MediaSettings>[];
  final captureLocks = <DeviceOrientation>[];
  final orientations =
      StreamController<DeviceOrientationChangedEvent>.broadcast();
  final _error = Completer<CameraErrorEvent>();

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(
          name: 'test-back',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
        CameraDescription(
          name: 'test-front',
          lensDirection: CameraLensDirection.front,
          sensorOrientation: 90,
        ),
      ];

  @override
  Future<int> createCameraWithSettings(
      CameraDescription description, MediaSettings mediaSettings) async {
    settings.add(mediaSettings);
    return ++opened;
  }

  @override
  Future<void> initializeCamera(int cameraId,
      {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(CameraInitializedEvent(
          cameraId, 1280, 720, ExposureMode.auto, true, FocusMode.auto, true));

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      Stream.fromFuture(_error.future);

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      orientations.stream;

  @override
  Future<void> lockCaptureOrientation(
      int cameraId, DeviceOrientation orientation) async {
    captureLocks.add(orientation);
  }

  @override
  Widget buildPreview(int cameraId) =>
      const SizedBox(key: ValueKey('camera-preview'));

  @override
  Future<void> dispose(int cameraId) async => released++;
}

/// Тот же снапшот, но у всех городовых одно и то же имя.
///
/// Нужен там, где проверяется **свойство раскладки**, а не контент:
/// «ряд равняется по длинному имени». Поймать это на настоящем наборе
/// нельзя — состав меняется, стоит автору завести городового, и в один
/// день все ряды случайно выходят одной высоты (28.09.2026: после двух
/// новых карточек в каждом ряду оказалось по одному двухстрочному имени,
/// и проверка «высоты разные» упала на целой раскладке).
///
/// Читается настоящий `content.json`, подменяется одно поле `name` —
/// всё остальное, включая постеры и размеры фигурок, остаётся боевым.
Future<Snapshot> snapshotNamed(String name) =>
    Snapshot.load(_RenamedBundle(name));

class _RenamedBundle extends CachingAssetBundle {
  _RenamedBundle(this.name);

  final String name;

  @override
  Future<ByteData> load(String key) async {
    final data = await rootBundle.load(key);
    if (!key.endsWith('content.json')) return data;
    final content = jsonDecode(utf8.decode(data.buffer.asUint8List()))
        as Map<String, dynamic>;
    for (final g in content['gorodovye'] as List) {
      (g as Map<String, dynamic>)['name'] = name;
    }
    return ByteData.sublistView(
        Uint8List.fromList(utf8.encode(jsonEncode(content))));
  }
}

/// Дождаться снапшота: он читается из ассетов, то есть асинхронно.
///
/// `pumpAndSettle` крутит кадры, но не отпускает очередь ввода-вывода —
/// без `runAsync` экран так и остался бы в состоянии загрузки, и все
/// проверки мерили бы скелетон.
Future<void> settleWithSnapshot(WidgetTester tester) async {
  await tester.pumpAndSettle();
}

/// Высота ряда и высота имени на альбоме, где всех городовых зовут одинаково.
///
/// Возвращает пару, потому что проверяется их разница: насколько вырос ряд
/// против того, насколько выросло имя.
Future<({double row, double name})> _rowAndName(
    WidgetTester tester, String name) async {
  // Сносим прежнее дерево: `AppDataHost` читает снапшот один раз, при
  // рождении, и на подменённый `ready` в том же дереве не отзовётся —
  // второй замер молча повторил бы первый.
  await tester.pumpWidget(const SizedBox.shrink());
  final ready = await tester.runAsync(() => snapshotNamed(name));
  await tester.pumpWidget(onPhone(const CollectionScreen(), ready: ready!));
  await settleWithSnapshot(tester);
  expect(tester.takeException(), isNull, reason: 'ячейка не переполняется');
  final card = find.byType(FindCard).first;
  return (
    row: tester.getRect(card).height,
    name: tester
        .getRect(find.descendant(of: card, matching: find.byType(Text)).first)
        .height,
  );
}

/// Заголовок экрана, а не вкладка таб-бара: слово «Находки» на экране
/// встречается трижды — крупно сверху и дважды в таб-баре (по разу на
/// чернильный слой). Отличаем по кеглю заголовка.
final screenTitle = find.byWidgetPredicate(
    (w) => w is Text && w.data == 'Находки' && w.style?.fontSize == 40);

void main() {
  setUpAll(loadDsFonts);

  // Снапшот читается по-настоящему, из тех же ассетов, что едут в сборку.
  // Читается один раз: файл один и тот же, а чтение на каждый тест —
  // просто время.
  setUpAll(() async {
    snapshot = await Snapshot.load();
  });

  for (final (tab, screen) in [(DsTab.map, 'Карта'), (DsTab.finds, 'Находки')]) {
    testWidgets('$screen: крестик сбрасывает две выбранные коллекции',
        (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(onPhone(
        AppShell(initialTab: tab),
        scenario: FindsScenario.all,
      ));
      await settleWithSnapshot(tester);

      final filters = find.byWidgetPredicate(
        (widget) =>
            widget is DsIconButton && widget.icon == DsIconName.slidersHorizontal,
      );
      await tester.tap(filters);
      await tester.pumpAndSettle();

      final panel = find.byType(DsFilterPanel);
      final reset = find.descendant(
        of: panel,
        matching: find.byWidgetPredicate(
          (widget) => widget is DsIcon && widget.name == DsIconName.x,
        ),
      );
      final chips = find.descendant(of: panel, matching: find.byType(DsChip));
      expect(tester.widgetList<DsChip>(chips).length, greaterThanOrEqualTo(2));
      final labels = tester
          .widgetList<DsChip>(chips)
          .take(2)
          .map((chip) => chip.label)
          .toList();

      expect(reset, findsNothing);
      await tester.tap(find.widgetWithText(DsChip, labels.first));
      await tester.pumpAndSettle();
      expect(reset, findsNothing);
      await tester.tap(find.widgetWithText(DsChip, labels.last));
      await tester.pumpAndSettle();
      expect(reset, findsOneWidget);

      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(reset, findsNothing);
      expect(tester.widgetList<DsChip>(chips).where((chip) => chip.selected),
          isEmpty);
      expect(tester.widget<DsIconButton>(filters).dot, isFalse);
    });
  }

  testWidgets('экран уступает место системным полям', (tester) async {
    // Главное отличие боевого экрана от песочницы. Сверху у телефона часы
    // и вырез, снизу полоска жеста — влезть под них значит спрятать
    // заголовок под часами. Числом это не задать: у каждой модели поля свои.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const insets = EdgeInsets.only(top: 59, bottom: 34);
    await tester.pumpWidget(onPhone(const CollectionScreen(), insets: insets));
    await settleWithSnapshot(tester);

    final title = tester.getRect(screenTitle);
    expect(title.top, greaterThanOrEqualTo(insets.top),
        reason: 'заголовок не должен залезать под часы');
  });

  testWidgets('сетка считается от ширины экрана, а не от 375', (tester) async {
    // В песочнице колонка была прибита числом 163.5 — там экран всегда 375.
    // На телефонах ширина разная, и прибитое число даёт либо щель справа,
    // либо переполнение. Проверяем на узком и на широком.
    Future<double> columnWidth(double screen) async {
      tester.view.physicalSize = Size(screen, 812);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
          onPhone(const CollectionScreen(), size: Size(screen, 812)));
      await settleWithSnapshot(tester);
      // Мерим карточку, а не текст в ней: у текста своя ширина по буквам,
      // и она от ширины экрана не зависит вовсе.
      return tester.getRect(find.byType(FindCard).first).width;
    }

    addTearDown(tester.view.reset);
    final narrow = await columnWidth(320);
    final wide = await columnWidth(430);

    expect(wide, greaterThan(narrow),
        reason: 'колонка обязана расти вместе с экраном');
    // И ни на одной ширине раскладка не переполняется.
    expect(tester.takeException(), isNull);
  });

  testWidgets('счётчик находок полностью помещается при крупном тексте',
      (tester) async {
    const size = Size(393, 852);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(onPhone(
      const CollectionScreen(),
      size: size,
      insets: const EdgeInsets.only(top: 54, bottom: 34),
      textScaler: TextScaler.linear(3),
    ));
    await settleWithSnapshot(tester);

    final counter = find.textContaining(RegExp(r'^\d+ городов'));
    final paragraph = tester.renderObject<RenderParagraph>(counter);
    final fullSize = paragraph.getDryLayout(
        BoxConstraints.tightFor(width: paragraph.size.width));
    expect(paragraph.size.height, closeTo(fullSize.height, 0.01));
    expect(tester.getRect(screenTitle).bottom,
        lessThan(tester.getRect(counter).top));
    expect(tester.getRect(counter).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(FindCard).first).top));
    expect(tester.takeException(), isNull);
  });

  for (final (size, insets) in const [
    (Size(393, 852), EdgeInsets.only(top: 54, bottom: 34)),
    (Size(320, 568), EdgeInsets.only(top: 20)),
  ]) {
    testWidgets('крупная подсказка камеры выше всех кнопок на ${size.width}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const feed = ColoredBox(color: Color(0xFF333333));
      final hint = find.textContaining('Поблизости нет городовых.');
      Future<void> showCamera(TextScaler scaler) async {
        await tester.pumpWidget(onPhone(
          ArScreen(onClose: () {}, debugFeed: feed),
          size: size,
          insets: insets,
          textScaler: scaler,
        ));
        await tester.pump();
      }

      await showCamera(TextScaler.noScaling);
      final normalFrame = tester.getRect(find.byWidget(feed));
      final normalHint = tester.getRect(hint);

      await showCamera(TextScaler.linear(3));
      final hintRect = tester.getRect(hint);
      final frame = tester.getRect(find.byWidget(feed));
      expect(frame, normalFrame);
      expect(frame.width, size.width);
      expect(frame.width / frame.height, closeTo(3 / 4, 0.0001));
      final paragraph = tester.renderObject<RenderParagraph>(hint);
      expect(paragraph.textScaler.scale(paragraph.text.style!.fontSize!),
          3 * T.bodyBase.fontSize!);
      expect(hintRect.height, greaterThan(normalHint.height));
      for (final icon in [DsIconName.image, DsIconName.camera, DsIconName.rotate]) {
        final button = find.byWidgetPredicate(
            (widget) => widget is DsIconButton && widget.icon == icon);
        expect(hintRect.bottom, lessThan(tester.getRect(button).top));
        expect(button.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('последний ряд не прячется под таб-баром', (tester) async {
    // Таб-бар плавает поверх сетки. Если не оставить под него места,
    // последняя находка окажется наполовину под ним, и это заметят
    // только те, у кого находок чётное число.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Оболочку целиком, а не экран: таб-бар живёт в ней, и проверять
    // надо ту сборку, которая работает у человека.
    //
    // С настоящими врезками, а не на голом экране: системная панель снизу
    // 48 точек — столько на Galaxy S25 занимает трёхкнопочная навигация.
    // Без неё этот тест проходил и на сломанном резерве.
    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);

    final scroll = find.byType(Scrollable).first;
    await tester.drag(scroll, const Offset(0, -600));
    await tester.pumpAndSettle();

    final navbar = tester.getRect(find.byType(DsNavbar));
    // Последняя карточка, а не карточка с известным именем: состав альбома
    // приходит из снапшота и меняется, когда автор заводит городового.
    // Тест обязан проверять раскладку, а не помнить содержимое.
    final cards = find.byType(FindCard);
    final last = tester.getRect(cards.at(tester.widgetList(cards).length - 1));
    // Не «не заезжает», а «отступает»: раньше здесь стояло `<=`, и оно
    // проходило при нулевом зазоре — карточка упиралась в таб-бар вплотную.
    // Допуск в пиксель: высота ячейки дробная, и точное сравнение
    // спотыкается на единице в пятнадцатом знаке, а не на раскладке.
    expect(navbar.top - last.bottom, greaterThanOrEqualTo(Space.s16 - 1),
        reason: 'между последней находкой и таб-баром нужен воздух');
  });

  testWidgets('ряд равняется по длинному имени, а не по числу строк',
      (tester) async {
    // Правило автора: высоту ряда задаёт контент. Поэтому ни резерва под
    // фиксированное число строк, ни обрезки: имя в три строки должно
    // растянуть ряд, а не переполнить ячейку и не уехать в многоточие.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(onPhone(const CollectionScreen()));
    await settleWithSnapshot(tester);
    expect(tester.takeException(), isNull, reason: 'ячейка не переполняется');

    // Имена берём не по списку: состав альбома приходит из снапшота
    // и меняется, стоит автору завести городового. Проверяем свойство
    // раскладки, а не содержимое — иначе тест ломается от правки контента,
    // хотя раскладка цела.
    final cards = find.byType(FindCard);
    final boxes = [
      for (var i = 0; i < tester.widgetList(cards).length; i++)
        tester.getRect(cards.at(i)),
    ];
    expect(boxes.length, greaterThan(3),
        reason: 'на экране видно хотя бы два ряда');

    // Ряд — карточки с одинаковым верхом.
    final rows = <double, List<Rect>>{};
    for (final b in boxes) {
      rows.putIfAbsent(b.top, () => []).add(b);
    }

    for (final row in rows.values) {
      if (row.length < 2) continue;
      expect(row[1].height, row[0].height,
          reason: 'соседка добирает высоту ряда');
    }

    // Высота не прибита. Проверяем это не на составе альбома, а на самой
    // раскладке: тот же экран с коротким именем у всех и с длинным у всех.
    // Если бы место резервировалось под фиксированное число строк, ряд
    // не менялся бы вовсе; если бы имя обрезалось — не менялось бы имя.
    final short = await _rowAndName(tester, 'Ёж');
    final long = await _rowAndName(tester, 'Горгулья, которая боится высоты');

    expect(long.name, greaterThan(short.name),
        reason: 'длинное имя переносится, а не уезжает в многоточие');
    expect(long.row - short.row, closeTo(long.name - short.name, 1),
        reason: 'ряд вырос ровно на имя: ни резерва под строки, ни обрезки');
  });

  testWidgets('цифры оттиска ложатся на белое и не трогают имя',
      (tester) async {
    // Правило автора 2026-09-09: «буквы должны лежать на белом — на
    // картинку тоже не прикольно заезжает, не только на текст».
    //
    // Отсюда два условия сразу. Снизу — имя: цифры обязаны остаться
    // выше него. Сверху — сама фигурка: цифры ставятся **ниже** её
    // непрозрачных пикселей, а где они кончаются, у каждого городового
    // своё (`figureBox` из снапшота). Рамка оттиска при этом спокойно
    // заходит на городового: он остаётся печатью в паспорте, читаемыми
    // должны быть только числа.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(onPhone(const CollectionScreen()));
    await settleWithSnapshot(tester);

    final cards = find.byType(FindCard);
    expect(cards, findsWidgets);

    for (var i = 0; i < tester.widgetList(cards).length; i++) {
      final card = cards.at(i);
      final name = tester.widget<FindCard>(card).name;
      final box = tester.getRect(card);
      final stamp = tester.getRect(
          find.descendant(of: card, matching: find.byType(DsInkStamp)));
      final nameTop =
          tester.getRect(find.descendant(of: card, matching: findText(name)));

      // Поворот до ±12° `getRect` отдаёт перенесёнными углами, но
      // **середина** от поворота не съезжает: вращение идёт вокруг неё.
      // Поэтому меряем именно центр, а не край.
      final centre = stamp.center.dy - box.top;

      final who = snapshot.gorodovye.firstWhere((g) => g.name == name);
      final figureFloor = Space.s4 + who.figureBottom * box.width;
      // Допуск 6, и он не от лени. Карточка живёт внутри `DsTilt`,
      // а тот держит перспективную матрицу даже в покое: `getRect`
      // отдаёт координаты, прошедшие через неё, и они гуляют на
      // несколько точек. Плюс доля из снапшота округлена до четвёртого
      // знака. Полосу это не размывает: при старом правиле — общая
      // полоса на всех, 0.538…0.685 квадрата — центр оказывался бы
      // около сотни при низе фигурки 163, то есть мимо на шестьдесят.
      expect(centre, greaterThanOrEqualTo(math.min(figureFloor, box.width) - 6),
          reason: '$name: цифры выше низа фигурки — центр $centre '
              'при низе $figureFloor');

      expect(stamp.center.dy, lessThan(nameTop.top),
          reason: '$name: цифры заехали на имя');
    }
  });

  testWidgets('два пустых состояния не путаются между собой', (tester) async {
    // Разница не косметическая. Пустой альбом — начало игры, и правильный
    // ответ позвать в город. Пустой фильтр — тупик внутри уже собранного
    // альбома: находки есть, их спрятал фильтр, звать никуда не надо
    // (`ds/patterns.md`). Кнопка во втором случае отсутствует **намеренно**,
    // и это ровно то, что легко потерять при правке.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // До первой находки.
    await tester.pumpWidget(
        onPhone(const CollectionScreen(), scenario: FindsScenario.empty));
    await settleWithSnapshot(tester);

    expect(findText(M.albumEmptyTitle), findsOneWidget);
    expect(findText(L.lookOnMap), findsOneWidget,
        reason: 'из пустого альбома есть выход в город');
    expect(find.byType(FindCard), findsNothing);

    // Счётчик скрыт в обоих пустых состояниях — так в макете.
    expect(find.textContaining('городов'), findsNothing,
        reason: 'счёт недостачи не показываем');
    // Фильтровать нечего — и кнопок фильтра и календаря нет.
    expect(find.byType(DsIconButton), findsNothing,
        reason: 'в пустом альбоме фильтры обещают настройку, которой нет');
  });

  testWidgets('фильтр по датам прячет находки и приводит в тупик',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(onPhone(const CollectionScreen()));
    await settleWithSnapshot(tester);
    expect(find.byType(FindCard), findsWidgets);

    // Открыть календарь и выбрать день, в который ничего не находили.
    // Тычем в кнопку календаря — вторую из двух в шапке.
    await tester.tap(find.byType(DsIconButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(DsCalendar), findsOneWidget);

    // Первое число месяца: в наборе находок его нет ни в одном месяце.
    await tester.tap(findText('1').first);
    await tester.pumpAndSettle();
    // Закрыть панель, чтобы увидеть, что под ней.
    await tester.tapAt(const Offset(20, 700));
    await tester.pumpAndSettle();

    expect(findText(M.filterEmptyTitle), findsOneWidget,
        reason: 'отбор датами должен работать по-настоящему');
    // Кнопки тут нет намеренно: чинить надо фильтр, а не уходить из альбома.
    expect(findText(L.lookOnMap), findsNothing);
    // А кнопки фильтра и календаря на месте: только ими тупик и снимается.
    expect(find.byType(DsIconButton), findsNWidgets(2));
  });

  testWidgets('тап по карточке открывает шторку того же городового',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Оболочку целиком: шторка живёт в ней, а не в экране.
    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);

    final card = find.byType(FindCard).first;
    final name = tester.widget<FindCard>(card).name;
    await tester.tap(card);
    // Тап срабатывает, когда просадка доиграла `press-in`: первый кадр
    // заводит часы удержания, второй их доводит.
    await tester.pump();
    await tester.pump(Motion.pressIn);
    // Конечный пумп, а не `pumpAndSettle`: фигурка в шторке **дышит**,
    // и дыхание не кончается никогда — ожидание покоя здесь висло бы
    // до таймаута. Полсекунды хватает, чтобы шторка доехала.
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(FindSheet), findsOneWidget);
    // Имя в шторке набрано `heading-3xl` — так отличаем его от имени
    // на карточке, которое осталось под затемнением.
    expect(
        find.byWidgetPredicate(
            (w) => w is Text && w.data == name && w.style?.fontSize == 32),
        findsOneWidget,
        reason: 'открылся тот городовой, по которому нажали');
  });

  testWidgets('системная «назад» закрывает шторку, а не приложение',
      (tester) async {
    // В `WidgetsApp` навигатора нет, и необработанная «назад» выкидывает
    // человека из приложения прямо из открытой шторки. В вебе такого
    // случая не бывает вовсе, поэтому его легко не заметить.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Подслушиваем ответ системе. Это не педантизм: на Android 15+
    // включён «предсказуемый назад» — система заранее спрашивает,
    // есть ли кому обработать жест, и не получив «да», закрывает
    // приложение, **не дойдя до Dart**. Первая сборка так и делала:
    // тест на `handlePopRoute` был зелёный, а на телефоне «назад»
    // выбрасывала из открытой шторки. Проверять надо и ответ тоже.
    bool? handlesBack;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          handlesBack = call.arguments as bool;
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);
    await tester.tap(find.byType(FindCard).first);
    // Тап срабатывает, когда просадка доиграла `press-in`: первый кадр
    // заводит часы удержания, второй их доводит.
    await tester.pump();
    await tester.pump(Motion.pressIn);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(FindSheet), findsOneWidget);
    expect(handlesBack, isTrue,
        reason: 'системе надо сказать, что «назад» теперь наша');

    final handled = await tester.binding.handlePopRoute();
    // Закрытие тоже с доводкой, и дыхание всё ещё идёт.
    await tester.pump(const Duration(milliseconds: 500));

    expect(handled, isTrue, reason: 'шторка обязана перехватить «назад»');
    expect(find.byType(FindSheet), findsNothing);

    // А на голом экране «назад» уже не наша: пусть система закрывает
    // приложение, иначе из него нельзя будет выйти.
    expect(handlesBack, isFalse,
        reason: 'слой закрыт — «назад» вернули системе');
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('«Нашёл!» ставит отметку и даёт десять секунд её убрать',
      (tester) async {
    // Кадр `Service/Отмена находки`: экран не переключается и ничего
    // не перекрывает — человек видит результат там же, где нажал.
    // Меняется только плавающая кнопка.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Набор «пусто»: тогда на карте не найден никто, и любой маркер
    // открывает шторку ненайденного. С обычным набором маркеры на
    // заглушке перекрывают друг друга, тап достаётся верхнему, и тест
    // ловил бы то одного городового, то другого.
    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48),
        scenario: FindsScenario.empty));
    await settleWithSnapshot(tester);

    // Ненайденного берём с карты: в альбоме по определению всё найдено.
    // В таб-баре слово «Карта» встречается дважды — по разу на чернильный
    // слой, — поэтому берём первое, а не единственное.
    await tester.tap(findText('Карта').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DsMapMarker).first, warnIfMissed: false);
    // Два кадра, а не один: тикер выезда заводится **после** первой
    // сборки, и одиночный `pump` оставляет шторку в самом начале
    // движения — за нижним краем экрана. Нажать по ней в этот момент
    // нельзя, и тест ловил «кнопка не сработала» там, где она просто
    // ещё не приехала.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // В тесте геолокации нет — значит GPS место не подтвердил, и вместо
    // «Нашёл!» стоит «Я нашел, поверить мне» с причиной. Засчитывает
    // находку она же.
    expect(findText(L.trustMe), findsOneWidget, reason: 'городовой не найден');
    expect(findText(L.gpsFar), findsOneWidget);
    await tester.tap(findText(L.trustMe));
    await tester.pump(const Duration(milliseconds: 300));

    // Отметка встала, кнопка растаяла, справа — уведомление с отсчётом
    // (тестовый сценарий автора 11.09.2026, Figma `790:7172`).
    bool toastShown() =>
        tester.widget<DsToastFound>(find.byType(DsToastFound)).shown;
    expect(find.byType(DsFoundBadge), findsOneWidget);
    expect(toastShown(), isTrue, reason: 'уведомление о находке не приехало');
    expect(findText(L.removeFor(10)), findsOneWidget);
    expect(findText(L.showMap), findsNothing,
        reason: '«Показать на карте» раньше, чем ушло окно');

    // На шестой секунде окно ещё открыто и считает вслух.
    await tester.pump(const Duration(seconds: 6));
    expect(toastShown(), isTrue, reason: 'окно ушло раньше десяти секунд');
    expect(findText(L.removeFor(4)), findsOneWidget);

    // Десять секунд — уведомление ушло, проявилась «Показать на карте».
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(toastShown(), isFalse);
    expect(findText(L.showMap), findsOneWidget);
    expect(find.byType(DsFoundBadge), findsOneWidget,
        reason: 'находка осталась, ушло только окно отмены');
  });

  test('фигурки в камере не перекрывают друг друга', () {
    // Зоны GPS соседних городовых накладываются, и в кадр встают
    // несколько разом (автор, 11.09.2026). Проверяем на узком и на
    // высоком кадре, от одного до шести.
    for (final area in const [Size(360, 420), Size(412, 640), Size(320, 300)]) {
      for (var count = 1; count <= 6; count++) {
        final slots = ArScreenState.figureSlots(area, count);
        expect(slots.length, math.min(count, 4));
        final frame = Offset.zero & area;
        for (var i = 0; i < slots.length; i++) {
          expect(
              frame.inflate(0.01).contains(slots[i].topLeft) &&
                  frame.inflate(0.01).contains(slots[i].bottomRight),
              isTrue,
              reason: '$count в $area: фигурка $i вылезла из кадра');
          for (var j = i + 1; j < slots.length; j++) {
            final overlap = slots[i].intersect(slots[j]);
            expect(overlap.width <= 0.01 || overlap.height <= 0.01, isTrue,
                reason: '$count в $area: фигурки $i и $j перекрылись');
          }
        }
      }
    }
  });

  test('поворот фигурки в камере притягивается к вертикали', () {
    // Пальцы при щипке всегда чуть проворачиваются. Без мёртвой зоны
    // фигурка съезжала бы с вертикали от любого изменения размера,
    // и вернуть её ровно было бы нельзя.
    expect(ArScreenState.turnSnapped(0.01), 0, reason: 'дрожь пальцев — ноль');
    expect(ArScreenState.turnSnapped(-0.04), 0, reason: 'зона в обе стороны');
    expect(ArScreenState.turnSnapped(0.6), 0.6, reason: 'намеренный поворот');
    // Ограничения угла нет: городового можно положить набок и перевернуть.
    expect(ArScreenState.turnSnapped(math.pi), math.pi);
  });

  testWidgets('карточка альбома проседает под пальцем', (tester) async {
    // Просадку крутили два дня, и она обязана дожить до боевого экрана:
    // в альбоме нажатие отыгрывается ею, а не цветом — цвет там занят
    // чернилами оттисков (`ds/patterns.md`).
    //
    // Проверяем на настоящей карточке, а не на голом `DsTilt`: между ними
    // теперь стоит `GestureDetector`, открывающий шторку, и он мог бы
    // забрать событие себе. Не забирает — `DsTilt` слушает указатель
    // напрямую, а `Listener` из арены жестов ничего не берёт.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Оболочку целиком: по отпусканию срабатывает тап, а он просит
    // у оболочки открыть шторку. На голом экране просить некого.
    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);

    Matrix4 tilt() => tester
        .widgetList<Transform>(find.descendant(
            of: find.byType(FindCard).first, matching: find.byType(Transform)))
        .first
        .transform;

    // Не единичная матрица: `DsTilt` держит перспективу и в покое —
    // без неё наклон читался бы плоским сдвигом. Сравниваем с покоем,
    // а не с единицей.
    final rest = tilt().clone();

    final press = await tester.startGesture(
        tester.getTopLeft(find.byType(FindCard).first) + const Offset(20, 20));
    // Два кадра: тикер просадки заводится **после** того, как палец
    // коснулся, и одиночный `pump` застаёт её ещё в нуле.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tilt(), isNot(rest), reason: 'карточка не отреагировала на палец');

    await press.up();
    // Конечные кадры, а не `pumpAndSettle`: по тапу открылась шторка,
    // а фигурка в ней дышит без остановки — ожидание покоя не кончится.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    // Поэлементно с допуском: просадку отпускает пружина, и она приходит
    // в покой асимптотически — точное сравнение спотыкается на третьем
    // знаке, а не на раскладке.
    for (var i = 0; i < 16; i++) {
      expect(tilt().storage[i], closeTo(rest.storage[i], 0.01),
          reason: 'просадка не отпустила');
    }
  });

  testWidgets('без сети над таб-баром плашка, и она не гаснет сама',
      (tester) async {
    // Figma `Service/Альбом без сети` (`434:6352`). Плашка о состоянии:
    // таймер её не убирает, свайп — да, и смахнутая не возвращается,
    // пока сеть не появится и не пропадёт снова.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final network = StreamController<bool>();
    Network.debugSource = network.stream;
    addTearDown(() {
      Network.debugSource = null;
      network.close();
    });

    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);
    network.add(true);
    await tester.pump();
    expect(find.byType(DsToastError), findsNothing);

    network.add(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(DsToastError), findsNothing,
        reason: 'мгновение без сети при смене Wi-Fi — ещё не новость');

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(findText(M.offlineAlbum), findsOneWidget);

    final gap = tester.getTopLeft(find.byType(DsNavbar)).dy -
        tester.getBottomLeft(find.byType(DsToastError)).dy;
    expect(gap, greaterThanOrEqualTo(Space.s16 - 0.5),
        reason: 'плашка прилипла к таб-бару');

    await tester.pump(const Duration(seconds: 15));
    expect(findText(M.offlineAlbum), findsOneWidget,
        reason: 'сети всё ещё нет, а плашка погасла');

    await tester.drag(find.byType(DsToastError), const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(find.byType(DsToastError), findsNothing, reason: 'свайп не убрал');

    network.add(true);
    await tester.pump();
    network.add(false);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(findText(M.offlineAlbum), findsOneWidget,
        reason: 'сеть пропала снова — плашка обязана вернуться');

    network.add(true);
    await tester.pumpAndSettle();
    expect(find.byType(DsToastError), findsNothing,
        reason: 'сеть есть, а плашка висит');
  });

  testWidgets('Android поворачивает фигурку и сохраняет видимую камеру',
      (tester) async {
    final original = CameraPlatform.instance;
    final camera = _LifecycleCamera();
    CameraPlatform.instance = camera;
    addTearDown(() {
      CameraPlatform.instance = original;
      return camera.orientations.close();
    });
    late MockStreamHandlerEventSink orientation;
    var stoppedWatching = 0;
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('ru.gorodovye.app/camera_orientation'),
      MockStreamHandler.inline(
        onListen: (_, events) => orientation = events,
        onCancel: (_) => stoppedWatching++,
      ),
    );
    await tester.pumpWidget(
        onPhone(ArScreen(onClose: () {}), disableAnimations: false));
    await tester.pump();
    final state = tester.state<ArScreenState>(find.byType(ArScreen));
    final figure = find.byType(AnimatedRotation);
    final rotation = find.descendant(
        of: figure, matching: find.byType(RotationTransition));
    final shutter = find.byWidgetPredicate(
        (widget) => widget is DsIconButton && widget.icon == DsIconName.camera);
    final shutterPosition = tester.getRect(shutter);
    for (final (turns, expected) in [(1, 0.25), (0, 0.0), (3, -0.25), (0, 0.0)]) {
      orientation.success(turns);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<AnimatedRotation>(figure).turns, expected);
      await tester.pump(Motion.reveal);
      expect(tester.widget<RotationTransition>(rotation).turns.value, expected);
      expect(tester.getRect(shutter), shutterPosition);
    }
    expect(camera.captureLocks, isEmpty);

    state.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(const ValueKey('camera-preview')), findsOneWidget);
    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(camera.opened, 1);
    expect(camera.released, 0);

    state.didChangeAppLifecycleState(AppLifecycleState.hidden);
    state.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(camera.released, 1);
    expect(stoppedWatching, 1);
    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(camera.opened, 2);
    expect(find.byKey(const ValueKey('camera-preview')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(stoppedWatching, 2);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('iOS сохраняет кадр и кнопки и плавно поворачивает фигурку',
      (tester) async {
    final original = CameraPlatform.instance;
    final camera = _LifecycleCamera();
    CameraPlatform.instance = camera;
    addTearDown(() {
      CameraPlatform.instance = original;
      return camera.orientations.close();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    final screen = ArScreen(onClose: () {});
    await tester.pumpWidget(onPhone(screen, disableAnimations: false));
    await tester.pump();
    expect(camera.settings.single.fps, 24);
    expect(camera.captureLocks, [DeviceOrientation.portraitUp]);

    final preview = find.byKey(const ValueKey('camera-preview'));
    final viewfinder =
        find.ancestor(of: preview, matching: find.byType(FittedBox));
    final shutter = find.byWidgetPredicate(
        (widget) => widget is DsIconButton && widget.icon == DsIconName.camera);
    final shutterPosition = tester.getRect(shutter);
    final figurine = find.byType(AnimatedRotation);
    final rotation = find.descendant(
        of: figurine, matching: find.byType(RotationTransition));
    double figureTurns() =>
        tester.widget<RotationTransition>(rotation).turns.value;
    expect(tester.getSize(preview), const Size(720, 1280));
    expect(tester.getSize(viewfinder).aspectRatio, closeTo(3 / 4, 0.001));
    for (final (orientation, turns) in const [
      (DeviceOrientation.landscapeLeft, 0.25),
      (DeviceOrientation.portraitUp, 0.0),
      (DeviceOrientation.landscapeRight, -0.25),
      (DeviceOrientation.portraitUp, 0.0),
    ]) {
      final previous = figureTurns();
      camera.orientations.add(DeviceOrientationChangedEvent(orientation));
      await tester.pump();
      await tester.pump();
      final animation = tester.widget<AnimatedRotation>(figurine);
      expect(animation.turns, turns);
      final duration = animation.duration;
      await tester.pump(duration * 0.5);
      expect(figureTurns(), isNot(anyOf(previous, turns)));
      await tester.pump(duration);
      expect(figureTurns(), closeTo(turns, 0.001));
      expect(tester.getSize(preview), const Size(720, 1280));
      expect(tester.getSize(viewfinder).aspectRatio, closeTo(3 / 4, 0.001));
      expect(tester.getRect(shutter), shutterPosition);
    }
    expect(camera.opened, 1);
    expect(camera.released, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(camera.released, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  for (final lens in [CameraLensDirection.back, CameraLensDirection.front]) {
    testWidgets('iOS не рисует белую вспышку затвора: ${lens.name}',
        (tester) async {
      final original = CameraPlatform.instance;
      final camera = _LifecycleCamera();
      CameraPlatform.instance = camera;
      addTearDown(() {
        CameraPlatform.instance = original;
        return camera.orientations.close();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(onPhone(ArScreen(onClose: () {})));
      await tester.pump();

      if (lens == CameraLensDirection.front) {
        await tester.tap(find.byWidgetPredicate((widget) =>
            widget is DsIconButton && widget.icon == DsIconName.rotate));
        await tester.pump();
        await tester.pump(Motion.reveal);
        expect(camera.opened, 2);
      }
      expect(find.byKey(const ValueKey('camera-preview')), findsOneWidget);

      await tester.tap(find.byWidgetPredicate((widget) =>
          widget is DsIconButton && widget.icon == DsIconName.camera));
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is TweenAnimationBuilder<double> &&
              widget.tween.begin == 0.5 &&
              widget.tween.end == 0,
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
  }

  test('подсветка селфи нужна только для тёмного кадра', () {
    CameraImage frame(int light) {
      const width = 32;
      const height = 32;
      const stride = 144;
      final bytes = Uint8List(stride * height);
      for (var y = 8; y < 24; y++) {
        for (var x = 8; x < 24; x++) {
          final index = y * stride + x * 4;
          bytes.fillRange(index, index + 3, light);
          bytes[index + 3] = 255;
        }
      }
      return CameraImage.fromPlatformInterface(CameraImageData(
        format: const CameraImageFormat(ImageFormatGroup.bgra8888, raw: 0),
        planes: [CameraImagePlane(bytes: bytes, bytesPerRow: stride)],
        width: width,
        height: height,
      ));
    }

    expect(ArScreenState.selfieIsDark(frame(25)), isTrue);
    expect(ArScreenState.selfieIsDark(frame(200)), isFalse);
  });

  testWidgets('щипок с одним пальцем вне фигурки меняет размер без сдвига',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(onPhone(
      ArScreen(onClose: () {}, debugFeed: const SizedBox.expand()),
      disableAnimations: false,
    ));
    await tester.pump();

    final figure = find.byKey(const ValueKey('sleeping'));
    final image = find.descendant(of: figure, matching: find.byType(Image));
    final center = tester.getCenter(image);
    final drag = await tester.startGesture(center);
    await drag.moveBy(const Offset(0, 25));
    await tester.pump();
    await drag.moveBy(const Offset(0, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 25));
    expect(tester.getCenter(image).dy, greaterThan(center.dy));
    expect(tester.getCenter(image).dy, lessThan(center.dy + 60));
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final before = tester.getRect(image);
    final first = await tester.startGesture(before.center);
    final second =
        await tester.startGesture(before.center + const Offset(170, 0));
    await first.moveBy(const Offset(-35, 0));
    await second.moveBy(const Offset(10, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(image).width, greaterThan(before.width));
    expect(tester.getCenter(image).dx, closeTo(before.center.dx, 0.1));
    expect(tester.getCenter(image).dy, closeTo(before.center.dy, 0.1));
    await second.up();
    await first.moveBy(const Offset(0, 45));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getCenter(image).dy, closeTo(before.center.dy, 0.1));
    await first.up();
  });

  testWidgets('пустая камера каждый раз показывает другого спящего',
      (tester) async {
    // Мини-награда за интерес (автор, 11.09.2026): при каждом открытии
    // камеры, когда рядом никого, — один из трёх спящих, и не тот, что
    // в прошлый раз. Проверяем и то, что экран камеры создаётся заново:
    // если бы он переиспользовался, спящий не менялся бы вовсе.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);

    final shell = Shell.of(tester.element(find.byType(CollectionScreen)));
    ArScreenState? previous;
    int? last;
    for (var i = 0; i < 6; i++) {
      shell.openAr();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final state = tester.state<ArScreenState>(find.byType(ArScreen));
      expect(identical(state, previous), isFalse,
          reason: 'экран камеры не создался заново');
      final variant = state.sleepingVariant;
      expect(variant, inInclusiveRange(1, 3));
      if (last != null) {
        expect(variant, isNot(last), reason: 'спящий повторил прошлого');
      }
      previous = state;
      last = variant;

      state.widget.onClose();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ArScreen), findsNothing);
    }
  });

  testWidgets('галерея камеры показывает последнее фото и возвращает иконку',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('gorodovye-photo-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final first = File('assets/figures/about.webp')
        .copySync('${temp.path}/first.webp');
    final second = File('assets/figures/about.first.webp')
        .copySync('${temp.path}/second.webp');
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(onPhone(
      ArScreen(onClose: () {}, debugFeed: const SizedBox.expand()),
    ));
    final screen = find.byType(ArScreen);
    final data = AppData.of(tester.element(screen));
    final button = find.byWidgetPredicate(
      (widget) => widget is DsIconButton && widget.icon == DsIconName.image,
    );
    DsIconButton galleryButton() => tester.widget<DsIconButton>(button);
    String? previewPath() {
      final preview = galleryButton().thumbnail as ResizeImage?;
      return (preview?.imageProvider as FileImage?)?.file.path;
    }
    Finder preview(String path) => find.descendant(
          of: button,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is ResizeImage &&
                ((widget.image as ResizeImage).imageProvider as FileImage)
                        .file.path ==
                    path,
          ),
        );
    await tester.runAsync(() async {
      final buttonContext = tester.element(button);
      for (final file in [first, second]) {
        await precacheImage(ResizeImage(FileImage(file), width: 44),
            buttonContext);
      }
    });

    expect(galleryButton().thumbnail, isNull);
    final now = DateTime.now();
    data.onPhoto(MyPhoto(path: first.path, takenAt: now));
    await tester.pump();
    expect(previewPath(), first.path);
    await tester.pump();
    await tester.pump(Motion.pressOut);
    expect(preview(first.path), findsOneWidget);
    data.onPhoto(MyPhoto(
        path: second.path, takenAt: now.add(const Duration(seconds: 1))));
    await tester.pump();
    expect(previewPath(), second.path);
    expect(preview(first.path), findsOneWidget);
    await tester.pump();
    await tester.pump(Motion.pressOut ~/ 2);
    expect(preview(first.path), findsOneWidget);
    final entering = tester.widget<FadeTransition>(find.ancestor(
      of: preview(second.path),
      matching: find.byType(FadeTransition),
    ).last);
    expect(entering.opacity.value, allOf(greaterThan(0), lessThan(1)));
    await tester.pump(Motion.pressOut);
    await tester.pump();
    expect(preview(first.path), findsNothing);
    expect(preview(second.path), findsOneWidget);

    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Мои фото'), findsOneWidget);
    tester.state<ArScreenState>(screen).closeViewer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    data.onPhotoDeleted(second.path);
    await tester.pump();
    expect(previewPath(), first.path);
    data.onPhotoDeleted(first.path);
    await tester.pump();
    expect(galleryButton().thumbnail, isNull);
  });

  testWidgets(
      'смахивание дальше последнего шага онбординга открывает приложение',
      (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var done = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        // Без анимаций клипы не заводятся: видеоплеера в тестах нет.
        data:
            const MediaQueryData(size: Size(393, 852), disableAnimations: true),
        child: OnboardingScreen(onDone: () => done++),
      ),
    ));
    final pages = find.byType(PageView);
    for (var i = 0; i < 3; i++) {
      await tester.fling(pages, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
    }
    expect(findText(L.start), findsOneWidget);
    expect(done, 0, reason: 'листание между шагами в приложение не пускает');

    // Тронул край и медленно отпустил — остаёмся на шаге.
    await tester.timedDrag(
        pages, const Offset(-20, 0), const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(done, 0, reason: 'случайное касание края не входит');

    await tester.drag(pages, const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(done, 1, reason: 'протянул за последний шаг — вошёл');
  });

  test('реестр экранов не содержит дублей', () {
    final ids = screens.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
    // Повторный запуск директивы на тот же экран обновляет его, а не
    // добавляет второй записью — эта проверка ловит второе.
    expect(screens, isNotEmpty);
  });

  testWidgets(
      '«О Городовых»: Городовой выглядывает до первого открытия, '
      'потом — обычный вопрос', (tester) async {
    await tester.pumpWidget(onPhone(const AppShell(initialTab: DsTab.finds),
        insets: const EdgeInsets.only(top: 34, bottom: 48)));
    await settleWithSnapshot(tester);
    await tester.tap(findText('Карта').first);
    await tester.pumpAndSettle();

    expect(find.byType(AboutButton), findsOneWidget);
    await tester.tap(find.byType(AboutButton));
    await tester.pumpAndSettle();

    expect(find.byType(AboutButton), findsNothing);
    expect(
        find.byWidgetPredicate(
            (w) => w is DsIconButton && w.icon == DsIconName.question),
        findsWidgets);
  });
}
