/// Панель сервиса локации: раскрытая и свёрнутая в одну строку.
///
/// Виджет только раскладывает уже посчитанные строки: выбор чекпойнта и
/// формулы живут в `live_checkpoint.dart`, экран карты собирает данные.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';

/// Всё, что нужно показать в панели локации.
class LiveLocationPanelData {
  const LiveLocationPanelData({
    required this.targetLabel,
    required this.targetBadgeText,
    required this.targetBadgeIcon,
    required this.targetIndex,
    required this.options,
    required this.autoMode,
    required this.raceDayLabel,
    required this.trackRemaining,
    required this.directRemaining,
    required this.planClock,
    required this.planElapsed,
    required this.limitClock,
    required this.limitElapsed,
    required this.planPace,
    required this.limitPace,
    required this.planCountdown,
    required this.limitCountdown,
    required this.planExpired,
    required this.limitExpired,
    required this.overallPace,
    required this.actualPace,
    required this.eta,
    required this.awaitingStart,
    required this.gpsStatus,
    required this.gpsWarning,
    required this.hasData,
  });

  LiveLocationPanelData.empty()
    : targetLabel = '—',
      targetBadgeText = null,
      targetBadgeIcon = null,
      targetIndex = 0,
      options = const <String>[],
      autoMode = true,
      raceDayLabel = null,
      trackRemaining = '—',
      directRemaining = '—',
      planClock = '—',
      planElapsed = '—',
      limitClock = '—',
      limitElapsed = '—',
      planPace = '—',
      limitPace = '—',
      planCountdown = '—',
      limitCountdown = '—',
      planExpired = false,
      limitExpired = false,
      overallPace = '—',
      actualPace = '—',
      eta = '—',
      awaitingStart = false,
      gpsStatus = '',
      gpsWarning = false,
      hasData = false;

  final String targetLabel;

  /// Значок цели в свёрнутой панели: номер ПП, `С`/`Ф` или флаг для пары
  /// совпадающих старта и финиша.
  final String? targetBadgeText;
  final IconData? targetBadgeIcon;

  final int targetIndex;

  /// Подписи всех чекпойнтов, индекс совпадает с [targetIndex].
  final List<String> options;

  final bool autoMode;
  final String? raceDayLabel;

  final String trackRemaining;
  final String directRemaining;

  /// Время по таблице `чч:мм`.
  final String planClock;
  final String limitClock;

  /// Прошедшее время от старта `(ч:мм)`.
  final String planElapsed;
  final String limitElapsed;

  /// Пейсы до плана/лимита. Отрицательные уже заменены на прочерк.
  final String planPace;
  final String limitPace;

  /// Обратный отсчёт `ч:мм`, после просрочки — отрицательное время.
  final String planCountdown;
  final String limitCountdown;
  final bool planExpired;
  final bool limitExpired;

  /// Средний темп гонки от зафиксированного старта.
  final String overallPace;

  /// Текущий темп по последнему окну измерений.
  final String actualPace;
  final String eta;

  /// Старт ещё не зафиксирован: ждём выхода из круга старта.
  final bool awaitingStart;

  final String gpsStatus;
  final bool gpsWarning;
  final bool hasData;
}

/// Раскрытая панель с показателями и переключателем цели.
class LiveLocationPanel extends StatelessWidget {
  const LiveLocationPanel({
    super.key,
    required this.data,
    required this.onSelect,
    required this.onPrevious,
    required this.onNext,
    required this.onAuto,
    required this.onRecenter,
    required this.onMinimize,
  });

  final LiveLocationPanelData data;
  final ValueChanged<int> onSelect;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onAuto;
  final VoidCallback onRecenter;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context) {
    if (!data.hasData) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            AppStrings.trackMapLiveNoCheckpoints,
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${AppStrings.trackMapLiveTarget}: ${data.targetLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (data.raceDayLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  data.raceDayLabel!,
                  style: const TextStyle(fontSize: 10, color: Colors.white70),
                ),
              ],
              const SizedBox(width: 6),
              Icon(
                data.gpsWarning ? Icons.gps_off : Icons.gps_fixed,
                size: 13,
                color: data.gpsWarning ? AppColors.warning : AppColors.accent,
              ),
              const SizedBox(width: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 132),
                child: Text(
                  data.gpsStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: data.gpsWarning ? AppColors.warning : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          if (data.awaitingStart) ...[
            const SizedBox(height: 5),
            const Row(
              children: [
                Icon(Icons.flag_outlined, size: 14, color: AppColors.accent),
                SizedBox(width: 5),
                Expanded(
                  child: Text(
                    AppStrings.trackMapLiveAwaitingStart,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accent,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapCheckpointLimit,
                        data.limitClock,
                        secondary: '(${data.limitElapsed})',
                      ),
                    ),
                    _MetricView(
                      _Metric(AppStrings.trackMapLiveLimitPace, data.limitPace),
                    ),
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapCheckpointPlan,
                        data.planClock,
                        secondary: '(${data.planElapsed})',
                      ),
                    ),
                    _MetricView(
                      _Metric(AppStrings.trackMapLivePlanPace, data.planPace),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapLiveTrack,
                        data.trackRemaining,
                      ),
                    ),
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapLiveDirect,
                        data.directRemaining,
                      ),
                    ),
                    _MetricView(_Metric(AppStrings.trackMapLiveEta, data.eta)),
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapLiveOverallPace,
                        data.overallPace,
                      ),
                    ),
                    _MetricView(
                      _Metric(
                        AppStrings.trackMapLiveActualPace,
                        data.actualPace,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                key: const ValueKey('track-map-live-prev'),
                tooltip: AppStrings.trackMapLivePrev,
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: const Icon(Icons.chevron_left),
                onPressed: onPrevious,
              ),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    key: const ValueKey('track-map-live-target-dropdown'),
                    value: data.targetIndex,
                    isDense: true,
                    isExpanded: true,
                    menuMaxHeight: 320,
                    style: const TextStyle(fontSize: 13),
                    items: [
                      for (var index = 0; index < data.options.length; index++)
                        DropdownMenuItem<int>(
                          value: index,
                          child: Text(
                            data.options[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) onSelect(value);
                    },
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('track-map-live-next'),
                tooltip: AppStrings.trackMapLiveNext,
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: const Icon(Icons.chevron_right),
                onPressed: onNext,
              ),
              FilterChip(
                key: const ValueKey('track-map-live-auto'),
                label: const Text(AppStrings.trackMapLiveAuto),
                selected: data.autoMode,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onAuto(),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                key: const ValueKey('track-map-live-recenter'),
                tooltip: AppStrings.trackMapLiveRecenter,
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                icon: const Icon(Icons.my_location),
                onPressed: onRecenter,
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('track-map-live-minimize'),
                tooltip: AppStrings.trackMapLiveMinimize,
                visualDensity: VisualDensity.compact,
                iconSize: 24,
                icon: const Icon(
                  Icons.keyboard_double_arrow_up,
                  color: AppColors.accent,
                ),
                onPressed: onMinimize,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Свёрнутая панель: одна строка с крупными цифрами обратного отсчёта.
class LiveLocationMinimizedPanel extends StatelessWidget {
  const LiveLocationMinimizedPanel({
    super.key,
    required this.data,
    required this.onExpand,
  });

  final LiveLocationPanelData data;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      child: Row(
        children: [
          _LiveTargetBadge(
            text: data.targetBadgeText,
            icon: data.targetBadgeIcon,
          ),
          const SizedBox(width: 8),
          Expanded(
            // Длинный обратный отсчёт не должен переноситься на вторую строку:
            // при нехватке места строка просто чуть уменьшается.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CountdownView(
                    label: AppStrings.trackMapLiveBeforePlan,
                    value: data.planCountdown,
                    pace: data.planPace,
                    expired: data.planExpired,
                  ),
                  const SizedBox(width: 12),
                  _CountdownView(
                    label: AppStrings.trackMapLiveBeforeLimit,
                    value: data.limitCountdown,
                    pace: data.limitPace,
                    expired: data.limitExpired,
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('track-map-live-expand'),
            tooltip: AppStrings.trackMapLiveExpand,
            visualDensity: VisualDensity.compact,
            iconSize: 24,
            icon: const Icon(
              Icons.keyboard_double_arrow_down,
              color: AppColors.accent,
            ),
            onPressed: onExpand,
          ),
        ],
      ),
    );
  }
}

/// Кружочко цели в свёрнутой панели — такое же, как метка на карте.
class _LiveTargetBadge extends StatelessWidget {
  const _LiveTargetBadge({required this.text, required this.icon});

  final String? text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (text == null && icon == null) return const SizedBox.shrink();
    return DecoratedBox(
      key: const ValueKey('track-map-live-badge'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.warning, width: 2),
      ),
      child: SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: icon == null
              ? Text(
                  text!,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.warning,
                    height: 1,
                  ),
                )
              : Icon(icon, size: 16, color: AppColors.warning),
        ),
      ),
    );
  }
}

class _CountdownView extends StatelessWidget {
  const _CountdownView({
    required this.label,
    required this.value,
    required this.pace,
    required this.expired,
  });

  final String label;
  final String value;
  final String pace;
  final bool expired;

  @override
  Widget build(BuildContext context) {
    final color = expired ? AppColors.danger : Colors.white;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
        Text('[', style: TextStyle(fontSize: 15, color: color)),
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        if (!expired && pace != '—')
          Text(
            ' ($pace)',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        Text(']', style: TextStyle(fontSize: 15, color: color)),
      ],
    );
  }
}

class _Metric {
  const _Metric(this.label, this.value, {this.secondary});

  final String label;
  final String value;
  final String? secondary;
}

class _MetricView extends StatelessWidget {
  const _MetricView(this.metric);

  final _Metric metric;

  @override
  Widget build(BuildContext context) {
    final secondary = metric.secondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(
            flex: 4,
            child: Text(
              metric.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, color: Colors.white60),
            ),
          ),
          const SizedBox(width: 3),
          Flexible(
            flex: 3,
            child: Text(
              metric.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          if (secondary != null)
            Flexible(
              flex: 3,
              child: Text(
                ' $secondary',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ),
        ],
      ),
    );
  }
}
