// Реестр экранов продукта.
//
// Идея взята из `directives/directive_screens.md`: экраны не валяются
// россыпью файлов, а лежат в одном списке, из которого строится и запуск,
// и любой перечень экранов. Добавили экран — дописали строку сюда.
//
// **Роутера у нас нет и не будет** — в отличие от веба, откуда пришла
// директива. Там экран адресуется URL-ом (`/collection`), и без роутера
// его не открыть. На телефоне URL-ов нет: экран — это просто виджет,
// который показан сейчас. Поэтому реестр отдаёт не путь, а строителя.

import 'package:flutter/widgets.dart';

import '../ds/ds.dart';

import 'collection/collection_screen.dart';
import 'map/map_screen.dart';

/// Одна запись реестра.
class ScreenEntry {
  const ScreenEntry({
    required this.id,
    required this.name,
    required this.about,
    required this.tab,
    required this.build,
  });

  /// Короткое имя для кода и логов.
  final String id;

  /// Как экран называется по-человечески.
  final String name;

  /// Одна строка: что на экране.
  final String about;

  /// Какой вкладке таб-бара он принадлежит.
  final DsTab tab;

  /// Как его построить. Не готовый виджет, а функция: экран создаётся
  /// заново при каждом показе, со свежим состоянием.
  final WidgetBuilder build;
}

/// Все собранные экраны. Порядок — порядок вкладок в таб-баре.
const screens = <ScreenEntry>[
  ScreenEntry(
    id: 'map',
    name: 'Карта',
    about: 'Главная сцена: кнопки поверх картографии, фильтры выпадающей '
        'панелью, таб-бар. Картография — слот под настоящий SDK.',
    tab: DsTab.map,
    build: _map,
  ),
  ScreenEntry(
    id: 'collection',
    name: 'Находки',
    about: 'Альбом собранных городовых: заголовок, сортировка и календарь, '
        'сетка карточек с оттисками.',
    tab: DsTab.finds,
    build: _collection,
  ),
];

Widget _collection(BuildContext context) => const CollectionScreen();

Widget _map(BuildContext context) => const MapScreen();
