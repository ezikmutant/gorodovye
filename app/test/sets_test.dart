// Коллекция «ОА»: достаётся всем, у кого есть тайное, и видна только
// в тайном слое (автор, 30.09.2026).

import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/data/content.dart';

Gorodovoy _who(String id, {List<String> sets = const [], bool secret = false}) =>
    Gorodovoy(
      id: id,
      name: id,
      status: 'published',
      lat: 0,
      lon: 0,
      address: '',
      findRadiusM: 40,
      locateHint: '',
      idlePreset: 'breath',
      posterUrl: '',
      figureBox: const [0, 0, 1, 1],
      story: const [],
      secret: secret
          ? const [StoryBlock(kind: StoryKind.paragraph)]
          : const [],
      lookPhotos: const [],
      sets: sets,
    );

void main() {
  final owl = _who('owl', sets: ['Совы'], secret: true);
  final fish = _who('fish', secret: true);
  final dog = _who('dog');
  final cat = _who('cat', sets: ['Совы']);
  final all = [owl, fish, dog, cat];

  test('тайный слой выключен — «ОА» нет', () {
    expect(setOptions(all, secretLayer: false), [noSet, 'Совы']);
    expect(fish.setsFor(secretLayer: false), isEmpty);
  });

  test('тайный слой включён — «ОА» у всех с тайным, вместе с другими', () {
    expect(setOptions(all, secretLayer: true), [noSet, secretSet, 'Совы']);
    expect(owl.setsFor(secretLayer: true), ['Совы', secretSet]);
    expect(fish.setsFor(secretLayer: true), [secretSet]);
  });

  test('фильтр «ОА» отбирает тайных', () {
    final options = setOptions(all, secretLayer: true);
    final picked = {secretSet};
    expect(
      [
        for (final g in all)
          if (inSets(g, picked, options: options, secretLayer: true)) g.id,
      ],
      ['owl', 'fish'],
    );
  });

  test('с тайным слоем городовой только в «ОА» — не «Без коллекции»', () {
    final options = setOptions(all, secretLayer: true);
    expect(inSets(fish, {noSet}, options: options, secretLayer: true), false);
    expect(inSets(dog, {noSet}, options: options, secretLayer: true), true);
  });

  test('слой выключили при выбранной «ОА» — никого не прячем', () {
    final options = setOptions(all, secretLayer: false);
    for (final g in all) {
      expect(inSets(g, {secretSet}, options: options, secretLayer: false),
          true);
    }
  });

  test('порядок: «Без коллекции», «ОА», остальные по алфавиту', () {
    final more = [...all, _who('x', sets: ['Грифоны']), _who('y', sets: ['Ящеры'])];
    expect(setOptions(more, secretLayer: true),
        [noSet, secretSet, 'Грифоны', 'Совы', 'Ящеры']);
  });

  test('ни у кого нет ни коллекций, ни тайного — группы нет', () {
    expect(setOptions([dog], secretLayer: true), isEmpty);
  });
}
