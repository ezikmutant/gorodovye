// Блок тайного текста в шторке.
//
// **Макет:** `Screen/FindDetails` с блоком «Сериал» (`877:6549`). Стоит
// между спойлерами и историей, отделяется снизу полоской: тайное — врезка
// в карточку, а не её продолжение.
//
// Виден только при включённом тайном слое (`ds/patterns.md`, «Тайный слой»).
// Признак того, что тайное есть, — наличие текста, отдельного флага нет.
//
// Текст набирается тем же `Story`, что и история: разметку разбирает
// публикация, приложение только рисует.

import 'package:flutter/widgets.dart';

import '../../../data/content.dart';
import '../../../ds/ds.dart';
import 'story.dart';

class SecretBlock extends StatelessWidget {
  const SecretBlock({super.key, required this.title, required this.blocks});

  final String title;
  final List<StoryBlock> blocks;

  /// Числа из макета: сова 48, зазор 8, поля до полоски 12.
  static const _owl = 48.0;
  static const _gap = Space.s8;
  static const _beforeRule = Space.s12;

  @override
  Widget build(BuildContext context) {
    final ink = DsInk.of(context);
    return Container(
      padding: const EdgeInsets.only(bottom: _beforeRule),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: S.borderStrong)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SecretOwl(size: _owl, color: ink.textDefault),
          const SizedBox(height: _gap),
          if (title.isNotEmpty) ...[
            Text(title, style: T.headingLg.copyWith(color: ink.textDefault)),
            const SizedBox(height: _gap),
          ],
          Story(blocks: blocks),
        ],
      ),
    );
  }
}
