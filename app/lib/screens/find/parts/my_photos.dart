// «Мои фото» в шторке найденного: `My photos` (`299:4514`).
//
// Свои снимки этого городового из камеры. Живут в приложении и привязаны
// к городовому: что привязалось, то привязалось, и удаляется только здесь
// (автор, 11.09.2026). Чистка галереи телефона их не трогает.
//
// Лента: снимки 139×269, зазор 12, прокрутка вбок. Лента уходит за правый
// край экрана — так видно, что она продолжается.

import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../data/finds.dart';
import '../../../ds/ds.dart';
import '../../../data/gallery.dart';
import '../../../data/analytics.dart';

class MyPhotos extends StatelessWidget {
  const MyPhotos({super.key, required this.photos, required this.onOpen});

  final List<MyPhoto> photos;

  /// Открыть снимок во весь экран.
  final ValueChanged<int> onOpen;

  static const _width = 139.0;
  static const _height = 269.0;

  /// Поделиться всеми снимками этого городового разом.
  Future<void> _share() {
    Analytics.share('карточка', photos.length);
    return PhoneGallery.share([for (final p in photos) p.path]);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Мои фото',
                    style:
                        T.headingLg.copyWith(color: InkMode.light.textDefault)),
              ),
              // Поделиться, а не «что это»: снимки свои, и первое, что
              // с ними делают, — показывают.
              DsIconButton(
                icon: DsIconName.share2,
                type: DsIconButtonType.secondary,
                size: DsIconButtonSize.sm,
                onPressed: _share,
              ),
            ],
          ),
          const SizedBox(height: Space.s12),
          SizedBox(
            height: _height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: photos.length,
              separatorBuilder: (_, __) => const SizedBox(width: Space.s12),
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => onOpen(i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: SizedBox(
                    width: _width,
                    height: _height,
                    // Пока снимок читается — заглушка тоном из макетов
                    // загрузки (`gray-200`).
                    child: ColoredBox(
                      color: S.borderDefault,
                      child: Image.file(
                        File(photos[i].path),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        // Файла нет — остаётся заглушка, а не значок ошибки.
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}
