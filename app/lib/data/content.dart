// Контент: кто такие городовые.
//
// Читается из снапшота: тот, что внутри сборки, —
// `assets/snapshot/content.json`, копия `dist/snapshot/`, — или более свежий,
// скачанный фоновым обновлением с хостинга (`snapshot_update.dart`).
// Приложение никогда не ходит в редактор и ничего не разбирает:
// `directive_content_admin.md` решил это за нас, и здесь только чтение
// готового.
//
// **Мока тут нет и быть не должно.** Настоящие имена, адреса и истории —
// единственный способ увидеть, где раскладка ломается: «Горгулья, которая
// боится высоты» занимает в карточке три строки, у одного городового история
// в четыре абзаца, у другого её нет вовсе. Выдуманный ровный набор этого
// не покажет (`directives/directive_wire_flutter.md`).

import 'dart:convert';

import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter/widgets.dart';
import '../ds/tokens/typograph.dart';

/// Где лежит снапшот внутри сборки.
const _root = 'assets/snapshot/';

/// Кусок строки истории: текст, возможно со ссылкой наружу.
class StorySpan {
  const StorySpan({required this.text, this.href});

  final String text;

  /// Непусто — это ссылка. Всегда внешняя: внутренних переходов в истории
  /// нет, схема проверена ещё при публикации (`https://` либо `http://`).
  final String? href;

  bool get isLink => href != null;

  static List<StorySpan> _list(List<dynamic> raw) => [
        for (final s in raw)
          StorySpan(
            text: typograph(s['t'] as String),
            href: s['href'] as String?,
          ),
      ];
}

/// Каких блоков бывает история. Ровно три, и четвёртый нельзя добавить
/// в обход редактора: разметку разбирает публикация, а не приложение.
enum StoryKind { paragraph, bullets, numbers }

class StoryBlock {
  const StoryBlock(
      {required this.kind, this.spans = const [], this.items = const []});

  final StoryKind kind;

  /// У абзаца — его строка кусками.
  final List<StorySpan> spans;

  /// У списка — пункты, каждый своими кусками.
  final List<List<StorySpan>> items;

  static StoryBlock _from(Map<String, dynamic> raw) {
    switch (raw['type']) {
      case 'ul':
      case 'ol':
        return StoryBlock(
          kind: raw['type'] == 'ul' ? StoryKind.bullets : StoryKind.numbers,
          items: [
            for (final item in raw['items'] as List)
              StorySpan._list(item as List),
          ],
        );
      default:
        return StoryBlock(
          kind: StoryKind.paragraph,
          spans: StorySpan._list(raw['spans'] as List),
        );
    }
  }
}

/// Коллекция тех, у кого есть тайное. Видна только в тайном слое
/// (автор, 30.09.2026). Городовой в ней может входить и в другие: «ОА, Совы».
const secretSet = 'ОА';

/// Чип для тех, кто не входит ни в одну коллекцию. Полноценный фильтр,
/// а не отсутствие фильтра.
const noSet = 'Без коллекции';

/// Чипы группы «Коллекции» в порядке автора (30.09.2026): **[noSet]
/// первым, потом [secretSet], потом остальные по алфавиту.** Коллекций
/// нет — пусто, и группы нет вовсе: пустая группа обещает настройку,
/// которой не существует.
///
/// Карта и альбом берут список отсюда, чтобы «ОА» появлялась и пропадала
/// в обоих местах одинаково.
List<String> setOptions(Iterable<Gorodovoy> who, {required bool secretLayer}) {
  final names = <String>{
    for (final g in who) ...g.setsFor(secretLayer: secretLayer),
  };
  if (names.isEmpty) return const [];
  return [
    noSet,
    if (names.remove(secretSet)) secretSet,
    ...names.toList()..sort(),
  ];
}

/// Проходит ли [who] фильтр коллекций. Ничего не выбрано — проходят все;
/// выбрано несколько — достаточно одной.
///
/// Выбранное, чего сейчас нет среди чипов, не считается: выключили тайный
/// слой при выбранной «ОА» — фильтр не должен прятать всех по невидимому
/// чипу.
bool inSets(Gorodovoy who, Set<String> picked,
    {required List<String> options, required bool secretLayer}) {
  final active = picked.where(options.contains).toSet();
  if (active.isEmpty) return true;
  final sets = who.setsFor(secretLayer: secretLayer);
  return sets.isEmpty ? active.contains(noSet) : sets.any(active.contains);
}

/// Один городовой — как он приезжает из снапшота.
class Gorodovoy {
  const Gorodovoy({
    required this.id,
    required this.name,
    required this.status,
    required this.lat,
    required this.lon,
    required this.address,
    required this.findRadiusM,
    required this.locateHint,
    required this.idlePreset,
    required this.posterUrl,
    required this.figureBox,
    required this.story,
    required this.secret,
    this.secretTitle = '',
    required this.lookPhotos,
    required this.sets,
    this.videoSheetUrl,
    this.videoSheetFirstUrl,
    this.arVariants = const {},
    this.badgeOnDark = false,
  });

  /// Под отметкой «НАЙДЕНО» в шторке фигурка тёмная — отметка красится
  /// рамкой синей и буквами красными, иначе буквы не читаются (автор,
  /// 11.09.2026, «Горгулья, которая боится высоты»). Считается при
  /// публикации по постеру (`execution/publish_content.py`, `badge_on_dark`).
  final bool badgeOnDark;

  final String id;
  final String name;

  /// `published` / `draft` / `archived`. `archived` **остаётся в снапшоте**:
  /// с карты городовой снят, но у нашедших он в альбоме, и выпади он —
  /// выкатка порезала бы чужие коллекции (`directive_content_admin.md`).
  final String status;

  final double lat;
  final double lon;
  final String address;

  /// Радиус, внутри которого «Нашёл!» принимается без вопросов. У каждого
  /// свой: 40 у Таксы во дворе, 350 у Птицы на фонтане в парке.
  final int findRadiusM;

  /// «Где искать» — текст спойлера.
  final String locateHint;

  /// Какой покой отыгрывает фигурка: `breath` или `lively`.
  final String idlePreset;

  /// Где внутри квадрата постера лежит сама фигурка, долями: слева,
  /// сверху, справа, снизу.
  ///
  /// Считается при публикации по альфе (`execution/publish_content.py`).
  /// Нужна альбому: оттиск ставится так, чтобы **цифры лежали на белой
  /// карточке**, ниже самой фигурки. У каждого городового этот край свой,
  /// и одним числом на всех его не задать.
  final List<double> figureBox;

  /// Доля квадрата, ниже которой у фигурки уже нет ни одного пикселя.
  double get figureBottom => figureBox[3];

  /// Пути **внутри бандла**, готовые к `AssetImage`.
  final String posterUrl;

  /// Клип для шторки: H.264 **без прозрачности**, залитый фоном
  /// `surface-subtle` прямо в конвейере.
  ///
  /// Почему не прозрачный. `video_player` отдаёт кадр платформенной
  /// текстурой, а её нельзя ни замаскировать, ни положить в offscreen-слой:
  /// движок рисует на её месте чёрный прямоугольник. Проверено на телефоне
  /// 2026-09-10 — чернела вся шапка шторки.
  ///
  /// Решение автора: залить фон в клип. Квадрат видео совпадает
  /// с подложкой тон в тон, стыка не видно. Цена — клип годится **только**
  /// для шторки; для AR останется вариант с маской.
  final String? videoSheetUrl;

  /// Точный первый кадр клипа шторки, снятый с того же файла. Стоит
  /// неподвижно, пока клип заводится, — подмену на видео не видно.
  final String? videoSheetFirstUrl;

  /// Фигурка для камеры: анимированный WebP с прозрачностью, по вариантам.
  /// Ключ — кадров в секунду (`24`, `15`). Пусто — у городового нет
  /// принятого клипа, и в камере он стоит постером.
  ///
  /// Вариантов два на пробу: автор выбирает глазами (11.09.2026).
  final Map<String, String> arVariants;

  /// Основной вариант для камеры.
  String? get arUrl => arVariants['15'] ?? arVariants.values.firstOrNull;
  final List<String> lookPhotos;

  /// Пусто — блока «История» в шторке нет. Не у каждого городового есть
  /// авторский текст, и заполнять рыбой нечего.
  final List<StoryBlock> story;

  /// Тайный текст: тот же набор блоков, что история, но виден только при
  /// включённом тайном слое (`ds/patterns.md`). Пусто — у городового тайны
  /// нет, и значка на карте у него не будет: отдельного флага нет нарочно,
  /// признак — наличие текста (`directives/directive_content_admin.md`).
  /// Заголовок тайного блока — отдельная строка над текстом (макет
  /// `877:6549`). Пусто — блок начинается сразу с текста.
  final String secretTitle;

  final List<StoryBlock> secret;

  final List<String> sets;

  bool get hasStory => story.isNotEmpty;

  bool get hasSecret => secret.isNotEmpty;

  /// Коллекции городового, как их видит фильтр.
  ///
  /// К наборам из контента добавляется [secretSet] — всем, у кого есть
  /// тайное, и только пока тайный слой включён. В контенте её нет:
  /// появился тайный текст — городовой в «ОА» сам, руками не проставлять.
  List<String> setsFor({required bool secretLayer}) => [
        ...sets,
        if (secretLayer && hasSecret && !sets.contains(secretSet)) secretSet,
      ];

  /// Файлы городового, которые докачиваются заранее: всё тяжёлое,
  /// чего нет в сборке. Решает каждый файл сам за себя: у городового,
  /// приехавшего фоновым обновлением, в сборке нет ничего.
  List<String> heavyFor(Snapshot snapshot) => [
        for (final path in [
          if (videoSheetUrl case final v?) v,
          ...lookPhotos,
          ...arVariants.values,
        ])
          if (!snapshot.inBundle(path)) path,
      ];
  bool get hasLookPhotos => lookPhotos.isNotEmpty;

  /// Тот же городовой в другой точке. Нужен только стенду: перенести
  /// фигурку к тестировщику и проверить «Нашёл!», не обходя город.
  Gorodovoy movedTo(double newLat, double newLon) => Gorodovoy(
        id: id,
        name: name,
        status: status,
        lat: newLat,
        lon: newLon,
        address: address,
        findRadiusM: findRadiusM,
        locateHint: locateHint,
        idlePreset: idlePreset,
        posterUrl: posterUrl,
        figureBox: figureBox,
        story: story,
        secret: secret,
        secretTitle: secretTitle,
        lookPhotos: lookPhotos,
        sets: sets,
        videoSheetUrl: videoSheetUrl,
        videoSheetFirstUrl: videoSheetFirstUrl,
        arVariants: arVariants,
        badgeOnDark: badgeOnDark,
      );

  static Gorodovoy _from(
          Map<String, dynamic> raw, Map<String, String> setNames) =>
      Gorodovoy(
        id: raw['id'] as String,
        name: typograph(raw['name'] as String),
        status: raw['status'] as String,
        // Координаты в снапшоте бывают и целыми (`lat: 55`), и дробными —
        // JSON не различает, а Dart различает. `num` берёт оба.
        lat: (raw['lat'] as num).toDouble(),
        lon: (raw['lon'] as num).toDouble(),
        address: typograph(raw['address'] as String),
        findRadiusM: (raw['findRadiusM'] as num).toInt(),
        locateHint: typograph(raw['locateHint'] as String),
        idlePreset: raw['idlePreset'] as String,
        posterUrl: _root + (raw['posterUrl'] as String),
        // Старый снапшот рамки не знает — тогда считаем, что фигурка
        // занимает квадрат целиком, и оттиск встаёт как раньше.
        figureBox: [
          for (final v in (raw['figureBox'] as List? ?? const [0, 0, 1, 1]))
            (v as num).toDouble(),
        ],
        badgeOnDark: raw['badgeOnDark'] == true,
        videoSheetUrl: raw['videoSheetUrl'] == null
            ? null
            : _root + (raw['videoSheetUrl'] as String),
        videoSheetFirstUrl: raw['videoSheetFirstUrl'] == null
            ? null
            : _root + (raw['videoSheetFirstUrl'] as String),
        arVariants: {
          for (final e in ((raw['arVariants'] as Map?) ?? const {}).entries)
            e.key as String: _root + (e.value as String),
        },
        lookPhotos: [
          for (final p in (raw['lookPhotos'] as List? ?? const []))
            _root + (p as String),
        ],
        story: [
          for (final b in (raw['story'] as List? ?? const []))
            StoryBlock._from(b as Map<String, dynamic>),
        ],
        secret: [
          for (final b in (raw['secret'] as List? ?? const []))
            StoryBlock._from(b as Map<String, dynamic>),
        ],
        secretTitle: typograph((raw['secretTitle'] as String?) ?? ''),
        // В карточке — id наборов (`grifony`), на чипе — имя («Грифоны»).
        // Id, которого нет среди наборов снапшота, пропускаем: набор
        // в черновике или в архиве в снапшот не попадает, и группировки
        // по нему нет (`directive_content_admin.md`, «Наборы»).
        sets: [
          for (final id in (raw['sets'] as List? ?? const []))
            if (setNames[id] case final name?) name,
        ],
      );
}

/// Снапшот целиком.
class Snapshot {
  const Snapshot({
    required this.version,
    required this.gorodovye,
    this.heavyBundled = true,
    this.sheetBundled = true,
    this.bundled,
  });

  /// Номер сборки снапшота. Больше — новее: по нему фоновое обновление
  /// понимает, что на хостинге есть что качать (`snapshot_update.dart`).
  final int version;

  /// Какие файлы снапшота лежат в сборке (пути `assets/snapshot/…`).
  /// `null` — список не прочитан, и считается, что в сборке всё, как
  /// было до фонового обновления (тесты, витрина).
  final Set<String>? bundled;

  /// Лежит ли файл в сборке. Нет — берётся из кэша на телефоне или
  /// с хостинга (`data/media.dart`).
  bool inBundle(String path) => bundled?.contains(path) ?? true;

  /// Тот же снапшот с другим составом — для стенда, который переносит
  /// городовых, и для обновления, которое меняет их целиком.
  Snapshot withGorodovye(List<Gorodovoy> list) => Snapshot(
        version: version,
        gorodovye: list,
        heavyBundled: heavyBundled,
        sheetBundled: sheetBundled,
        bundled: bundled,
      );

  final List<Gorodovoy> gorodovye;

  /// Лежит ли тяжёлый слой — клипы, фото, фигурки для камеры — внутри
  /// сборки. Да — экраны берут файлы из ассетов и в сеть не ходят.
  /// Нет — из кэша на телефоне или с хостинга (`data/media.dart`).
  /// Метку ставит `app/tool/snapshot_to_assets.py`; старый снапшот её
  /// не знает, и тогда всё в сборке, как было.
  final bool heavyBundled;

  /// Лежат ли в сборке клипы шторки. Лёгкий слой несёт их облегчёнными
  /// (480 точек, 24 кадра/с): без этого клип докачивался прямо на открытии
  /// шторки и подменял постер рывком (автор, 11.09.2026). Фото и фигурки
  /// для камеры по-прежнему докачиваются — их не видно в первую секунду.
  final bool sheetBundled;

  Gorodovoy? byId(String id) {
    for (final g in gorodovye) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Снапшот из сборки.
  static Future<Snapshot> load([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    return parse(
      await b.loadString('${_root}content.json'),
      await b.loadString('${_root}version.json'),
      bundled: await _bundledFiles(b),
    );
  }

  /// Что из снапшота лежит в сборке — по списку ассетов. Список не
  /// прочитался (тестовый бандл без него) — `null`, «в сборке всё».
  static Future<Set<String>?> _bundledFiles(AssetBundle bundle) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      return {
        for (final a in manifest.listAssets())
          if (a.startsWith(_root)) a,
      };
    } catch (_) {
      return null;
    }
  }

  /// Разобрать `content.json` и `version.json` — из сборки или скачанные.
  static Snapshot parse(String contentJson, String versionJson,
      {Set<String>? bundled}) {
    final content = jsonDecode(contentJson) as Map<String, dynamic>;
    final meta = jsonDecode(versionJson) as Map<String, dynamic>;
    final setNames = <String, String>{
      for (final raw in (content['sets'] as List? ?? const []))
        (raw as Map<String, dynamic>)['id'] as String:
            (raw['name'] as String?) ?? raw['id'] as String,
    };
    return Snapshot(
      version: (meta['version'] as num).toInt(),
      heavyBundled: meta['heavyBundled'] as bool? ?? true,
      sheetBundled: meta['sheetBundled'] as bool? ??
          (meta['heavyBundled'] as bool? ?? true),
      bundled: bundled,
      gorodovye: [
        for (final g in content['gorodovye'] as List)
          Gorodovoy._from(g as Map<String, dynamic>, setNames),
      ],
    );
  }
}
