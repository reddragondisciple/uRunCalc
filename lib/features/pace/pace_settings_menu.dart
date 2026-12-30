import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';

/// Меню-шестерёнка над таблицей Pace/Ultra (docs/gpx-mountain-mode.md §8.1).
///
/// Виджет не знает о состоянии таблицы: состояние приходит флагами, действия —
/// колбэками. Так меню тестируется отдельно от `pace_view.dart`.
class PaceSettingsMenu {
  PaceSettingsMenu._();

  /// Показывает диалог и вызывает действие выбранного пункта.
  ///
  /// [tour] и [tourChoice] нужны обучающему туру: пока меню открыто, кнопка
  /// «Далее» в оверлее закрывает его нужным пунктом. Выбор вычисляется в
  /// момент построения меню, чтобы фаза сценария уже была актуальной.
  static Future<void> show(
    BuildContext context, {
    required PaceSettingsState state,
    required PaceSettingsActions actions,
    UltraTourController? tour,
    PaceSettingsChoice Function()? tourChoice,
  }) async {
    final choice = await showDialog<PaceSettingsChoice>(
      context: context,
      builder: (dialogContext) {
        final tourSelect = tourChoice?.call();
        if (tour != null && tourSelect != null) {
          tour.bindAdvance(() => Navigator.pop(dialogContext, tourSelect));
        }
        return SimpleDialog(
          title: const Text(AppStrings.paceSettingsTitle),
          children: [
            SimpleDialogOption(
              key: const ValueKey('pace-settings-columns'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.columns),
              child: const Text(AppStrings.paceSettingsColumns),
            ),
            TourAnchor(
              id: 'settings-recalculate-plan',
              child: SimpleDialogOption(
                key: const ValueKey('pace-settings-recalculate-plan'),
                onPressed: () => Navigator.pop(
                  dialogContext,
                  PaceSettingsChoice.recalculatePlan,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calculate_outlined),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(AppStrings.paceSettingsRecalculatePlan),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(),
            TourAnchor(
              id: 'settings-map',
              child: SimpleDialogOption(
                key: const ValueKey('pace-settings-map'),
                onPressed: state.hasTrack
                    ? () => Navigator.pop(dialogContext, PaceSettingsChoice.map)
                    : null,
                child: Row(
                  children: [
                    Icon(
                      Icons.map_outlined,
                      color: state.hasTrack ? null : Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppStrings.paceSettingsMap,
                        style: state.hasTrack
                            ? null
                            : const TextStyle(color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-race-live'),
              onPressed: state.hasDistance
                  ? () => Navigator.pop(
                      dialogContext,
                      PaceSettingsChoice.raceLive,
                    )
                  : null,
              child: Row(
                children: [
                  Icon(
                    Icons.leaderboard_outlined,
                    color: state.hasDistance ? null : Colors.grey,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      AppStrings.paceSettingsRaceLive,
                      style: state.hasDistance
                          ? null
                          : const TextStyle(color: Colors.grey),
                    ),
                  ),
                ],
              ),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-mountain'),
              onPressed: () => Navigator.pop(
                dialogContext,
                state.mountainMode
                    ? PaceSettingsChoice.mountainOff
                    : PaceSettingsChoice.mountainOn,
              ),
              child: Row(
                children: [
                  Icon(
                    state.mountainMode
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(child: Text(AppStrings.paceSettingsMountain)),
                ],
              ),
            ),
            TourAnchor(
              id: 'settings-surface',
              child: _environmentOption(
                dialogContext,
                key: const ValueKey('pace-settings-surface'),
                label: AppStrings.paceSettingsSurface,
                checked: state.surfaceEnabled,
                choice: PaceSettingsChoice.surface,
              ),
            ),
            TourAnchor(
              id: 'settings-weather',
              child: _environmentOption(
                dialogContext,
                key: const ValueKey('pace-settings-weather'),
                label: AppStrings.paceSettingsWeather,
                checked: state.weatherEnabled,
                choice: PaceSettingsChoice.weather,
              ),
            ),
            _environmentOption(
              dialogContext,
              key: const ValueKey('pace-settings-shoes'),
              label: AppStrings.paceSettingsShoes,
              checked: state.shoesEnabled,
              choice: PaceSettingsChoice.shoes,
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-factors'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.factors),
              child: const Text(AppStrings.paceSettingsFactors),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-personal-tracks'),
              onPressed: () => Navigator.pop(
                dialogContext,
                PaceSettingsChoice.personalTracks,
              ),
              child: const Row(
                children: [
                  Icon(Icons.directions_run_outlined),
                  SizedBox(width: 8),
                  Expanded(child: Text(AppStrings.paceSettingsPersonalTracks)),
                ],
              ),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-nutrition'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.nutrition),
              child: const Row(
                children: [
                  Icon(Icons.water_drop_outlined),
                  SizedBox(width: 8),
                  Expanded(child: Text(AppStrings.paceSettingsNutrition)),
                ],
              ),
            ),
            const Divider(),
            TourAnchor(
              id: 'settings-import-gpx',
              child: SimpleDialogOption(
                key: const ValueKey('pace-settings-import-gpx'),
                onPressed: () =>
                    Navigator.pop(dialogContext, PaceSettingsChoice.importGpx),
                child: const Text(AppStrings.paceSettingsImportGpx),
              ),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-load-checkpoints'),
              onPressed: () => Navigator.pop(
                dialogContext,
                PaceSettingsChoice.loadCheckpoints,
              ),
              child: const Text(AppStrings.paceSettingsLoadCheckpoints),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-load-places'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.loadPlaces),
              child: const Text(AppStrings.paceSettingsLoadPlaces),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-track-slot'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.trackSlot),
              child: Text(
                '${AppStrings.paceSettingsTrackSlot}: '
                '${state.activeSlotLabel}',
              ),
            ),
            const Divider(),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-cache'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.cache),
              child: const Row(
                children: [
                  Icon(Icons.storage_outlined),
                  SizedBox(width: 8),
                  Expanded(child: Text(AppStrings.paceSettingsCache)),
                ],
              ),
            ),
            SimpleDialogOption(
              key: const ValueKey('pace-settings-backup'),
              onPressed: () =>
                  Navigator.pop(dialogContext, PaceSettingsChoice.backup),
              child: const Row(
                children: [
                  Icon(Icons.inventory_2_outlined),
                  SizedBox(width: 8),
                  Expanded(child: Text(AppStrings.paceSettingsBackup)),
                ],
              ),
            ),
            const Divider(),
            TourAnchor(
              id: 'settings-tour',
              child: SimpleDialogOption(
                key: const ValueKey('pace-settings-tour'),
                onPressed: () =>
                    Navigator.pop(dialogContext, PaceSettingsChoice.tour),
                child: const Row(
                  children: [
                    Icon(Icons.school_outlined),
                    SizedBox(width: 8),
                    Expanded(child: Text(AppStrings.ultraTourMenu)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );

    if (choice == null || !context.mounted) return;
    switch (choice) {
      case PaceSettingsChoice.columns:
        await actions.onColumns();
      case PaceSettingsChoice.recalculatePlan:
        await actions.onRecalculatePlan();
      case PaceSettingsChoice.mountainOn:
        actions.onMountainChanged(true);
      case PaceSettingsChoice.mountainOff:
        actions.onMountainChanged(false);
      case PaceSettingsChoice.importGpx:
        await actions.onImportGpx();
      case PaceSettingsChoice.loadCheckpoints:
        await actions.onLoadCheckpoints?.call();
      case PaceSettingsChoice.loadPlaces:
        await actions.onLoadPlaces?.call();
      case PaceSettingsChoice.trackSlot:
        await actions.onTrackSlot();
      case PaceSettingsChoice.map:
        await actions.onMap();
      case PaceSettingsChoice.raceLive:
        await actions.onRaceLive?.call();
      case PaceSettingsChoice.surface:
        await actions.onSurface();
      case PaceSettingsChoice.weather:
        await actions.onWeather();
      case PaceSettingsChoice.shoes:
        await actions.onShoes();
      case PaceSettingsChoice.factors:
        await actions.onFactors();
      case PaceSettingsChoice.personalTracks:
        await actions.onPersonalTracks();
      case PaceSettingsChoice.nutrition:
        await actions.onNutrition();
      case PaceSettingsChoice.cache:
        await actions.onCache?.call();
      case PaceSettingsChoice.backup:
        await actions.onBackup?.call();
      case PaceSettingsChoice.tour:
        await actions.onTour?.call();
    }
  }

  /// Пункт с чекбоксом. Нажатие всегда открывает диалог: галочка появляется
  /// только после «Применить», поэтому здесь нет переключения флага.
  static Widget _environmentOption(
    BuildContext dialogContext, {
    required Key key,
    required String label,
    required bool checked,
    required PaceSettingsChoice choice,
  }) {
    return SimpleDialogOption(
      key: key,
      onPressed: () => Navigator.pop(dialogContext, choice),
      child: Row(
        children: [
          Icon(checked ? Icons.check_box : Icons.check_box_outline_blank),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
        ],
      ),
    );
  }
}

enum PaceSettingsChoice {
  columns,
  recalculatePlan,
  mountainOn,
  mountainOff,
  importGpx,
  loadCheckpoints,
  loadPlaces,
  trackSlot,
  map,
  raceLive,
  surface,
  weather,
  shoes,
  factors,
  personalTracks,
  nutrition,
  cache,
  backup,
  tour,
}

/// Состояние, которое меню показывает.
class PaceSettingsState {
  const PaceSettingsState({
    required this.mountainMode,
    required this.activeSlotLabel,
    this.hasTrack = false,
    this.hasDistance = true,
    this.surfaceEnabled = false,
    this.weatherEnabled = false,
    this.shoesEnabled = false,
  });

  final bool mountainMode;
  final String activeSlotLabel;

  /// Есть ли загруженный трек для пункта «Карта трека».
  final bool hasTrack;

  /// Выбрана ли реальная дистанция для привязки онлайн-результатов.
  final bool hasDistance;
  final bool surfaceEnabled;
  final bool weatherEnabled;
  final bool shoesEnabled;
}

/// Действия меню. Все асинхронные — экран ждёт завершения диалогов.
class PaceSettingsActions {
  const PaceSettingsActions({
    required this.onColumns,
    required this.onRecalculatePlan,
    required this.onMountainChanged,
    required this.onImportGpx,
    required this.onTrackSlot,
    required this.onMap,
    required this.onSurface,
    required this.onWeather,
    required this.onShoes,
    required this.onFactors,
    required this.onPersonalTracks,
    required this.onNutrition,
    this.onLoadCheckpoints,
    this.onLoadPlaces,
    this.onBackup,
    this.onCache,
    this.onTour,
    this.onRaceLive,
  });

  final Future<void> Function() onColumns;
  final Future<void> Function() onRecalculatePlan;
  final void Function(bool enabled) onMountainChanged;
  final Future<void> Function() onImportGpx;
  final Future<void> Function() onTrackSlot;
  final Future<void> Function() onMap;
  final Future<void> Function() onSurface;
  final Future<void> Function() onWeather;
  final Future<void> Function() onShoes;
  final Future<void> Function() onFactors;
  final Future<void> Function() onPersonalTracks;
  final Future<void> Function() onNutrition;

  /// Загрузка отдельных файлов точек. Необязательны, чтобы старые вызовы
  /// меню (и тесты) продолжали работать без правок.
  final Future<void> Function()? onLoadCheckpoints;
  final Future<void> Function()? onLoadPlaces;

  /// Резервная копия. Необязательна: меню используют и без неё.
  final Future<void> Function()? onBackup;

  /// Настройки кэша. Необязательны: меню используют и без них.
  final Future<void> Function()? onCache;

  /// Запуск обучающего тура. Необязателен: меню используют и без него.
  final Future<void> Function()? onTour;

  /// Онлайн-результаты RaceResult. Необязательны для старых вызовов меню.
  final Future<void> Function()? onRaceLive;
}
