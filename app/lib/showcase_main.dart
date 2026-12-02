// Точка входа витрины ДС.
//
// Отделена от `main.dart` 09.09.2026, когда появился первый боевой экран.
// До этого витрина стояла корневым экраном приложения — так и было
// задумано временно, о чём в `main.dart` и было написано.
//
//     flutter run -d chrome -t lib/showcase_main.dart --web-port 5050

import 'package:flutter/widgets.dart';

import 'ds/ds.dart';
import 'showcase.dart';

void main() => runApp(const ShowcaseApp());

class ShowcaseApp extends StatelessWidget {
  const ShowcaseApp({super.key});

  @override
  Widget build(BuildContext context) => WidgetsApp(
        title: 'Городовые — витрина',
        color: S.surfaceDefault,
        debugShowCheckedModeBanner: false,
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        builder: (context, child) => const Directionality(
          textDirection: TextDirection.ltr,
          child: Showcase(),
        ),
      );
}
