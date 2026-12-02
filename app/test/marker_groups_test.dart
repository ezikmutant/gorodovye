// Правило слияния маркеров (автор, 01.10.2026): пара налезает свободно,
// с трёх — сливаются, налезши больше чем на треть.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/screens/map/marker_groups.dart';

const side = 80.0;

List<List<int>> groups(List<math.Point<double>> pts, ClusterRule rule) =>
    groupMarkers(pts, side: side, rule: rule)
      ..forEach((g) => g.sort())
      ..sort((a, b) => a.first.compareTo(b.first));

void main() {
  // Налезли на половину: центры в 40 точках.
  const pair = [math.Point(0.0, 0.0), math.Point(40.0, 0.0)];
  // Совпали почти целиком: центры в 10 точках.
  const stacked = [math.Point(0.0, 0.0), math.Point(10.0, 0.0)];
  // Три в цепочку по 40.
  const three = [
    math.Point(0.0, 0.0),
    math.Point(40.0, 0.0),
    math.Point(80.0, 0.0),
  ];

  test('пары свободно: пара не сливается, как бы ни налезла', () {
    expect(groups(pair, ClusterRule.pairsFree), [[0], [1]]);
    expect(groups(stacked, ClusterRule.pairsFree), [[0], [1]]);
  });

  test('пары свободно: три, налезшие больше чем на треть, — кластер', () {
    expect(groups(three, ClusterRule.pairsFree), [[0, 1, 2]]);
  });

  test('налезли меньше чем на треть — не сливаются никогда', () {
    const apart = [
      math.Point(0.0, 0.0),
      math.Point(60.0, 0.0),
      math.Point(120.0, 0.0),
    ];
    for (final rule in ClusterRule.values) {
      expect(groups(apart, rule), [[0], [1], [2]], reason: rule.label);
    }
  });

  test('пары до двух третей: почти скрытая пара сливается, обычная — нет', () {
    expect(groups(pair, ClusterRule.pairsTwoThirds), [[0], [1]]);
    expect(groups(stacked, ClusterRule.pairsTwoThirds), [[0, 1]]);
  });

  test('треть для всех: пара, налезшая больше чем на треть, — кластер', () {
    expect(groups(pair, ClusterRule.thirdForAll), [[0, 1]]);
  });

  test('проекция: шаг зума — вдвое', () {
    final a = screenUnits(55.75, 37.6, 16);
    final b = screenUnits(55.76, 37.61, 16);
    final a2 = screenUnits(55.75, 37.6, 17);
    final b2 = screenUnits(55.76, 37.61, 17);
    expect(a2.distanceTo(b2) / a.distanceTo(b), closeTo(2, 1e-9));
  });

  test('проекция: Пегас и Павлины (29 м) на зуме 18 — около 87 точек', () {
    final p = screenUnits(55.76162, 37.60199, 18);
    final q = screenUnits(55.76137, 37.60184, 18);
    expect(p.distanceTo(q), closeTo(87, 4));
  });
}
