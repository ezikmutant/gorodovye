// Вёрстка на разных телефонах — картинками, без эмулятора.
//
// Автор, 11.09.2026: «эмулятор разных телефонов для проверки на компе —
// размеры, вёрстку хотя бы». Настоящий эмулятор Android — несколько
// гигабайт образов; здесь то же приложение рисуется тем же движком, с теми
// же шрифтами и снапшотом, на шести размерах экрана, и каждый кадр
// сохраняется картинкой. Переносы, наезды и тесноту видно.
//
// Кроме экранов — ошибки, уведомления и камера (автор, 11.09.2026: «их
// тоже надо проверить»). Живой камеры и геолокации в тесте нет: превью
// подменяется ровным фоном, место человека — точкой у городового.
//
// Запуск — `app/tool/layout_matrix.sh` (он же склеивает полосы по экранам).
// В обычном прогоне тестов файл пропускается: он медленный и пишет файлы.
//
// Переполнения раскладки не роняют прогон, а пишутся в отчёт
// `build/layout_matrix/report.txt`: задача — увидеть все места разом.

@Tags(['layout'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/app_data.dart';
import 'package:gorodovye/data/content.dart';
import 'package:gorodovye/data/finds.dart';
import 'package:gorodovye/data/location.dart';
import 'package:gorodovye/data/network.dart';
import 'package:gorodovye/ds/ds.dart';
import 'package:gorodovye/screens/ar/ar_screen.dart';
import 'package:gorodovye/screens/collection/collection_screen.dart';
import 'package:gorodovye/screens/my_gallery.dart';
import 'package:gorodovye/screens/onboarding/onboarding_screen.dart';
import 'package:gorodovye/screens/service/service_screen.dart';
import 'package:gorodovye/screens/shell.dart';

import 'finders.dart';
import 'fonts.dart';

/// Телефон: имя для файла, размер в точках, системные поля.
class Phone {
  const Phone(this.id, this.size, this.insets);

  final String id;
  final Size size;
  final EdgeInsets insets;
}

/// От самого тесного к самому просторному. Поля — типичные: у кнопочной
/// навигации Android снизу 48, у жестовой 24–34, сверху вырез.
const phones = [
  Phone('1_320x568', Size(320, 568), EdgeInsets.only(top: 20)),
  Phone('2_360x640', Size(360, 640), EdgeInsets.only(top: 24, bottom: 48)),
  Phone('3_360x800_redmi13c', Size(360, 800),
      EdgeInsets.only(top: 32, bottom: 48)),
  // Приближение по скриншоту Samsung 945×2048 с кнопочной навигацией.
  Phone('3b_385x834_samsung', Size(385, 834),
      EdgeInsets.only(top: 34.5, bottom: 48)),
  Phone('4_393x852', Size(393, 852), EdgeInsets.only(top: 54, bottom: 34)),
  Phone('5_412x915', Size(412, 915), EdgeInsets.only(top: 40, bottom: 48)),
  Phone('6_430x932', Size(430, 932), EdgeInsets.only(top: 59, bottom: 34)),
];

final _enabled = Platform.environment['LAYOUT_MATRIX'] == '1';
final _shot = GlobalKey();
late Snapshot snapshot;
final _report = <String>[];

/// Подложка вместо превью камеры: светлое сверху, тёмное снизу — так на
/// одном кадре видно, читаются ли стеклянные плашки на любом фоне.
const _fakeFeed = DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFD9D3C4), Color(0xFF7D8A6B), Color(0xFF2E3328)],
    ),
  ),
);

Widget _frame(
  Phone p,
  Widget child, {
  FindsScenario scenario = FindsScenario.usual,
  Here? here,
  bool saveFailed = false,
}) =>
    RepaintBoundary(
      key: _shot,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(
              size: p.size, padding: p.insets, disableAnimations: true),
          child: ColoredBox(
            color: S.surfaceDefault,
            child: AppDataHost(
              ready: snapshot,
              scenario: scenario,
              debugHere: here,
              debugSaveFailed: saveFailed,
              child: child,
            ),
          ),
        ),
      ),
    );

/// Место человека — прямо у первого городового снапшота.
Here get _atFirst {
  final g = snapshot.gorodovye.first;
  return Here(g.lat, g.lon, 5);
}

/// Снять кадр в файл. Картинки из ассетов доезжают только в настоящем
/// времени — их догружаем через `runAsync`, иначе на кадре пустые места.
Future<void> _save(WidgetTester tester, String screen, Phone p) async {
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate().toList()) {
      final image = (e.widget as Image).image;
      // Картинка, начатая в тестовом времени, в настоящем может не
      // доехать никогда — ждём её не дольше пары секунд, а не до таймаута.
      try {
        await precacheImage(image, e).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
  });
  await tester.pump(const Duration(milliseconds: 400));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/layout_matrix/raw/${screen}__${p.id}.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// Один экран на всех телефонах. Переполнения собираются в отчёт.
void _matrix(String screen, Future<void> Function(WidgetTester, Phone) body) {
  for (final p in phones) {
    testWidgets('$screen · ${p.id}', (tester) async {
      tester.view.physicalSize = p.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => Network.debugSource = null);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        final text = details.exceptionAsString().split('\n').first;
        _report.add('$screen · ${p.id}: $text');
      };
      try {
        await body(tester, p);
        await _save(tester, screen, p);
      } finally {
        FlutterError.onError = previous;
      }
    },
        skip: !_enabled,
        // Зависший кадр не держит весь прогон: через минуту сценарий
        // падает и прогон идёт дальше (11.09.2026 два прогона повисли
        // на камере и так и не дошли до сборки).
        timeout: const Timeout(Duration(minutes: 1)));
  }
}

Future<void> _openSheet(WidgetTester tester) async {
  Shell.of(tester.element(find.byType(CollectionScreen)))
      .openFind(snapshot.gorodovye.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  setUpAll(loadDsFonts);
  setUpAll(() async {
    snapshot = await Snapshot.load();
  });
  tearDownAll(() {
    if (!_enabled) return;
    File('build/layout_matrix/report.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync(_report.isEmpty
          ? 'Переполнений раскладки нет.\n'
          : '${_report.toSet().join('\n')}\n');
  });

  // ── Экраны ──────────────────────────────────────────────────────────────

  for (var step = 1; step <= 4; step++) {
    _matrix('onboarding_$step', (tester, p) async {
      await tester.pumpWidget(_frame(p, OnboardingScreen(onDone: () {})));
      await tester.pump();
      for (var i = 1; i < step; i++) {
        await tester.tap(find.text('Дальше'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }
    });
  }

  _matrix('album', (tester, p) async {
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.finds)));
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('album_empty', (tester, p) async {
    await tester.pumpWidget(
        _frame(p, const AppShell(initialTab: DsTab.finds), scenario: FindsScenario.empty));
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('map', (tester, p) async {
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.map)));
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('sheet', (tester, p) async {
    await tester.pumpWidget(
        _frame(p, const AppShell(initialTab: DsTab.finds), scenario: FindsScenario.empty));
    await tester.pump(const Duration(milliseconds: 300));
    await _openSheet(tester);
  });

  _matrix('sheet_nearby_camera', (tester, p) async {
    // В зоне GPS: рядом с «Нашёл!» — круглая камера.
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.finds),
        scenario: FindsScenario.empty, here: _atFirst));
    await tester.pump(const Duration(milliseconds: 300));
    await _openSheet(tester);
  });

  _matrix('service_geo', (tester, p) async {
    await tester.pumpWidget(_frame(
        p, ServiceScreen.geo(onSettings: () {}, onEscape: () {})));
    await tester.pump();
  });

  _matrix('service_camera', (tester, p) async {
    await tester.pumpWidget(_frame(
        p, ServiceScreen.camera(onSettings: () {}, onEscape: () {})));
    await tester.pump();
  });

  // ── Ошибки ──────────────────────────────────────────────────────────────

  _matrix('error_offline_map', (tester, p) async {
    Network.debugSource = Stream<bool>.value(false);
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.map)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('error_offline_album', (tester, p) async {
    Network.debugSource = Stream<bool>.value(false);
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.finds)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('error_save_failed_sheet', (tester, p) async {
    await tester.pumpWidget(_frame(p, const AppShell(initialTab: DsTab.finds),
        scenario: FindsScenario.empty, saveFailed: true));
    await tester.pump(const Duration(milliseconds: 300));
    await _openSheet(tester);
  });

  // ── Уведомления ─────────────────────────────────────────────────────────

  _matrix('notice_found_sheet', (tester, p) async {
    // Сразу после «Нашёл!»: кнопка растаяла, справа «Убрать (N)».
    await tester.pumpWidget(
        _frame(p, const AppShell(initialTab: DsTab.finds), scenario: FindsScenario.empty));
    await tester.pump(const Duration(milliseconds: 300));
    await _openSheet(tester);
    await tester.tap(findText(L.trustMe), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  });

  // ── Камера ──────────────────────────────────────────────────────────────

  _matrix('camera_aiming', (tester, p) async {
    await tester.pumpWidget(
        _frame(p, ArScreen(onClose: () {}, debugAiming: true)));
    await tester.pump();
  });

  _matrix('camera_empty', (tester, p) async {
    await tester.pumpWidget(
        _frame(p, ArScreen(onClose: () {}, debugFeed: _fakeFeed)));
    await tester.pump(const Duration(milliseconds: 400));
    final frame = tester.getRect(find.byWidget(_fakeFeed));
    expect(frame.left, 0);
    expect(frame.width, p.size.width);
    expect(frame.width / frame.height, closeTo(3 / 4, 0.0001));
    Finder button(DsIconName icon) => find.byWidgetPredicate(
          (widget) => widget is DsIconButton && widget.icon == icon,
        );
    final close = button(DsIconName.x);
    expect(tester.widget<DsIconButton>(close).type, DsIconButtonType.glass);
    final closeRect = tester.getRect(close);
    if (p.size.height <= 640) {
      expect(frame.top, 0);
      expect(frame.contains(closeRect.topLeft), isTrue);
      expect(frame.contains(closeRect.bottomRight), isTrue);
    } else {
      expect(frame.top - closeRect.bottom, greaterThanOrEqualTo(Space.s8));
    }
    final share = button(DsIconName.share2);
    final shareRect = tester.getRect(share);
    expect(shareRect.right, frame.right - Space.s16);
    expect(shareRect.top, closeRect.top);
    expect(share.hitTestable(), findsOneWidget);

    final hint = tester.getRect(find.textContaining('Поблизости нет городовых.'));
    expect(hint.top - frame.bottom, inInclusiveRange(0, Space.s12 + Space.s8));

    final gallery = tester.getRect(button(DsIconName.image));
    final shutter = tester.getRect(button(DsIconName.camera));
    final rotate = tester.getRect(button(DsIconName.rotate));
    expect(frame.bottom, lessThanOrEqualTo(shutter.top));
    expect(shutter.center.dx, p.size.width / 2);
    expect(gallery.center.dy, shutter.center.dy);
    expect(rotate.center.dy, shutter.center.dy);
    expect(shutter.left - gallery.right, Space.s64);
    expect(rotate.left - shutter.right, Space.s64);
  });

  _matrix('camera_collect', (tester, p) async {
    await tester.pumpWidget(_frame(
        p, ArScreen(onClose: () {}, debugFeed: _fakeFeed),
        scenario: FindsScenario.empty, here: _atFirst));
    await tester.pump(const Duration(milliseconds: 400));
  });

  _matrix('camera_undo', (tester, p) async {
    // Двойной тап по фигурке — собрано, справа «Убрать (N)».
    await tester.pumpWidget(_frame(
        p, ArScreen(onClose: () {}, debugFeed: _fakeFeed),
        scenario: FindsScenario.empty, here: _atFirst));
    await tester.pump(const Duration(milliseconds: 400));
    final center = Offset(p.size.width / 2, p.size.height / 2);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('camera_collected', (tester, p) async {
    // Окно «Убрать» ушло — подсказка зелёная: «уже в твоих находках».
    await tester.pumpWidget(_frame(
        p, ArScreen(onClose: () {}, debugFeed: _fakeFeed),
        scenario: FindsScenario.empty, here: _atFirst));
    await tester.pump(const Duration(milliseconds: 400));
    final center = Offset(p.size.width / 2, p.size.height / 2);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(milliseconds: 600));
  });

  _matrix('gallery_empty', (tester, p) async {
    await tester.pumpWidget(_frame(
        p,
        MyGallery(
          photos: const [],
          onOpen: (_) {},
          onClose: () {},
          onDownload: (_) {},
          onShare: (_) {},
          onDelete: (_) {},
        )));
    await tester.pump();
  });

  _matrix('gallery_select', (tester, p) async {
    // Снимки — постеры из снапшота, записанные во временную папку.
    final photos = <MyPhoto>[];
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('matrix_photos');
      for (final g in snapshot.gorodovye.take(7)) {
        final bytes = await rootBundle.load(g.posterUrl);
        final file = File('${dir.path}/${g.id}.webp')
          ..writeAsBytesSync(bytes.buffer.asUint8List());
        photos.add(MyPhoto(
            path: file.path, takenAt: DateTime(2026, 9, 11), gorodovoyId: g.id));
        // Превью читаются с диска настоящим вводом-выводом: декодируем их
        // заранее тем же ключом, что у плитки (ширина 360), — иначе чтение
        // начнётся в тестовом времени и не закончится.
        final ready = Completer<void>();
        final stream = ResizeImage(FileImage(file), width: 360)
            .resolve(ImageConfiguration.empty);
        stream.addListener(ImageStreamListener((_, __) {
          if (!ready.isCompleted) ready.complete();
        }, onError: (_, __) {
          if (!ready.isCompleted) ready.complete();
        }));
        await ready.future.timeout(const Duration(seconds: 5));
      }
    });
    await tester.pumpWidget(_frame(
        p,
        MyGallery(
          photos: photos,
          onOpen: (_) {},
          onClose: () {},
          onDownload: (_) {},
          onShare: (_) {},
          onDelete: (_) {},
        )));
    await tester.pump();
    final thumbs = find.byType(GestureDetector);
    await tester.longPress(thumbs.at(1));
    await tester.pump();
    await tester.tap(thumbs.at(2));
    await tester.pump(const Duration(milliseconds: 600));
  });
}
