// Ручка карты — общая у двух карт: MapKit на телефоне (`yandex_layer.dart`)
// и веб-карты Яндекса в Телеграме (`yandex_web_layer.dart`). Экран карты
// двигает камеру через неё и не знает, какая карта под ним.

import 'package:flutter/widgets.dart';

/// Ручка карты для экрана: подвинуть камеру, не зная про MapKit.
class MapHandle {
  const MapHandle(
      {required this.zoomBy, required this.showMe, required this.nextRule});

  /// Стенд: следующее правило слияния. Возвращает его название.
  final String Function() nextRule;

  /// Приблизить или отдалить на шаг.
  final void Function(double step) zoomBy;

  /// Показать меня: камера на то место, где стоит человек.
  ///
  /// Телефон не знает, где он, — камера возвращается к обзору всех
  /// городовых. Нерабочая кнопка хуже, чем кнопка, делающая ближайшее
  /// полезное.
  final VoidCallback showMe;
}
