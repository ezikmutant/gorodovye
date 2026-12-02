// Экран «Находки» — альбом собранных городовых.
//
// **Первый боевой экран продукта.** До него всё жило в песочницах каталога:
// там экран стоит в рамке 375×812 на сером фоне, рядом кнопки-переключатели,
// а сверху нарисована ненастоящая строка статуса. Здесь всё иначе — экран
// занимает телефон целиком, строку статуса рисует система, а места под неё
// просит `SafeArea`.
//
// **Что взято из макета:** `Screen/Collection` `325:458`, пустой альбом —
// `325:421`, пустой фильтр — `727:5850`. Раскладка описана
// в `ds/screens/collection.md`, пустые состояния — в `ds/patterns.md`.
//
// **Данные настоящие.** Городовые приезжают из снапшота, собранного
// в лаборатории (`lib/data/content.dart`); мок остался только на находках —
// их источника не существует, пока никто не гулял по городу
// (`directives/directive_wire_flutter.md`).

import 'package:flutter/widgets.dart';

import '../../data/app_data.dart';
import '../../data/content.dart';
import '../../data/finds.dart';
import '../../ds/ds.dart';
import '../shell.dart';
import '../stand_switch.dart';
import '../find/parts/sheet_video.dart';
import 'parts/find_card.dart';
import '../../data/snapshot_image.dart';
import '../../data/analytics.dart';

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key});

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

/// Находка вместе с городовым, которого нашли: карточке нужно и то и другое.
typedef _Item = ({Gorodovoy who, Find find});

class _CollectionScreenState extends State<CollectionScreen> {
  /// Сортировка — один из трёх, значит строки с галочкой (`716:5669`).
  static const _orders = ['Сначала новые', 'Сначала старые', 'По алфавиту'];
  String _order = _orders.first;

  /// Что открыто. Одновременно — ничего: две панели разом закрыли бы
  /// половину альбома, а обе они про один и тот же список.
  bool _sortOpen = false;
  bool _datesOpen = false;

  DsDateRange? _range;

  /// Какой месяц показывает календарь. `null` — ещё ни разу не листали,
  /// показываем месяц последней находки.
  DateTime? _month;

  /// Выбранные коллекции. Считаются только те, у которых сейчас есть чип
  /// (`_activeSets`): выключили тайный слой при выбранной «ОА» — выбор
  /// молча перестаёт действовать, а не прячет весь альбом.
  final _picked = <String>{};

  /// Точка у кнопки сортировки — **только от коллекций**.
  ///
  /// Порядок сам по себе ничего не прячет: альбом тот же, просто в другой
  /// последовательности, и это видно с первого взгляда. Точка сообщает
  /// «часть находок сейчас не показана», и вешать её на сортировку значит
  /// пугать зря (решение автора 2026-09-09; прежняя запись в
  /// `ds/screens/collection.md` отменена).
  bool _sortApplied(List<String> options) => _activeSets(options).isNotEmpty;

  Set<String> _activeSets(List<String> options) =>
      _picked.where(options.contains).toSet();

  /// Чипы «Коллекций» — из того, что уже в альбоме, а не из всего города:
  /// чип, по которому в альбоме заведомо пусто, — тупик.
  List<String> _setOptions(List<_Item> collected, bool secretLayer) =>
      setOptions([for (final i in collected) i.who], secretLayer: secretLayer);

  void _closePanels() {
    if (_sortOpen || _datesOpen) {
      setState(() {
        _sortOpen = false;
        _datesOpen = false;
      });
    }
  }

  static const _pad = Space.s16;
  static const _gap = Space.s16;

  // ── данные ────────────────────────────────────────────────────────────

  /// Находки вместе с городовыми, в порядке появления в альбоме.
  ///
  /// Порядок хронологический и **канонический**: от него считаются оттиски.
  /// Сортировка меняет только показ.
  List<_Item> _collected(Snapshot snapshot, Finds finds) {
    final out = <_Item>[];
    for (final find in finds.items) {
      final who = snapshot.byId(find.gorodovoyId);
      // Городового могли переименовать или убрать из контента — тогда
      // находки на него больше нет. Пустая карточка без имени и фигурки
      // хуже, чем её отсутствие.
      if (who != null) out.add((who: who, find: find));
    }
    out.sort((a, b) => a.find.foundAt.compareTo(b.find.foundAt));
    return out;
  }

  /// Оттиски: по одному на находку, закреплены навсегда.
  ///
  /// Считаются в хронологическом порядке, а не в порядке показа. Иначе
  /// пересортировка альбома перекрашивала бы оттиски, а они обязаны стоять
  /// там же и тем же цветом при каждом открытии (`ds/patterns.md`).
  Map<String, FindStamp> _stamps(List<_Item> collected) {
    final who = [
      for (final i in collected)
        (id: i.who.id, figureBottom: i.who.figureBottom),
    ];
    final made = FindStamp.forAll(who);
    return {for (final (n, item) in who.indexed) item.id: made[n]};
  }

  /// Что показать: отбор датами и коллекциями плюс порядок.
  List<_Item> _shown(List<_Item> collected, bool secretLayer) {
    final range = _range;
    final options = _setOptions(collected, secretLayer);
    final out = [
      for (final item in collected)
        if ((range == null || range.contains(_day(item.find.foundAt))) &&
            inSets(item.who, _picked,
                options: options, secretLayer: secretLayer))
          item,
    ];
    switch (_order) {
      case 'Сначала старые':
        out.sort((a, b) => a.find.foundAt.compareTo(b.find.foundAt));
      case 'По алфавиту':
        out.sort((a, b) => a.who.name.compareTo(b.who.name));
      default:
        out.sort((a, b) => b.find.foundAt.compareTo(a.find.foundAt));
    }
    return out;
  }

  /// Дата без времени: календарь оперирует днями, а не мгновениями.
  static DateTime _day(DateTime v) => DateTime(v.year, v.month, v.day);

  /// «1 городовой», «2 городовых», «11 городовых», «21 городовой».
  ///
  /// Правило русского счёта, а не «добавить -ых»: при наборе в одну находку
  /// счётчик иначе сказал бы «1 городовых».
  static String _counter(int n) =>
      '$n ${n % 10 == 1 && n % 100 != 11 ? 'городовой' : 'городовых'}';

  // ── экран ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final data = AppData.of(context);
    final snapshot = data.snapshot;

    // Снапшот ещё читается — показываем скелетон, а не пустоту. Форма
    // будущего содержимого видна до того, как оно пришло
    // (`ds/screens/service.md`).
    final loading = snapshot == null;
    final collected =
        loading ? const <_Item>[] : _collected(snapshot, data.finds);
    final shown =
        loading ? const <_Item>[] : _shown(collected, data.secretLayer);
    final setOptions = _setOptions(collected, data.secretLayer);
    final filtered = _sortApplied(setOptions);
    final stamps = loading ? const <String, FindStamp>{} : _stamps(collected);

    // Два разных пустых состояния, и путать их нельзя (`ds/patterns.md`).
    final albumEmpty = !loading && collected.isEmpty;
    final filterEmpty = !loading && collected.isNotEmpty && shown.isEmpty;

    // Фон экрана — `surface-subtle` (`308:2101`). Карточки на нём белые,
    // и разницу видно только на правильном сером: на бумаге они сливаются.
    return ColoredBox(
      color: S.surfaceSubtle,
      child: Stack(
        children: [
          // SafeArea — главное отличие боевого экрана от песочницы.
          //
          // У телефона край экрана занят системой: сверху часы и батарея,
          // снизу полоска жеста «домой», у некоторых моделей ещё и вырез
          // под камеру. `SafeArea` спрашивает у системы, сколько она себе
          // забрала, и отступает ровно на столько. Числом это не задать:
          // у каждой модели свои поля, и на старых андроидах их нет вовсе.
          //
          // `bottom: false` — снизу отступ не нужен: там плавает таб-бар,
          // и он сам отодвинут от края.
          SafeArea(
            bottom: false,
            child: albumEmpty || filterEmpty
                ? _emptyLayout(context,
                    albumEmpty: albumEmpty, data: data, filtered: filtered)
                : CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: _header(
                          context,
                          data: data,
                          filtered: filtered,
                          // Во время загрузки числа ещё нет, и врать нечем:
                          // на месте счётчика стоит полоса той же высоты.
                          // Показать «0 городовых» значило бы сообщить
                          // результат, которого ещё не считали.
                          counter: loading ? null : _counter(shown.length),
                        ),
                      ),
                      SliverPadding(
                        // Снизу резервируем таб-бар **плюс системную панель**.
                        //
                        // Прокрутка идёт под панель: у внешней `SafeArea` снизу
                        // отступа нет намеренно — иначе под ней осталась бы
                        // мёртвая полоса, а карточки должны уезжать под неё,
                        // как под таб-бар. Раз так, её высоту обязан заложить
                        // этот отступ, иначе последний ряд не доскроллить.
                        // На Galaxy S25 это 48 точек, на телефоне с жестами —
                        // около 24, так что число берётся у системы.
                        padding: EdgeInsets.fromLTRB(
                            _pad,
                            0,
                            _pad,
                            Navbar.reserve +
                                MediaQuery.paddingOf(context).bottom),
                        sliver: _grid(shown, stamps, loading: loading),
                      ),
                    ],
                  ),
          ),
          // Клик мимо закрывает панель. Барьер лежит **под** шапкой, иначе
          // он съедал бы нажатия по самим кнопкам, и переключиться
          // с фильтров на календарь было бы нельзя с одного тапа.
          if (_sortOpen || _datesOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closePanels,
              ),
            ),
          // Панели висят под своими кнопками. Выпадающее принадлежит тому,
          // из чего выпало: панель сортировки выровнена по правому краю
          // своей кнопки, календарь занимает ширину экрана.
          //
          // Панель открывается **поверх** пустого состояния, а не вместо
          // него: иначе фильтр, который всё спрятал, нечем было бы снять
          // (`ds/screens/collection.md`).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(
                    top: Space.s24 + Sizes.touchMin + Space.s8),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _pad),
                    child: Stack(
                      alignment: Alignment.topRight,
                      children: [
                        DsPopover(
                            open: _sortOpen, child: _sortPanel(setOptions)),
                        DsPopover(
                            open: _datesOpen, child: _calendar(collected)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Пустое состояние занимает остаток экрана под шапкой.
  ///
  /// Прокрутки здесь нет: прокручивать нечего. Но шапка остаётся — в ней
  /// кнопки фильтров, и без них из состояния «фильтр ничего не нашёл»
  /// не выбраться.
  Widget _emptyLayout(BuildContext context,
          {required bool albumEmpty,
          required AppData data,
          required bool filtered}) =>
      Column(
        children: [
          // Счётчик скрыт в обоих пустых состояниях — так в макете
          // (`325:421` и `727:5850`). «0 городовых» над словами «таких
          // городовых нет» — счёт недостачи, а мы её не считаем.
          _header(context,
              data: data,
              counter: null,
              filtered: filtered,
              // В пустом альбоме фильтровать нечего, и кнопки сортировки
              // и календаря обещали бы настройку, которой нет — то же
              // правило, что у пустой группы коллекций. В пустом фильтре
              // они остаются: только ими фильтр и снимается.
              controls: !albumEmpty),
          Expanded(
            child: Padding(
              // Снизу таб-бар с системной панелью, и блок обязан встать
              // выше них. В макете фильтрового кадра отбивка `space-80`
              // отмерена от края экрана 812 с навбаром внутри — здесь она
              // складывается из настоящего резерва под таб-бар.
              padding: EdgeInsets.only(
                  bottom:
                      Navbar.reserve + MediaQuery.paddingOf(context).bottom),
              child: Center(
                child: albumEmpty
                    ? DsEmptyState(
                        // Спящий в пустом альбоме — всегда третий вариант,
                        // и он **двигается** (клип от автора 10.09.2026).
                        // Случайный выбор из трёх — правило AR, когда рядом
                        // никого нет; к альбому оно не относится.
                        //
                        // Клип залит фоном `surface-subtle` — тем же, что
                        // у альбома, — поэтому квадрат видео с фоном
                        // не спорит (`screens/find/parts/sheet_video.dart`).
                        figure: const AssetImage(_sleepingStill),
                        // Пока клип заводится — его точный первый кадр,
                        // неподвижно: подмену на видео не видно (бесшовный
                        // старт, автор 11.09.2026). Клип и кадр собирает
                        // `app/tool/figures_to_assets.py`.
                        motion: const SheetVideo(
                          asset: 'assets/figures/sleeping-3.mp4',
                          poster: Image(
                            image: AssetImage(
                                'assets/figures/sleeping-3.first.webp'),
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                        title: M.albumEmptyTitle,
                        hint: M.albumEmptyHint,
                        action: DsButton(
                          label: L.lookOnMap,
                          icon: DsIconName.mapPin,
                          type: DsButtonType.secondary,
                          size: DsButtonSize.sm,
                          onPressed: () => Shell.of(context).go(DsTab.map),
                        ),
                      )
                    : const DsEmptyState(
                        figure: AssetImage('assets/figures/nothing-found.webp'),
                        // Городовой с лупой тоже движется (клип автора
                        // 11.09.2026), с тем же бесшовным стартом.
                        motion: SheetVideo(
                          asset: 'assets/figures/nothing-found.mp4',
                          poster: Image(
                            image: AssetImage(
                                'assets/figures/nothing-found.first.webp'),
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                        title: M.filterEmptyTitle,
                        hint: M.filterEmptyHint,
                        // Кнопки нет намеренно. Вести некуда: человек уже
                        // в альбоме, и всё, что нужно, — снять фильтр
                        // кнопкой, которая и так в шапке.
                      ),
              ),
            ),
          ),
        ],
      );

  /// Спящий городовой пустого альбома — неподвижный кадр под клипом.
  static const _sleepingStill = 'assets/figures/sleeping-3.webp';

  /// `CollectionHeader` (`716:5669`): имя крупно, счётчик под ним,
  /// справа две кнопки — сортировка и календарь.
  Widget _header(BuildContext context,
          {required AppData data,
          required String? counter,
          required bool filtered,
          bool controls = true}) =>
      Padding(
        // Зазор под строкой состояния, а **не** координата от края экрана.
        // В макете заголовок стоит на y=44 при строке состояния 44, то есть
        // зазор там 8. На Galaxy S25 строка состояния 34, и тот же зазор
        // ставит заголовок на 10 точек выше, чем нарисовано. Высоту чужой
        // строки состояния наследовать нельзя — она у каждого своя;
        // задаётся только зазор, и он тут выбран глазами на телефоне.
        padding: const EdgeInsets.fromLTRB(_pad, Space.s24, _pad, Space.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.touchMin),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text('Находки',
                        style: T.display4xl
                            .copyWith(color: InkMode.light.textDefault)),
                  ),
                  // Открытая панель держит кнопку в нажатом виде — так это
                  // нарисовано и здесь, и на карте (`474:5221`).
                  if (controls) ...[
                    DsIconButton(
                      icon: DsIconName.slidersHorizontal,
                      type: DsIconButtonType.ghost,
                      active: _sortOpen,
                      dot: filtered,
                      onPressed: () => setState(() {
                        _sortOpen = !_sortOpen;
                        if (_sortOpen) _datesOpen = false;
                      }),
                    ),
                    // Зазор 8 — так в макете `727:5850`: Sort на x=0,
                    // DateRange на x=52 при ширине 44.
                    const SizedBox(width: Space.s8),
                    DsIconButton(
                      icon: DsIconName.calendar,
                      type: DsIconButtonType.ghost,
                      active: _datesOpen,
                      dot: _range != null,
                      onPressed: () => setState(() {
                        _datesOpen = !_datesOpen;
                        if (_datesOpen) _sortOpen = false;
                      }),
                    ),
                  ],
                ],
              ),
            ),
            // Зазор 4: в макете `CollectionHeader` имеет gap 4, а не 12.
            const SizedBox(height: Space.s4),
            StandSwitch(
              data: data,
              child: counter == null
                  ? SizedBox(height: T.bodySm.fontSize! * T.bodySm.height!)
                  : Text(counter,
                      style: T.bodySm.copyWith(color: InkMode.light.textMuted)),
            ),
          ],
        ),
      );

  /// Панель сортировки и коллекций (`716:5669`).
  ///
  /// Группа «Коллекции» — только когда есть что выбирать: пустая группа
  /// обещает настройку, которой не существует (`ds/screens/collection.md`).
  /// «ОА» в ней появляется с тайным слоем.
  Widget _sortPanel(List<String> setOptions) => DsFilterPanel(groups: [
        DsFilterChoice(
          title: 'Сортировка',
          options: _orders,
          selected: _order,
          onPick: (v) {
            Analytics.filter('сортировка', v, 'альбом');
            setState(() => _order = v);
          },
        ),
        if (setOptions.isNotEmpty)
          DsFilterChips(
            title: 'Коллекции',
            options: setOptions,
            selected: _activeSets(setOptions),
            onToggle: (c) => setState(() {
              if (!_picked.remove(c)) {
                _picked.add(c);
                Analytics.filter('коллекция', c, 'альбом');
              }
            }),
            onClear: () {
              Analytics.filter('сброс коллекций', '', 'альбом');
              setState(_picked.clear);
            },
          ),
      ]);

  /// Календарь стоит отдельно, за своей кнопкой: он не про «какие
  /// показывать», а про «когда собирали». Точки под числами — дни сборов.
  Widget _calendar(List<_Item> collected) {
    final days = {for (final i in collected) _day(i.find.foundAt)};
    final last = days.isEmpty
        ? _day(DateTime.now())
        : days.reduce((a, b) => a.isAfter(b) ? a : b);
    return Container(
      width: 375 - _pad * 2,
      decoration: BoxDecoration(
        color: S.surfaceDefault,
        borderRadius: BorderRadius.circular(Radii.card),
        boxShadow: Shadows.lg,
      ),
      padding: const EdgeInsets.all(Space.s16),
      child: DsCalendar(
        month: _month ?? last,
        marked: days,
        range: _range,
        last: last,
        onMonthChanged: (m) => setState(() => _month = m),
        onRangeChanged: (r) {
          Analytics.filter('даты', r == null ? 'сброс' : 'выбраны', 'альбом');
          setState(() => _range = r);
        },
      ),
    );
  }

  /// Сетка в две колонки, ряды равняются по высокой карточке.
  ///
  /// **Не `SliverGrid`.** Он требует наперёд задать пропорцию ячейки, то есть
  /// её высоту, — и тогда высота перестаёт зависеть от имени. Имя в три
  /// строки такую ячейку переполнит, а если все имена короткие, внизу
  /// останется дыра. Правило обратное: высоту задаёт контент.
  ///
  /// Поэтому ряд — `Row` внутри `IntrinsicHeight`: он мерит обе карточки
  /// и берёт высоту той, у которой имя длиннее. Вторая её добирает —
  /// `CrossAxisAlignment.stretch`, — и белый блок дотягивается до низа ряда,
  /// а не обрывается посередине.
  ///
  /// Ширина колонки при этом нигде не прибита: `Expanded` делит доступную
  /// ширину пополам, какой бы она ни была.
  Widget _grid(List<_Item> shown, Map<String, FindStamp> stamps,
      {required bool loading}) {
    // Во время загрузки — шесть заглушек: столько влезает в экран,
    // и ровно столько карточек в частотном кадре макета.
    final count = loading ? 6 : shown.length;
    return SliverList.builder(
      itemCount: (count + 1) ~/ 2,
      itemBuilder: (context, row) => Padding(
        padding: EdgeInsets.only(bottom: row * 2 + 2 < count ? _gap : 0),
        child: IntrinsicHeight(
          // **Правая карточка кладётся первой, левая рисуется поверх.**
          //
          // Оттиск вылезает за свою карточку вправо — так он и задуман,
          // печать не помещается в рамку. Но виджеты рисуются в порядке
          // списка, и при обычном порядке правая карточка ложилась поверх
          // оттиска левой, срезая ему половину. На телефоне это видно
          // сразу (автор, 2026-09-09: «штампик должен всегда стоять
          // верхним»).
          //
          // `textDirection: rtl` разворачивает **раскладку**: первый
          // ребёнок встаёт справа. Порядок рисования при этом остаётся
          // порядком списка — правая рисуется первой, левая поверх неё
          // вместе со своим оттиском. Влево оттиск не вылезает никогда:
          // полоса начинается с 0.416 ширины фигурки.
          //
          // На текст внутри карточек это не влияет: `Row` меняет только
          // своё направление, а не `Directionality` поддерева.
          child: Row(
            textDirection: TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final col in const [1, 0]) ...[
                if (col == 0) const SizedBox(width: _gap),
                Expanded(
                  child: row * 2 + col < count
                      ? (loading
                          ? const FindCard.skeleton()
                          : _card(shown[row * 2 + col], stamps))
                      // Нечётное число находок: место второй карточки
                      // остаётся пустым, а не растягивает первую на
                      // всю ширину.
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(_Item item, Map<String, FindStamp> stamps) => FindCard(
        name: item.who.name,
        date: item.find.stamped,
        stamp: stamps[item.who.id]!,
        figure: SnapshotImage(item.who.posterUrl),
        // Фаза дыхания от вечного сида находки: соседи не дышат в такт,
        // и у каждой карточки она всегда одна и та же.
        breathPhase: (stableSeed(item.who.id) % 1000) / 1000,
        // Тап по карточке открывает шторку найденного. Открывает её
        // оболочка, а не экран: шторка накрывает и таб-бар.
        onTap: () {
          Analytics.cardOpened(item.who.id, 'альбом');
          Shell.of(context).openFind(item.who);
        },
      );
}
