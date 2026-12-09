import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'tour_controller.dart';

/// Затемнение с «дыркой» под подсвечиваемый элемент и карточкой пояснения.
///
/// Оверлей ставится выше `Navigator` (см. `TourHost`), поэтому перекрывает и
/// диалоги, и полноэкранную карту. Пока тур активен, все нажатия вне карточки
/// перехватываются: действия выполняет сценарий, а не пользователь.
class TourOverlay extends StatefulWidget {
  const TourOverlay({super.key});

  @override
  State<TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<TourOverlay>
    with SingleTickerProviderStateMixin {
  final UltraTourController _tour = UltraTourController.instance;
  late final AnimationController _pulseController;
  Timer? _follow;
  int _followTicks = 0;
  int _seenPulse = 0;
  int _seenStrength = 1;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _tour.addListener(_onTourChanged);
    _onTourChanged();
  }

  void _onTourChanged() {
    if (_tour.pulse != _seenPulse) {
      _seenPulse = _tour.pulse;
      _seenStrength = _tour.pulseStrength;
      _pulseController.duration = Duration(
        milliseconds: _seenStrength >= 2 ? 1800 : 650,
      );
      _pulseController.forward(from: 0);
    }
    if (_tour.active) {
      _startFollow();
    } else {
      _stopFollow();
    }
  }

  /// Несколько секунд после смены шага следим за положением якоря: диалог
  /// появляется с анимацией, строки таблицы перестраиваются. Затем таймер
  /// останавливается, чтобы не будить кадры зря.
  void _startFollow() {
    // 20 тиков по 60 мс — примерно 1.2 с. Счётчик, а не DateTime.now(),
    // чтобы окно вело себя одинаково в тестах с виртуальным временем.
    _followTicks = 20;
    _follow ??= Timer.periodic(const Duration(milliseconds: 60), (timer) {
      if (!mounted || !_tour.active || _followTicks <= 0) {
        timer.cancel();
        _follow = null;
        return;
      }
      _followTicks--;
      setState(() {});
    });
  }

  void _stopFollow() {
    _follow?.cancel();
    _follow = null;
    _followTicks = 0;
  }

  @override
  void dispose() {
    _tour.removeListener(_onTourChanged);
    _follow?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  Rect? _holeRect(Size size) {
    final screen = Offset.zero & size;
    Rect? union;
    for (final id in _tour.anchorIds) {
      final rect = _tour.anchors.rect(id);
      if (rect == null) continue;
      final clipped = rect.intersect(screen);
      if (clipped.width < 1 || clipped.height < 1) continue;
      union = union == null ? clipped : union.expandToInclude(clipped);
    }
    if (union == null) return null;
    return union.inflate(5).intersect(screen);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_tour, _pulseController]),
      builder: (context, _) {
        if (!_tour.active) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final hole = _holeRect(size);
            final cardAtTop =
                hole != null &&
                hole.bottom > size.height - 230 &&
                hole.top > 230;
            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                    child: CustomPaint(
                      painter: _TourScrimPainter(
                        hole: hole,
                        dim: _tour.dim,
                        strongPulse: _seenStrength >= 2,
                        pulse: _pulseController.value,
                        pulseCenter: hole?.center,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: cardAtTop ? 16 : null,
                  bottom: cardAtTop ? null : 16,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _buildCard(),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCard() {
    final theme = Theme.of(context);
    return Material(
      color: AppColors.surfaceRaised,
      elevation: 16,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  _tour.step == 0
                      ? AppStrings.ultraTourIntroLabel
                      : AppStrings.ultraTourStep(_tour.step, _tour.totalSteps),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton(
                  key: const ValueKey('ultra-tour-skip'),
                  onPressed: _tour.skip,
                  child: const Text(AppStrings.ultraTourSkip),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                _tour.text,
                key: const ValueKey('ultra-tour-text'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_tour.canBack && !_tour.busy) ...[
                  TextButton(
                    key: const ValueKey('ultra-tour-back'),
                    onPressed: _tour.back,
                    child: const Text(AppStrings.ultraTourBack),
                  ),
                  const SizedBox(width: 4),
                ],
                if (_tour.busy) ...[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                ],
                FilledButton(
                  key: const ValueKey('ultra-tour-next'),
                  onPressed: _tour.busy ? null : _tour.next,
                  child: Text(
                    _tour.last
                        ? AppStrings.ultraTourDone
                        : AppStrings.ultraTourNext,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Затемнение с вырезанным прямоугольником и волной «нажатия».
class _TourScrimPainter extends CustomPainter {
  const _TourScrimPainter({
    required this.hole,
    required this.dim,
    required this.strongPulse,
    required this.pulse,
    required this.pulseCenter,
  });

  final Rect? hole;
  final bool dim;
  final bool strongPulse;
  final double pulse;
  final Offset? pulseCenter;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final full = Path()..addRect(screen);
    final holePath = hole == null
        ? null
        : (Path()..addRRect(
            RRect.fromRectAndRadius(hole!, const Radius.circular(12)),
          ));
    if (dim) {
      final scrim = holePath == null
          ? full
          : Path.combine(PathOperation.difference, full, holePath);
      canvas.drawPath(
        scrim,
        Paint()..color = Colors.black.withValues(alpha: 0.72),
      );
    }

    if (hole == null) return;
    final accent = AppColors.accent;
    canvas.drawRRect(
      RRect.fromRectAndRadius(hole!, const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = accent,
    );

    final center = pulseCenter;
    if (center != null && pulse > 0 && pulse < 1) {
      canvas.drawCircle(
        center,
        14 + (strongPulse ? 80 : 40) * pulse,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = accent.withValues(alpha: (1 - pulse) * 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TourScrimPainter oldDelegate) {
    return oldDelegate.hole != hole ||
        oldDelegate.dim != dim ||
        oldDelegate.strongPulse != strongPulse ||
        oldDelegate.pulse != pulse ||
        oldDelegate.pulseCenter != pulseCenter;
  }
}

/// Ставит оверлей поверх навигатора и всех маршрутов приложения.
class TourHost extends StatelessWidget {
  const TourHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [child, const TourOverlay()]);
  }
}
