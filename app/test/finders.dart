// Поиск текста в тестах — без разницы между обычным и неразрывным пробелом.
//
// Тексты интерфейса и контента проходят типограф (`ds/tokens/typograph.dart`):
// после коротких слов стоит неразрывный пробел. `find.text` сравнивает строку
// точь-в-точь и такой текст не узнаёт. Типографировать искомое тоже нельзя:
// часть надписей — оформление каталога, витринные подписи — через типограф
// не идёт, и тогда не нашлись бы они. Поэтому сравниваем, считая неразрывный
// пробел обычным: находится и то, и другое.
//
// Совпадения — как у `find.text`: виджет `Text` (строкой или `Text.rich`)
// и поле ввода. Внутренний `RichText` не считается, иначе каждый текст
// нашёлся бы дважды.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gorodovye/ds/tokens/typograph.dart';

String _plain(String s) => s.replaceAll(nbsp, ' ');

Finder findText(String text) {
  final want = _plain(text);
  return find.byWidgetPredicate(
    (widget) {
      if (widget is Text) {
        final value = widget.data ?? widget.textSpan?.toPlainText();
        return value != null && _plain(value) == want;
      }
      if (widget is EditableText) return _plain(widget.controller.text) == want;
      return false;
    },
    description: 'текст «$text»',
  );
}
