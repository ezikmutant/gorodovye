// Набор истории городового.
//
// Текст приезжает из снапшота **уже разобранным** на блоки: разметку
// разбирает публикация, а не приложение (`directive_content_admin.md`).
// Здесь только рисование, и это принципиально — парсер в приложении
// означал бы, что ошибка разметки всплывает на телефоне, где её никто
// не починит, вместо сборки снапшота, где она видна.
//
// Блоков ровно три вида. Четвёртый нельзя добавить отсюда: он должен
// сперва появиться в редакторе и в разборе.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/content.dart';
import '../../../ds/ds.dart';
import '../../../data/analytics.dart';
import '../../../telegram/telegram.dart';

class Story extends StatefulWidget {
  const Story({super.key, required this.blocks});

  final List<StoryBlock> blocks;

  @override
  State<Story> createState() => _StoryState();
}

class _StoryState extends State<Story> {
  /// Распознаватели нажатий по ссылкам, по адресу.
  ///
  /// Они держат ресурсы и **обязаны быть убраны** — поэтому набор живёт
  /// в состоянии, а не строится на каждой перерисовке. Ключ — адрес:
  /// одна и та же ссылка в разных абзацах делит один распознаватель.
  final _taps = <String, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final t in _taps.values) {
      t.dispose();
    }
    super.dispose();
  }

  /// Ссылка открывается **снаружи**, в браузере телефона: внутреннего
  /// окна в приложении нет, и уводить человека из шторки в свою
  /// полустраницу было бы хуже, чем отдать его браузеру, откуда он
  /// вернётся кнопкой «назад».
  TapGestureRecognizer _tapFor(String href) => _taps.putIfAbsent(href, () {
        final uri = Uri.tryParse(href);
        return TapGestureRecognizer()
          ..onTap = uri == null
              ? null
              : () {
                  Analytics.link('история');
                  // В Телеграме ссылку открывает он сам.
                  if (Telegram.openLink(uri)) return;
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                };
      });

  List<StoryBlock> get blocks => widget.blocks;

  /// Втяжка списка и зазоры — из `ds/patterns.md`.
  ///
  /// Между абзацами и между пунктами списка одинаково `space-8`: так в
  /// макете, и одна отбивка на всю историю читается ровнее, чем два
  /// разных зазора (сверено с макетом 28.09.2026, было `space-12`).
  static const _indent = Space.s20;
  static const _betweenItems = Space.s8;
  static const _betweenBlocks = Space.s8;

  @override
  Widget build(BuildContext context) {
    final ink = DsInk.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, block) in blocks.indexed) ...[
          if (i > 0) const SizedBox(height: _betweenBlocks),
          switch (block.kind) {
            StoryKind.paragraph => _paragraph(block.spans, ink),
            StoryKind.bullets => _list(block, ink, numbered: false),
            StoryKind.numbers => _list(block, ink, numbered: true),
          },
        ],
      ],
    );
  }

  Widget _paragraph(List<StorySpan> spans, InkMode ink) =>
      Text.rich(_line(spans, ink));

  Widget _list(StoryBlock block, InkMode ink, {required bool numbered}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, item) in block.items.indexed) ...[
            if (i > 0) const SizedBox(height: _betweenItems),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Маркер в колонке фиксированной ширины, а не отбивкой
                // пробелом: у чисел разная ширина, и вторая строка пункта
                // обязана встать под первую, а не под маркер.
                SizedBox(
                  width: _indent,
                  child: Text(numbered ? '${i + 1}.' : '•',
                      style: _base.copyWith(color: ink.textDefault)),
                ),
                Expanded(child: Text.rich(_line(item, ink))),
              ],
            ),
          ],
        ],
      );

  /// Набор абзаца — `DS/Body/base`, снято с узла `301:1816` 2026-09-09.
  ///
  /// В `ds/patterns.md` было записано `DS/Body/sm` — ошибка документа,
  /// исправлена тогда же. История это основной текст карточки, и мельче
  /// подписи под кнопкой он быть не может.
  static final _base = T.bodyBase;

  /// Строка кусками: обычный текст и ссылки.
  ///
  /// **Подчёркивание ссылки обязательно, и это не оформление.** `text-link`
  /// против соседнего `text-default` даёт 2.04:1 при норме 3:1 для случая,
  /// когда цвет — единственный отличительный признак. Покрасить и на этом
  /// остановиться значит, что для части читателей ссылка сольётся с текстом
  /// (`ds/patterns.md`).
  TextSpan _line(List<StorySpan> spans, InkMode ink) => TextSpan(
        children: [
          for (final span in spans)
            TextSpan(
              text: span.text,
              recognizer: span.isLink ? _tapFor(span.href!) : null,
              style: span.isLink
                  ? _base.copyWith(
                      color: S.textLink,
                      decoration: TextDecoration.underline,
                      decorationColor: S.textLink,
                      decorationThickness: 1,
                    )
                  : _base.copyWith(color: ink.textDefault),
            ),
        ],
      );
}
