import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/app_strings.dart';
import 'pace_nutrition.dart';

/// Диалог настроек расчёта воды и питания Ultra.
///
/// Нормы хранятся для обоих способов расчёта одновременно: переключение
/// «по времени / по расстоянию» меняет только видимые поля и не стирает
/// значения другого набора.
class NutritionSettingsDialog extends StatefulWidget {
  const NutritionSettingsDialog({super.key, required this.settings});

  final NutritionSettings settings;

  @override
  State<NutritionSettingsDialog> createState() =>
      _NutritionSettingsDialogState();
}

class _NutritionSettingsDialogState extends State<NutritionSettingsDialog> {
  late NutritionMode _mode;
  late NutritionBasis _basis;
  late NutritionDisplay _display;

  late TextEditingController _waterPerHour;
  late TextEditingController _carbsPerHour;
  late TextEditingController _waterPerKm;
  late TextEditingController _carbsPerKm;
  late TextEditingController _weightKg;
  late TextEditingController _waterPerKgHour;
  late TextEditingController _waterPerKgKm;
  late TextEditingController _kcalPerKgKm;
  late TextEditingController _ascentKmPer100m;
  late TextEditingController _carbsShare;
  late TextEditingController _gelCarbs;
  late TextEditingController _gelKcal;
  late TextEditingController _waterHeat;
  late TextEditingController _foodHeat;
  late TextEditingController _waterCold;
  late TextEditingController _foodCold;
  late TextEditingController _waterHumidity;
  late TextEditingController _foodHumidity;
  late TextEditingController _waterAscent;
  late TextEditingController _foodAscent;
  late TextEditingController _waterAltitude;
  late TextEditingController _foodAltitude;

  @override
  void initState() {
    super.initState();
    _apply(widget.settings);
  }

  void _apply(NutritionSettings settings) {
    _mode = settings.mode;
    _basis = settings.basis;
    _display = settings.display;
    _waterPerHour = _controller(settings.waterPerHour);
    _carbsPerHour = _controller(settings.carbsPerHour);
    _waterPerKm = _controller(settings.waterPerKm);
    _carbsPerKm = _controller(settings.carbsPerKm);
    _weightKg = _controller(settings.weightKg);
    _waterPerKgHour = _controller(settings.waterPerKgHour);
    _waterPerKgKm = _controller(settings.waterPerKgKm);
    _kcalPerKgKm = _controller(settings.kcalPerKgKm);
    _ascentKmPer100m = _controller(settings.ascentKmPer100m);
    _carbsShare = _controller(settings.carbsShare);
    _gelCarbs = _controller(settings.gelCarbs);
    _gelKcal = _controller(settings.gelKcal);
    _waterHeat = _controller(settings.waterHeatPctPerC);
    _foodHeat = _controller(settings.foodHeatPctPerC);
    _waterCold = _controller(settings.waterColdPctPerC);
    _foodCold = _controller(settings.foodColdPctPerC);
    _waterHumidity = _controller(settings.waterHumidityPctPer10);
    _foodHumidity = _controller(settings.foodHumidityPctPer10);
    _waterAscent = _controller(settings.waterAscentPctPer100m);
    _foodAscent = _controller(settings.foodAscentPctPer100m);
    _waterAltitude = _controller(settings.waterAltitudePctPer1000m);
    _foodAltitude = _controller(settings.foodAltitudePctPer1000m);
  }

  TextEditingController _controller(double value) {
    final text = value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return TextEditingController(text: text);
  }

  @override
  void dispose() {
    for (final controller in [
      _waterPerHour,
      _carbsPerHour,
      _waterPerKm,
      _carbsPerKm,
      _weightKg,
      _waterPerKgHour,
      _waterPerKgKm,
      _kcalPerKgKm,
      _ascentKmPer100m,
      _carbsShare,
      _gelCarbs,
      _gelKcal,
      _waterHeat,
      _foodHeat,
      _waterCold,
      _foodCold,
      _waterHumidity,
      _foodHumidity,
      _waterAscent,
      _foodAscent,
      _waterAltitude,
      _foodAltitude,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  double _value(TextEditingController controller, double fallback) {
    final parsed = double.tryParse(controller.text.trim().replaceAll(',', '.'));
    return parsed == null || !parsed.isFinite ? fallback : parsed;
  }

  void _resetDefaults() {
    final defaults = NutritionSettings.defaults;
    setState(() {
      for (final controller in [
        _waterPerHour,
        _carbsPerHour,
        _waterPerKm,
        _carbsPerKm,
        _weightKg,
        _waterPerKgHour,
        _waterPerKgKm,
        _kcalPerKgKm,
        _ascentKmPer100m,
        _carbsShare,
        _gelCarbs,
        _gelKcal,
        _waterHeat,
        _foodHeat,
        _waterCold,
        _foodCold,
        _waterHumidity,
        _foodHumidity,
        _waterAscent,
        _foodAscent,
        _waterAltitude,
        _foodAltitude,
      ]) {
        controller.dispose();
      }
      _mode = defaults.mode;
      _basis = defaults.basis;
      _display = defaults.display;
      _apply(defaults);
    });
  }

  void _save() {
    final current = widget.settings;
    Navigator.pop(
      context,
      NutritionSettings(
        basis: _basis,
        mode: _mode,
        display: _display,
        waterPerHour: _value(_waterPerHour, current.waterPerHour),
        carbsPerHour: _value(_carbsPerHour, current.carbsPerHour),
        waterPerKm: _value(_waterPerKm, current.waterPerKm),
        carbsPerKm: _value(_carbsPerKm, current.carbsPerKm),
        weightKg: _value(_weightKg, current.weightKg),
        waterPerKgHour: _value(_waterPerKgHour, current.waterPerKgHour),
        waterPerKgKm: _value(_waterPerKgKm, current.waterPerKgKm),
        kcalPerKgKm: _value(_kcalPerKgKm, current.kcalPerKgKm),
        ascentKmPer100m: _value(_ascentKmPer100m, current.ascentKmPer100m),
        carbsShare: _value(_carbsShare, current.carbsShare),
        gelCarbs: _value(_gelCarbs, current.gelCarbs),
        gelKcal: _value(_gelKcal, current.gelKcal),
        waterHeatPctPerC: _value(_waterHeat, current.waterHeatPctPerC),
        foodHeatPctPerC: _value(_foodHeat, current.foodHeatPctPerC),
        waterColdPctPerC: _value(_waterCold, current.waterColdPctPerC),
        foodColdPctPerC: _value(_foodCold, current.foodColdPctPerC),
        waterHumidityPctPer10: _value(
          _waterHumidity,
          current.waterHumidityPctPer10,
        ),
        foodHumidityPctPer10: _value(
          _foodHumidity,
          current.foodHumidityPctPer10,
        ),
        waterAscentPctPer100m: _value(
          _waterAscent,
          current.waterAscentPctPer100m,
        ),
        foodAscentPctPer100m: _value(_foodAscent, current.foodAscentPctPer100m),
        waterAltitudePctPer1000m: _value(
          _waterAltitude,
          current.waterAltitudePctPer1000m,
        ),
        foodAltitudePctPer1000m: _value(
          _foodAltitude,
          current.foodAltitudePctPer1000m,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byTime = _basis == NutritionBasis.time;
    final recommendation = _mode == NutritionMode.recommendation;
    return AlertDialog(
      title: const Text(AppStrings.nutritionTitle),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _chips<NutritionMode>(
                label: AppStrings.nutritionModeLabel,
                values: NutritionMode.values,
                selected: _mode,
                labelOf: (value) => value == NutritionMode.recommendation
                    ? AppStrings.nutritionModeRecommendation
                    : AppStrings.nutritionModeExpenditure,
                keyOf: (value) => 'nutrition-mode-${value.name}',
                onSelected: (value) => setState(() => _mode = value),
              ),
              const SizedBox(height: 10),
              _chips<NutritionBasis>(
                label: AppStrings.nutritionBasisLabel,
                values: NutritionBasis.values,
                selected: _basis,
                labelOf: (value) => value == NutritionBasis.time
                    ? AppStrings.nutritionBasisTime
                    : AppStrings.nutritionBasisDistance,
                keyOf: (value) => 'nutrition-basis-${value.name}',
                onSelected: (value) => setState(() => _basis = value),
              ),
              const SizedBox(height: 10),
              _chips<NutritionDisplay>(
                label: AppStrings.nutritionDisplayLabel,
                values: NutritionDisplay.values,
                selected: _display,
                labelOf: (value) => switch (value) {
                  NutritionDisplay.carbs => AppStrings.nutritionDisplayCarbs,
                  NutritionDisplay.calories =>
                    AppStrings.nutritionDisplayCalories,
                  NutritionDisplay.gels => AppStrings.nutritionDisplayGels,
                },
                keyOf: (value) => 'nutrition-display-${value.name}',
                onSelected: (value) => setState(() => _display = value),
              ),
              const Divider(height: 26),
              if (recommendation) ...[
                _sectionTitle(AppStrings.nutritionModeRecommendation),
                _numberRow(
                  label: AppStrings.nutritionWater,
                  controller: byTime ? _waterPerHour : _waterPerKm,
                  suffix: byTime
                      ? '${AppStrings.nutritionPerHour}, мл'
                      : '${AppStrings.nutritionPerKm}, мл',
                  key: byTime ? 'nutrition-water-hour' : 'nutrition-water-km',
                ),
                _numberRow(
                  label: AppStrings.nutritionCarbs,
                  controller: byTime ? _carbsPerHour : _carbsPerKm,
                  suffix: byTime
                      ? '${AppStrings.nutritionPerHour}, г'
                      : '${AppStrings.nutritionPerKm}, г',
                  key: byTime ? 'nutrition-carbs-hour' : 'nutrition-carbs-km',
                ),
              ] else ...[
                _sectionTitle(AppStrings.nutritionModeExpenditure),
                _numberRow(
                  label: AppStrings.nutritionWeightKg,
                  controller: _weightKg,
                  suffix: 'кг',
                  key: 'nutrition-weight',
                ),
                _numberRow(
                  label: AppStrings.nutritionWater,
                  controller: byTime ? _waterPerKgHour : _waterPerKgKm,
                  suffix: byTime
                      ? AppStrings.nutritionPerKgHour
                      : AppStrings.nutritionPerKgKm,
                  key: 'nutrition-water-expenditure',
                ),
                _numberRow(
                  label: 'Энергия',
                  controller: _kcalPerKgKm,
                  suffix: AppStrings.nutritionKcalPerKgKm,
                  key: 'nutrition-kcal',
                ),
                _numberRow(
                  label: AppStrings.nutritionCarbsShare,
                  controller: _carbsShare,
                  suffix: '0–1',
                  key: 'nutrition-carbs-share',
                ),
                _numberRow(
                  label: AppStrings.nutritionAscentEquivalent,
                  controller: _ascentKmPer100m,
                  suffix: 'км',
                  key: 'nutrition-ascent-equivalent',
                ),
              ],
              const Divider(height: 26),
              _sectionTitle(AppStrings.nutritionGelSection),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      key: 'nutrition-gel-carbs',
                      label: AppStrings.nutritionGelCarbs,
                      controller: _gelCarbs,
                      suffix: 'г',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _numberField(
                      key: 'nutrition-gel-kcal',
                      label: AppStrings.nutritionGelKcal,
                      controller: _gelKcal,
                      suffix: 'ккал',
                    ),
                  ),
                ],
              ),
              const Divider(height: 26),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                title: const Text(
                  AppStrings.nutritionConditionsSection,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-water-heat',
                          label: AppStrings.nutritionHeatWater,
                          controller: _waterHeat,
                          suffix: '%',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-food-heat',
                          label: AppStrings.nutritionHeatFood,
                          controller: _foodHeat,
                          suffix: '%',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-water-cold',
                          label: AppStrings.nutritionColdWater,
                          controller: _waterCold,
                          suffix: '%',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-food-cold',
                          label: AppStrings.nutritionColdFood,
                          controller: _foodCold,
                          suffix: '%',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-water-humidity',
                          label: AppStrings.nutritionHumidityWater,
                          controller: _waterHumidity,
                          suffix: '%',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-food-humidity',
                          label: AppStrings.nutritionHumidityFood,
                          controller: _foodHumidity,
                          suffix: '%',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-water-ascent',
                          label: AppStrings.nutritionAscentWater,
                          controller: _waterAscent,
                          suffix: '%',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-food-ascent',
                          label: AppStrings.nutritionAscentFood,
                          controller: _foodAscent,
                          suffix: '%',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-water-altitude',
                          label: AppStrings.nutritionAltitudeWater,
                          controller: _waterAltitude,
                          suffix: '%',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _numberField(
                          key: 'nutrition-food-altitude',
                          label: AppStrings.nutritionAltitudeFood,
                          controller: _foodAltitude,
                          suffix: '%',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                AppStrings.nutritionPlanIncomplete,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('nutrition-reset'),
          onPressed: _resetDefaults,
          child: const Text(AppStrings.nutritionResetDefaults),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          key: const ValueKey('nutrition-save'),
          onPressed: _save,
          child: const Text(AppStrings.save),
        ),
      ],
    );
  }

  Widget _chips<T>({
    required String label,
    required List<T> values,
    required T selected,
    required String Function(T value) labelOf,
    required String Function(T value) keyOf,
    required ValueChanged<T> onSelected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final value in values)
              ChoiceChip(
                key: ValueKey(keyOf(value)),
                label: Text(labelOf(value)),
                selected: value == selected,
                onSelected: (_) => onSelected(value),
              ),
          ],
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _numberRow({
    required String label,
    required TextEditingController controller,
    required String suffix,
    required String key,
  }) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        SizedBox(
          width: 118,
          child: TextField(
            key: ValueKey(key),
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
            ],
            decoration: InputDecoration(isDense: true, suffixText: suffix),
          ),
        ),
      ],
    );
  }

  Widget _numberField({
    required String key,
    required String label,
    required TextEditingController controller,
    required String suffix,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: ValueKey(key),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]')),
        ],
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          suffixText: suffix,
        ),
      ),
    );
  }
}
