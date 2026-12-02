// Какая карта под экраном.
//
// На телефоне — MapKit (`yandex_layer.dart`): нативная библиотека, в браузер
// она не собирается вовсе. В Телеграме приложение живёт в браузере, и там
// карта — веб-версия Яндекс Карт (`yandex_web_layer.dart`). Снаружи обе
// одинаковы: `mapAvailable`, `initMap`, `YandexLayer` и ручка `MapHandle`.

export 'map_handle.dart';
export 'yandex_layer.dart' if (dart.library.js_interop) 'yandex_web_layer.dart';
