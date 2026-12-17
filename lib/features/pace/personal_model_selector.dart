import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../widgets/crown_icon.dart';
import 'reference_tracks.dart';

/// Переключатель двух личных моделей с короной у рекомендуемой.
///
/// Рекомендация приходит сверху: в диалоге плана — из прогнозов двух
/// моделей, в диалоге личной модели — из сравнения leave-one-out. Если
/// [recommended] равен `null`, корона не показывается (нет данных для
/// выбора). Подсказка на сегменте объясняет, почему модель рекомендуется.
class PersonalModelSelector extends StatelessWidget {
  const PersonalModelSelector({
    super.key,
    required this.selection,
    required this.recommended,
    required this.onChanged,
    required this.crownKeyPrefix,
  });

  final PersonalModelSelection selection;
  final PersonalModelSelection? recommended;
  final ValueChanged<PersonalModelSelection> onChanged;

  /// Префикс ключей короны: `personal-model` или `plan-input-model`.
  final String crownKeyPrefix;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // На очень узком экране длинная подпись с короной не помещается в
        // одну строку — переключатель складывается вертикально.
        final stacked =
            constraints.hasBoundedWidth && constraints.maxWidth < 320;
        return SegmentedButton<PersonalModelSelection>(
          direction: stacked ? Axis.vertical : Axis.horizontal,
          segments: [
            _segment(
              PersonalModelSelection.standard,
              AppStrings.personalModelChoiceStandard,
            ),
            _segment(
              PersonalModelSelection.endurance,
              AppStrings.personalModelChoiceEndurance,
            ),
          ],
          selected: {selection},
          onSelectionChanged: (values) {
            if (values.isNotEmpty) onChanged(values.first);
          },
        );
      },
    );
  }

  ButtonSegment<PersonalModelSelection> _segment(
    PersonalModelSelection value,
    String label,
  ) {
    final isRecommended = recommended == value;
    return ButtonSegment(
      value: value,
      tooltip: isRecommended ? AppStrings.personalModelRecommendedHint : null,
      label: isRecommended
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: AppStrings.personalModelRecommended,
                  child: CrownIcon(
                    key: ValueKey('$crownKeyPrefix-crown-${value.name}'),
                    size: 16,
                  ),
                ),
                const SizedBox(width: 4),
                Text(label),
              ],
            )
          : Text(label),
    );
  }
}
