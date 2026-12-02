// Находки: что человек нашёл и когда.
//
// **Единственный мок в приложении, и это осознанно.** Контент настоящий —
// он есть в снапшоте. Находок нет и взяться им неоткуда: они рождаются
// на улице, когда человек стоит перед фигуркой и жмёт «Нашёл!». Пока
// прогулок не было, набор задан здесь.
//
// Граница между этим слоем и контентом — не аккуратность, а требование:
// «публикация не трогает пользовательские данные»
// (`directives/directive_content_admin.md`). Снапшот перезаписывается
// целиком при каждой выкатке, находки его переживают. Сложи их в один
// слой — однажды сотрёшь человеку альбом.

import 'content.dart';

/// Вечный сид от строки (FNV-1a).
///
/// От него считаются и оттиск в альбоме, и отметка на шторке. Вечный —
/// значит одинаковый между запусками: `String.hashCode` в Dart этого
/// не обещает, а выпавшие однажды цвет и наклон обязаны остаться
/// за находкой навсегда (`ds/patterns.md`).
///
/// Сид берут **от id городового**, а не от имени: имя автор правит
/// в лаборатории, и опечатка, найденная через месяц, перекрасила бы
/// человеку уже собранный альбом.
int stableSeed(String value) {
  var h = 0x811c9dc5;
  for (final c in value.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

/// Одна находка.
class Find {
  const Find({
    required this.gorodovoyId,
    required this.foundAt,
  });

  final String gorodovoyId;
  final DateTime foundAt;

  // Своих снимков здесь нет: они лежат в галерее телефона, а связь
  // с городовым — в `MyPhoto` (`AppData.photos`).

  /// `12.06.26` — как дата стоит на оттиске и в `FoundBadge`.
  String get stamped =>
      '${_two(foundAt.day)}.${_two(foundAt.month)}.${_two(foundAt.year % 100)}';

  static String _two(int v) => v.toString().padLeft(2, '0');
}

/// Свой снимок из камеры: кадр города и городовой поверх, как было
/// на экране.
///
/// Пользовательские данные, как находки: лежат на телефоне и переживают
/// любую выкатку снапшота.
class MyPhoto {
  const MyPhoto({
    required this.path,
    required this.takenAt,
    this.gorodovoyId,
  });

  /// Файл снимка в личной папке приложения. Не в галерее телефона:
  /// чистка галереи не должна стирать привязанное к городовому
  /// (автор, 11.09.2026).
  final String path;
  final DateTime takenAt;

  /// Кто был в кадре. `null` — снимали, когда рядом никого не было.
  final String? gorodovoyId;
}

/// Наборы находок для проверки состояний.
///
/// Альбом рисует пустое состояние, состояние «фильтр ничего не нашёл»,
/// сетку из одной карточки и сетку из дюжины — и все четыре надо уметь
/// увидеть на телефоне, а не только на скриншоте. Переключаются они
/// **набором находок**, а не отдельным режимом отображения: так проверяется
/// настоящий путь данных, а не его имитация.
enum FindsScenario {
  usual('Как обычно', 'восемь находок из двенадцати'),
  single('Одна находка', 'проверка, что сетка не разваливается'),
  empty('Пусто', 'до первой находки'),
  all('Всё найдено', 'двенадцать из двенадцати');

  const FindsScenario(this.title, this.about);

  final String title;
  final String about;
}

/// Что человек нашёл.
class Finds {
  const Finds(this.items);

  final List<Find> items;

  int get count => items.length;
  bool get isEmpty => items.isEmpty;

  Find? of(String gorodovoyId) {
    for (final f in items) {
      if (f.gorodovoyId == gorodovoyId) return f;
    }
    return null;
  }

  bool has(String gorodovoyId) => of(gorodovoyId) != null;

  /// Новый набор с добавленной находкой. Список неизменяемый: экран
  /// сравнивает старый с новым и по этому понимает, что перерисоваться
  /// надо. Правка на месте такого сравнения не переживёт.
  Finds plus(Find find) => Finds([...items, find]);

  Finds minus(String gorodovoyId) => Finds([
        for (final f in items)
          if (f.gorodovoyId != gorodovoyId) f
      ]);

  /// Собрать набор под снапшот.
  ///
  /// Идентификаторы сверяются с настоящим контентом: городового, которого
  /// нет в снапшоте, в альбом не кладём. Иначе переименованный в лаборатории
  /// id оставил бы в альбоме карточку без имени и без фигурки, и искали бы
  /// её в раскладке.
  static Finds forScenario(FindsScenario scenario, Snapshot snapshot) {
    final ids = snapshot.gorodovye.map((g) => g.id).toSet();
    final picked = switch (scenario) {
      FindsScenario.empty => const <(String, String)>[],
      FindsScenario.single => _dates.take(1).toList(),
      FindsScenario.usual => _dates,
      // «Всё найдено» — те же даты плюс остальные городовые, разложенные
      // по последним дням. Дата нужна каждой находке: без неё нечего
      // ставить на оттиск и не по чему сортировать.
      FindsScenario.all => [
          ..._dates,
          for (final (i, g) in snapshot.gorodovye.indexed)
            if (!_dates.any((d) => d.$1 == g.id))
              (g.id, '${_two(10 + i)}.09.26'),
        ],
    };
    return Finds([
      for (final (id, date) in picked)
        if (ids.contains(id)) Find(gorodovoyId: id, foundAt: _parse(date)),
    ]);
  }

  /// Восемь находок из двенадцати — обычная жизнь альбома.
  ///
  /// Набор подобран не по красоте: сюда нарочно взяты и «Горгулья, которая
  /// боится высоты» (имя в три строки), и «Пегас» (в одну), и две находки
  /// одним днём — иначе не видно ни как ряд равняется по высокой карточке,
  /// ни как календарь показывает день с двумя точками.
  static const _dates = <(String, String)>[
    ('pegas', '03.05.26'),
    ('belka-s-pistoletom', '12.06.26'),
    ('taksa', '21.07.26'),
    ('ulitka', '26.07.26'),
    ('sova-vozle-kristalla', '14.08.26'),
    ('shipyaschiy-kotik', '02.09.26'),
    ('gorgulya-kotoraya-boitsya-vysoty', '07.09.26'),
    ('ptica-na-fontane', '07.09.26'),
  ];

  static String _two(int v) => v.toString().padLeft(2, '0');

  static DateTime _parse(String v) {
    final p = v.split('.');
    return DateTime(2000 + int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
  }
}
