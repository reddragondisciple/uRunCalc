import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';

/// Путь к подсказке из Nakarte: как сохранить GPX с высотами.
const String trackElevationHintAsset = 'assets/images/save_as_gpx.jpg';

/// Предупреждение при импорте трека без `<ele>`.
///
/// Возвращает `null`, если пользователь отменил импорт; `false` — продолжить
/// без высот; `true` — запросить примерные высоты по рельефу.
Future<bool?> showTrackNoElevationDialog(BuildContext context) {
  var approximate = true;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text(AppStrings.paceTrackNoElevationTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.paceTrackNoElevationWarning),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  trackElevationHintAsset,
                  key: const ValueKey('track-elevation-hint-image'),
                  height: 200,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 12),
              const Text(AppStrings.paceTrackNoElevationHint),
              const SizedBox(height: 4),
              CheckboxListTile(
                key: const ValueKey('track-elevation-approximate'),
                value: approximate,
                onChanged: (value) =>
                    setState(() => approximate = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(AppStrings.paceTrackNoElevationCheckbox),
                subtitle: const Text(
                  AppStrings.paceTrackNoElevationCheckboxHint,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            key: const ValueKey('track-elevation-continue'),
            onPressed: () => Navigator.pop(dialogContext, approximate),
            child: const Text(AppStrings.paceTrackContinue),
          ),
        ],
      ),
    ),
  );
}
