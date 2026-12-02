// Строковые переменные из `ds/foundation.md`.
//
// Тексты кнопок и сообщений живут здесь, а не набираются на экране:
// формулировка меняется в одном месте и расходится по всем экранам. Это же
// готовый ключ для локализации.
//
// `L` и `M` различаются по роли и разведены намеренно: `label-` — надпись на
// управляющем элементе, `msg-` — сообщение системы о её собственном состоянии.
// Подписи короткие и почти не меняются, сообщения переписываются чаще всего и
// правятся редактурой отдельно от интерфейса.

/// Подписи управляющих элементов.
abstract final class L {
  static const found = 'Нашёл!';
  static const trustMe = 'Я нашел, поверить мне';
  static const gpsFar = 'По GPS городовой далеко';
  static const showMap = 'Показать на карте';
  static const retry = 'Повторить';
  static const removeFind = 'Убрать из находок';
  static const undoWindow = 'Ещё 10 секунд';

  /// Уведомление о находке в шторке (Figma `790:7172`) и его действие
  /// с живым отсчётом окна: «Убрать (10)», «Убрать (9)»…
  static const foundToast = 'Ура, находка в альбоме!';
  static String removeFor(int seconds) => 'Убрать ($seconds)';

  /// Подзаголовок окна отмены с живым отсчётом.
  ///
  /// Число меняется каждую секунду, и вместе с ним форма слова: «5 секунд»,
  /// «3 секунды», «1 секунда». Застывшие «Ещё 5 секунд» на пятой секунде
  /// из пяти врали бы (автор, 10.09.2026: «таймер не отсчитывается»).
  static String undoWindowFor(int seconds) {
    final n = seconds % 100;
    final word = (n % 10 == 1 && n != 11)
        ? 'секунда'
        : (n % 10 >= 2 && n % 10 <= 4 && (n < 12 || n > 14))
            ? 'секунды'
            : 'секунд';
    return 'Ещё $seconds $word';
  }

  static const next = 'Дальше';
  static const start = 'Начать';
  static const skip = 'Пропустить';

  /// Маршрут в Яндекс Картах. **Черновая подпись** — кнопки нет в макете,
  /// добавлена по просьбе автора 10.09.2026 до отрисовки.
  static const route = 'Маршрут в Яндекс.Картах';

  /// Кнопка пустого альбома (`325:421`). Не «На карту»: в макете подпись
  /// длиннее и с предлогом, и рядом стоит глиф `map-pin`.
  static const lookOnMap = 'Посмотреть на карте';

  static const all = <String, String>{
    'label-found': found,
    'label-trust-me': trustMe,
    'label-gps-far': gpsFar,
    'label-show-map': showMap,
    'label-retry': retry,
    'label-remove-find': removeFind,
    'label-undo-window': undoWindow,
    'label-next': next,
    'label-start': start,
    'label-skip': skip,
    'label-route': route,
    'label-look-on-map': lookOnMap,
  };
}

/// Сообщения системы о собственном состоянии.
abstract final class M {
  static const offlineMap = 'Нет сети. Показываем, что успели загрузить';
  static const offlineAlbum =
      'Нет сети. Находки на месте — они хранятся на телефоне';
  static const saveFailed = 'Не удалось сохранить';

  /// Отправка нескольких снимков: подпись со ссылками легла в буфер обмена
  /// (Телеграм подпись к альбому не берёт). Системный тост поверх меню
  /// отправки, в макете его нет — потому и в `all` не входит.
  static const shareCaptionCopied =
      'Подпись со ссылками скопирована — её можно вставить к фото';

  // Пустые состояния альбома. Выписаны из макета дословно 2026-09-09
  // (`325:421` и `727:5850`) — до этого в документах они были пересказаны,
  // и пересказ разошёлся с макетом: кнопка называлась «На карту».
  static const albumEmptyTitle = 'Пока пусто';
  static const albumEmptyHint =
      'Городовые ждут на улицах. Когда ты их найдешь — соберутся здесь. \n'
      'Пойдём посмотрим?';

  static const filterEmptyTitle = 'Таких городовых нет';
  static const filterEmptyHint =
      'Попробуйте изменить фильтры или выбрать другие даты';

  static const all = <String, String>{
    'msg-offline-map': offlineMap,
    'msg-offline-album': offlineAlbum,
    'msg-save-failed': saveFailed,
    'msg-album-empty-title': albumEmptyTitle,
    'msg-album-empty-hint': albumEmptyHint,
    'msg-filter-empty-title': filterEmptyTitle,
    'msg-filter-empty-hint': filterEmptyHint,
  };
}
