// Точка входа приложения «Городовые».
//
// Здесь живёт продукт. Витрина ДС уехала в `showcase_main.dart`, каталог —
// в `catalog_main.dart`: в продуктовую сборку они не попадают.
//
//     flutter run                       на подключённый телефон
//     flutter run -d chrome             в браузере, для быстрой сверки

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:rive/rive.dart' show RiveNative;

import 'data/app_data.dart';
import 'ds/ds.dart';
import 'screens/map/map_layer.dart';
import 'screens/confetti.dart' show riveReady;
import 'screens/shell.dart';
import 'data/analytics.dart';

Future<void> main() async {
  print('[gorodovye startup] Dart main');
  try {
    await _start();
  } catch (error, stack) {
    print('[gorodovye startup] failure: ${error.runtimeType}');
    print(stack);
    rethrow;
  }
}

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  print('[gorodovye startup] orientations');

  // Только вертикально: телефон, лежащий боком, запускал онбординг
  // в альбомной раскладке — мелко и потом с поворотом (запись запуска
  // на Galaxy, 12.09.2026; автор: закрепить). На Android то же задано
  // в манифесте, чтобы не поворачивалась и системная заставка.
  await SystemChrome.setPreferredOrientations(
      const [DeviceOrientation.portraitUp]);

  // Рантайм Rive — конфетти находки. Поднимается до первого кадра:
  // без него файл не загрузится, а конфетти не сыграет.
  //
  // В Телеграме (веб) движок Rive — отдельный файл из сети, и ждать его
  // до первого кадра нельзя: медленная сеть держала бы белый экран, а
  // недоступная — навсегда (так и было на проверке 08.10.2026). Там он
  // поднимается в фоне; не успел или не загрузился — находка без конфетти.
  print('[gorodovye startup] Rive');
  if (kIsWeb) {
    RiveNative.init().then((_) => riveReady = true, onError: (Object _) {});
  } else {
    await RiveNative.init();
    riveReady = true;
  }

  // Картография поднимается **до** запуска приложения: движку нужен ключ
  // раньше, чем на экране появится первая карта.
  //
  // Ключа нет — приложение всё равно запускается, просто на месте карты
  // остаётся заглушка. Так собирается тот, у кого чужого ключа быть
  // не может: разработчик со стороны, сборочная машина, тесты.
  //
  // В Телеграме на месте MapKit веб-карта Яндекса (`map/map_layer.dart`).
  print('[gorodovye startup] MapKit');
  await initMap();
  // Статистика (`data/analytics.dart`): без ключа и на стенде — молчит.
  print('[gorodovye startup] AppMetrica');
  await Analytics.start();
  // Системная строка: **тёмные значки на прозрачном**.
  //
  // По умолчанию Android рисует часы и батарею белыми — под тёмное
  // приложение. У нас экран светлый, и белое по белому не видно вовсе.
  // Просить систему их перекрасить обязано приложение: сама она про наш
  // фон не знает.
  //
  // `Brightness.dark` здесь значит «тёмное содержимое строки», а не
  // «тёмная строка» — имя обманчивое, и перепутать легко.
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  print('[gorodovye startup] runApp');
  WidgetsBinding.instance.addPostFrameCallback((_) {
    print('[gorodovye startup] first frame');
  });
  runApp(const GorodovyeApp());
}

/// Корень приложения.
///
/// `WidgetsApp`, а не `MaterialApp`: продукт почти монохромный, со своей
/// палитрой, шкалой и компонентами, и материаловская тема здесь только
/// мешала бы — её пришлось бы перекрывать в каждом месте.
/// `uses-material-design` в pubspec выключен по той же причине.
class GorodovyeApp extends StatelessWidget {
  const GorodovyeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'Городовые',
      color: S.surfaceDefault,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      builder: (context, child) => Directionality(
        textDirection: TextDirection.ltr,
        // Системный масштаб шрифта сюда не перебивается намеренно: если
        // человек увеличил текст в настройках телефона, приложение обязано
        // его увеличить. Раскладку надо проверять на увеличенном — это
        // отдельная проверка, а не повод отключить масштаб.
        //
        // `AppDataHost` стоит здесь, над всеми экранами: снапшот читается
        // один раз за запуск, а не при каждом переключении вкладки.
        //
        // Тёмные значки системной строки — корневой областью, а не только
        // вызовом в `main`. Камера просит светлые, и когда её закрывали,
        // светлые так и оставались: вызов в `main` срабатывает один раз,
        // а область вернуть значки обратно некому (автор, 11.09.2026:
        // «опять стала белая»). Корневая действует везде, где экран сверху
        // не попросил своё.
        child: const AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Color(0x00000000),
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: Color(0x00000000),
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          child: AppDataHost(child: AppRoot()),
        ),
      ),
    );
  }
}
