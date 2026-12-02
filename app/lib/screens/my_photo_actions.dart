// Кнопки своего снимка во весь экран: удалить, скачать, поделиться.
// Макет — `Просмотр снимка МОИ фото` (`698:4079`).
//
// Одни и те же в шторке городового и в камере, поэтому живут отдельно.

import 'dart:io';

import '../data/app_data.dart';
import '../data/finds.dart';
import '../data/gallery.dart';
import '../ds/ds.dart';
import 'photo_viewer.dart';
import '../data/analytics.dart';

List<PhotoAction> myPhotoActions(
  AppData data,
  List<MyPhoto> photos, {
  required void Function() onLastDeleted,
}) =>
    [
      // Удаляет только из приложения. Копия, скачанная в галерею, остаётся
      // у человека — это уже его файл.
      PhotoAction(DsIconName.trash, (i) {
        if (i >= photos.length) return;
        if (photos.length == 1) onLastDeleted();
        Analytics.deletePhotos('просмотр', 1);
        data.onPhotoDeleted(photos[i].path);
      }),
      // Копия в галерею телефона, «Картинки/Городовые».
      PhotoAction(DsIconName.download, (i) async {
        if (i >= photos.length) return;
        final file = File(photos[i].path);
        if (!await file.exists()) return;
        Analytics.download('просмотр', 1);
        await PhoneGallery.save(await file.readAsBytes(),
            'gorodovye_${photos[i].takenAt.millisecondsSinceEpoch}');
      }),
      PhotoAction(DsIconName.share2, (i) {
        if (i >= photos.length) return;
        Analytics.share('просмотр', 1);
        PhoneGallery.share([photos[i].path]);
      }),
    ];
