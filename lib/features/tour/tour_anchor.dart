import 'package:flutter/widgets.dart';

import 'tour_controller.dart';

/// Помечает элемент, который обучающий тур может подсветить.
///
/// Обёртка не меняет раскладку: она лишь регистрирует контекст виджета в
/// [UltraTourController.anchors], чтобы оверлей вычислил прямоугольник.
class TourAnchor extends StatefulWidget {
  const TourAnchor({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<TourAnchor> createState() => _TourAnchorState();
}

class _TourAnchorState extends State<TourAnchor> {
  @override
  void initState() {
    super.initState();
    _scheduleRegister();
  }

  @override
  void didUpdateWidget(covariant TourAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      UltraTourController.instance.anchors.unregister(oldWidget.id, context);
    }
    _scheduleRegister();
  }

  /// Регистрируем после кадра: до него у нового элемента ещё нет размера.
  void _scheduleRegister() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      UltraTourController.instance.anchors.register(widget.id, context);
    });
  }

  @override
  void dispose() {
    UltraTourController.instance.anchors.unregister(widget.id, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
