// Личные папки приложения — одинаково на Android и iOS.
//
// Пакет `path_provider` не ставился, поэтому папки считаются от системной
// временной (`Directory.systemTemp`):
//
// - Android: временная — `/data/user/0/<пакет>/cache`, её родитель — личная
//   папка приложения. Туда никто, кроме него, не пишет, и система не чистит
//   её сама, в отличие от `cache`.
// - iOS: временная — `<контейнер>/tmp`, её родитель — сам контейнер, и писать
//   в его корень нельзя. Там папки живут в `Library/Application Support`:
//   её система тоже не чистит и не показывает человеку.
//
// На Android пути прежние — уже сохранённые снимки и кэш остаются на месте.

import 'dart:io';

/// Папка [name] внутри личной папки приложения. Не создаётся — только путь.
Directory appDir(String name) {
  final container = Directory.systemTemp.parent.path;
  return Directory(Platform.isIOS
      ? '$container/Library/Application Support/$name'
      : '$container/$name');
}
