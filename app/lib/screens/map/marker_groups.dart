// Кто из маркеров на карте сливается в кластер.
//
// Раньше это решал движок MapKit (`clusterPlacemarks`), и два его свойства
// упёрлись в задачу:
//
// 1. Он сливает **любую** пару, налезшую сильнее радиуса. Автор, 01.10.2026:
//    «сплошные цифры выглядят уныло… разрешить городовых накладываться, но
//    не более двух? А если их 2+ — то можно накладываться на треть?». Правило
//    «пару не трогать, с трёх — сливать» движок выразить не умеет: размер
//    группы в его настройки не входит.
// 2. Он считает кластеры на **целом** зуме, округляя вниз, и на дробном
//    порог на экране гулял до двух радиусов (`yandex_layer.dart`, 30.09).
//
// Здесь — сами: точки переводятся в экранные точки при текущем дробном
// зуме, и решение принимается по тому, что человек видит на экране.

import 'dart:math' as math;

/// Как сливать. Варианты живут рядом, чтобы сравнивать их на телефоне
/// (стенд, долгое нажатие на кнопку фильтров), а не по описанию.
enum ClusterRule {
  /// Предложение автора 01.10.2026: пара может налезать как угодно,
  /// группа из трёх и больше сливается, налезши больше чем на треть.
  /// **Принято** в тот же день после проверки на телефоне — с оговоркой
  /// «на новом добавлении пересмотрим» (`ds/screens/map.md`).
  pairsFree('пары свободно, с трёх — треть'),

  /// То же, но пару всё-таки сливаем, когда одна фигурка почти скрыла
  /// другую — налезли больше чем на две трети. Иначе на обзорном зуме две
  /// фигурки в одной точке выглядят одной, и вторую не найти.
  pairsTwoThirds('пары до двух третей, с трёх — треть'),

  /// Как было до 01.10.2026: любая пара, налезшая больше чем на треть.
  thirdForAll('треть для всех');

  const ClusterRule(this.label);

  final String label;
}

/// Точка в экранных единицах карты при зуме [zoom].
///
/// Единица — точка экрана при масштабе 1: так меряет и MapKit
/// («the size of a pixel when … the scale factor is equal to 1»). Проекция —
/// сферический Меркатор. У Яндекса эллиптический, но на расстояниях
/// в пределах экрана разница меньше процента — для порога слияния это ничто.
math.Point<double> screenUnits(double lat, double lon, double zoom) {
  final world = 256 * math.pow(2, zoom).toDouble();
  final x = (lon + 180) / 360 * world;
  final s = math.sin(lat * math.pi / 180);
  final y = (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * world;
  return math.Point(x, y);
}

/// Разбить маркеры на группы. Возвращает списки индексов: группа из одного —
/// маркер стоит сам, из двух и больше — кластер.
///
/// [side] — габарит маркера. Налезание на долю `f` значит, что центры
/// ближе чем `side × (1 − f)`.
///
/// Группа — **связная компонента** по налезанию больше чем на треть: если
/// A налез на B, а B на C, кластер общий, даже когда A и C стоят далеко.
/// Иначе один маркер оказался бы и в кластере, и рядом с ним.
List<List<int>> groupMarkers(
  List<math.Point<double>> points, {
  required double side,
  required ClusterRule rule,
}) {
  final n = points.length;
  final third = side * 2 / 3;

  // Объединение множеств: кто с кем связан налезанием на треть.
  final parent = List<int>.generate(n, (i) => i);
  int root(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      if (points[i].distanceTo(points[j]) < third) {
        parent[root(i)] = root(j);
      }
    }
  }

  final byRoot = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    byRoot.putIfAbsent(root(i), () => []).add(i);
  }

  final out = <List<int>>[];
  for (final group in byRoot.values) {
    if (group.length == 2 && !_pairMerges(points, group, side, rule)) {
      out
        ..add([group[0]])
        ..add([group[1]]);
    } else {
      out.add(group);
    }
  }
  return out;
}

bool _pairMerges(List<math.Point<double>> points, List<int> pair, double side,
    ClusterRule rule) {
  final d = points[pair[0]].distanceTo(points[pair[1]]);
  return switch (rule) {
    ClusterRule.pairsFree => false,
    ClusterRule.pairsTwoThirds => d < side / 3,
    // В компоненту пара попала по налезанию на треть — этого и достаточно.
    ClusterRule.thirdForAll => true,
  };
}
