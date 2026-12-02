// Конфетти находки.
//
// Анимация Rive из маркетплейса (`12079-22976-confetti`), цвета перекрашены
// в палитру кита прямо в файле (11.09.2026): розовый — терракота
// `accent-500`, мятный — шалфей `success-500`, голубой — лаванда
// `info-500`, жёлтый — `warning-500`, зелёный — `accent-300`,
// фиолетовый — `blue-600`. Бэкап исходника —
// `Учебное/Rive/backups/2026-09-11-1523-confetti.rev`.
//
// Быстрый вариант до своей анимации (автор, 11.09.2026). Центр — точка
// нажатия: кнопка «Нашёл!» в шторке или городовой в камере.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:rive/rive.dart' as rive;

/// Один залп конфетти с центром в [at]. Играет один раз и сообщает
/// [onDone] — тот, кто показал, убирает его из дерева.

/// Поднят ли движок Rive. Ставит `main.dart`.
bool riveReady = false;

class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key, required this.at, required this.onDone});

  final Offset at;
  final VoidCallback onDone;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> {
  /// Файл читается один раз на запуск: залпов бывает несколько подряд,
  /// и каждый раз разбирать его заново незачем.
  static Future<rive.File?>? _file;

  /// Таймлайн `Confetti 1` — две секунды; к ним запас, чтобы последние
  /// частицы долетели, а не исчезли кадром.
  static const _life = Duration(milliseconds: 2200);

  /// Сторона залпа. Артборд квадратный, 512.
  static const _side = 440.0;

  rive.RiveWidgetController? _controller;
  Timer? _end;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    // Движок не поднялся (в Телеграме он грузится из сети, `main.dart`) —
    // праздник без конфетти, как и при незагрузившемся файле.
    if (!riveReady) {
      widget.onDone();
      return;
    }
    rive.File? file;
    try {
      file = await (_file ??= rive.File.asset(
        'assets/rive/confetti.riv',
        riveFactory: rive.Factory.rive,
      ));
    } catch (_) {
      _file = null;
    }
    if (!mounted) return;
    if (file == null) {
      // Не загрузилось — праздник без конфетти, но и без поломки.
      widget.onDone();
      return;
    }
    setState(() => _controller = rive.RiveWidgetController(file!));
    _end = Timer(_life, () {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _end?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return Stack(
      children: [
        Positioned(
          left: widget.at.dx - _side / 2,
          top: widget.at.dy - _side / 2,
          width: _side,
          height: _side,
          child: rive.RiveWidget(controller: controller, fit: rive.Fit.contain),
        ),
      ],
    );
  }
}
