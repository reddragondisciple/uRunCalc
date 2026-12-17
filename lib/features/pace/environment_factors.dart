/// Чистые расчёты множителей окружения (docs/environment-conditions.md §5–8).
///
/// Здесь нет сети и Flutter: на вход приходят уже собранные погодные сэмплы и
/// участки покрытия. Благодаря этому формулы покрываются unit-тестами, а
/// провайдеры можно менять, не трогая расчёт.
library;

import 'dart:math' as math;

import 'environment_data.dart';
import 'factor_profile.dart';

double clampDouble(double value, double min, double max) {
  if (value.isNaN) return min;
  return value.clamp(min, max).toDouble();
}

/// Эффективная влажность почвы, §5.4.
///
/// [rain12] и [et012] — суммы за 12 ч до старта, [net72] — баланс
/// `rain − 0.6 × ET0` за 72 ч, [meltwater72] — талая вода за 72 ч.
double soilMoistureEffective({
  required double smTop,
  required double smDeep,
  required double rain12,
  required double et012,
  required double net72,
  required double meltwater72,
  required FactorProfile profile,
}) {
  final base = profile.weightTop * smTop + profile.weightDeep * smDeep;
  final rainCorr =
      profile.rain12Coeff * clampDouble((rain12 - 0.6 * et012) / 5, -1, 1);
  final trendCorr = profile.trend72Coeff * clampDouble(net72 / 20, -1, 1);
  final meltTerm = profile.meltCoeff * clampDouble(meltwater72 / 10, 0, 1);
  return clampDouble(base + rainCorr + trendCorr + meltTerm, 0, 0.55);
}

/// Оценка влажности почвы по осадкам за 72 ч, когда API не отдаёт слой.
///
/// Используется Open-Meteo при отсутствии слоя почвы и Visual Crossing на
/// бесплатном тарифе, где сельскохозяйственные элементы недоступны.
double fallbackSoilMoistureFromRain(double rain72) {
  if (rain72 < 2) return 0.20;
  if (rain72 < 10) return 0.28;
  if (rain72 < 25) return 0.36;
  return 0.45;
}

/// Состояние мокрости по `smEff`, §5.4.
Wetness wetnessFromSoil(double smEff, FactorProfile profile) {
  if (smEff < profile.dryBelow) return Wetness.dry;
  if (smEff < profile.dampBelow) return Wetness.damp;
  if (smEff < profile.wetBelow) return Wetness.wet;
  return Wetness.saturated;
}

/// Неизвестное покрытие считаем грунтом (§6.1).
SurfaceType effectiveSurfaceType(SurfaceType type) =>
    type == SurfaceType.unknown ? SurfaceType.dirt : type;

/// Мокрость с учётом правила «насыщенный грунт → грязь» (§6.4).
///
/// Зимой при отрицательной температуре правило не применяется: грунт мёрзлый,
/// работают снеговые правила.
Wetness effectiveWetness({
  required Wetness wetness,
  required SurfaceType surface,
  required double tempC,
}) {
  if (tempC < 0) return wetness;
  if (wetness != Wetness.saturated) return wetness;
  return switch (effectiveSurfaceType(surface)) {
    SurfaceType.dirt ||
    SurfaceType.ground ||
    SurfaceType.grass ||
    SurfaceType.compacted => Wetness.saturated,
    _ => wetness,
  };
}

/// Тип покрытия после правила грязи: насыщенный грунт становится `mud`.
SurfaceType surfaceAfterMud({
  required SurfaceType surface,
  required Wetness wetness,
  required double tempC,
}) {
  final type = effectiveSurfaceType(surface);
  if (tempC < 0 || wetness != Wetness.saturated) return type;
  return switch (type) {
    SurfaceType.dirt ||
    SurfaceType.ground ||
    SurfaceType.grass ||
    SurfaceType.compacted => SurfaceType.mud,
    _ => type,
  };
}

/// Множитель покрытия с мокростью, §8.1.
///
/// Для болота мокрость заменяется на [bogFactor], иначе `wetness[bog]` и
/// `bogFactor` удвоили бы эффект. При сезонном снеге глубже 10 см трава под
/// ним не тормозит отдельно: её множитель равен 1.00.
double surfaceFactor({
  required SurfaceType surface,
  required Wetness wetness,
  required FactorProfile profile,
  bool isBog = false,
  double bogFactor = 1.0,
  double snowDepthM = 0,
}) {
  final type = effectiveSurfaceType(surface);
  final grassHidden =
      type == SurfaceType.grass && snowExcludesGrass(snowDepthM);
  final typePart = grassHidden
      ? 1.0
      : profile.surface[type] ?? profile.surface[SurfaceType.dirt]!;
  // У мокрых состояний покрытия влажность уже внутри типа. Ещё один
  // множитель удваивал бы штраф: грязь всегда насыщена, снег и лёд не
  // зависят от влажности почвы.
  final wetPart = isBog
      ? bogFactor
      : switch (type) {
          SurfaceType.mud ||
          SurfaceType.snowPacked ||
          SurfaceType.snowDeep ||
          SurfaceType.ice ||
          SurfaceType.lakeIce => 1.0,
          _ => profile.wetness[wetness] ?? 1.0,
        };
  return clampDouble(typePart * wetPart, profile.clampMin, profile.clampMax);
}

/// Строка матрицы кроссовок для участка (§7). Грязь — отдельный класс:
/// насыщенный грунт уже превращён в `mud` и не должен попадать в мокрый грунт.
ShoeSurfaceClass shoeSurfaceClass({
  required SurfaceType surface,
  required Wetness wetness,
  bool isFord = false,
}) {
  if (isFord) return ShoeSurfaceClass.ford;
  final type = effectiveSurfaceType(surface);
  if (type == SurfaceType.mud) return ShoeSurfaceClass.saturated;
  switch (type) {
    case SurfaceType.asphalt:
    case SurfaceType.concrete:
    case SurfaceType.pavingStones:
      return wetness == Wetness.dry || wetness == Wetness.damp
          ? ShoeSurfaceClass.dryAsphalt
          : ShoeSurfaceClass.wetAsphalt;
    case SurfaceType.grass:
      return ShoeSurfaceClass.grass;
    case SurfaceType.sand:
      return ShoeSurfaceClass.sand;
    case SurfaceType.snowPacked:
      return ShoeSurfaceClass.snowPacked;
    case SurfaceType.snowDeep:
      return ShoeSurfaceClass.snowDeep;
    case SurfaceType.lakeIce:
      return ShoeSurfaceClass.ice;
    case SurfaceType.rock:
    case SurfaceType.ice:
      return ShoeSurfaceClass.wetDirt;
    case SurfaceType.dirt:
    case SurfaceType.ground:
    case SurfaceType.compacted:
    case SurfaceType.unknown:
      return switch (wetness) {
        Wetness.dry || Wetness.damp => ShoeSurfaceClass.dryDirt,
        Wetness.wet => ShoeSurfaceClass.wetDirt,
        Wetness.saturated || Wetness.bog => ShoeSurfaceClass.saturated,
      };
    case SurfaceType.mud:
      return ShoeSurfaceClass.saturated;
  }
}

/// Относительный множитель обуви (§7): эталон — трейловые кроссовки, для
/// них на любом покрытии возвращается 1.00. Значения меньше единицы означают
/// выигрыш обуви на этом покрытии, больше единицы — проигрыш. Абсолютная
/// сложность участка уже учтена [surfaceFactor], поэтому обувь не добавляет
/// второй штраф за грязь, снег и т.п. Если модель не выбрана — трейловые.
double shoeFactor({
  required ShoeKind? shoe,
  required SurfaceType surface,
  required Wetness wetness,
  required FactorProfile profile,
  bool isFord = false,
}) {
  final kind = shoe ?? ShoeKind.trail;
  final surfaceClass = shoeSurfaceClass(
    surface: surface,
    wetness: wetness,
    isFord: isFord,
  );
  return profile.shoes[kind]?[surfaceClass] ?? 1.0;
}

/// Множитель жары по `apparent_temperature`, §5.2.
double heatFactor(double apparentC, FactorProfile profile) {
  return clampDouble(
    profile.heat.at(apparentC),
    profile.clampMin,
    profile.clampMax,
  );
}

/// Оценка высоты нуля изотермы, если провайдер её не вернул (§5.5).
double estimateFreezingLevelM({
  required double elevationM,
  required double tempC,
}) {
  return elevationM + math.max(0, tempC) / 0.0065;
}

/// Множитель корки после оттепели, §5.5 и §8.3.
///
/// Корка появляется, когда перед гонкой снег подтаял и промок, а на
/// старте ударил мороз. Глубина и текущая температура этого не видят:
/// 60 см холодного снега и 60 см снега с ледяной коркой дают разный
/// результат. [priorTmaxC] — максимум температуры за два дня до старта,
/// [priorPrecipMm] — сумма осадков за те же два дня.
double crustFactor({
  required double snowDepthM,
  required double tempC,
  required double priorTmaxC,
  required double priorPrecipMm,
  required FactorProfile profile,
}) {
  final crust = profile.snow;
  if (snowDepthM < crust.crustMinSnowM) return 1.0;
  if (tempC > crust.crustFreezeTempC) return 1.0;
  if (priorTmaxC < crust.crustThawTempC) return 1.0;
  if (priorPrecipMm < crust.crustRainMm) return 1.0;
  final span = math.max(0.001, crust.crustRainFullMm - crust.crustRainMm);
  final severity = clampDouble(
    (priorPrecipMm - crust.crustRainMm) / span,
    0,
    1,
  );
  return 1 + crust.crustAdd * severity;
}

/// Дополнительный множитель снега на льду озера.
///
/// Обычный `snowFactor` уже учитывает глубину и температуру, но на льду
/// снег продавливается и даёт кашу/воду в следах. Добавка линейна выше
/// [SnowProfile.snowOnIceStartCm].
double snowOnIceFactor({
  required double snowDepthM,
  required FactorProfile profile,
}) {
  if (!snowDepthM.isFinite || snowDepthM <= 0) return 1.0;
  final snowCm = snowDepthM * 100;
  final excess = math.max(0.0, snowCm - profile.snow.snowOnIceStartCm);
  return 1 + profile.snow.snowOnIcePerCm * excess;
}

/// Эффективная глубина снега после расчистки и укатки, §5.6–5.7.
///
/// [urbanity] — 0..1, [roadClass] — класс дороги, [groomed] — укатанность.
double effectiveSnowDepth({
  required double snowDepthM,
  required double urbanity,
  required RoadClass roadClass,
  required bool groomed,
  required FactorProfile profile,
}) {
  if (snowDepthM <= 0 || !snowDepthM.isFinite) return 0;
  final clearance = clampDouble(
    1 - urbanity * 0.75,
    profile.settlement.minClearance,
    1.0,
  );
  final road = profile.roadClearance[roadClass] ?? 1.0;
  var effective = snowDepthM * clearance * road;
  if (groomed) {
    effective = math.min(
      effective * profile.groomed.depthScale,
      profile.groomed.maxDepthScale * snowDepthM,
    );
  }
  return effective;
}

/// Пороги снега для исключения факторов влажности, метры.
const double snowWetnessColdThresholdM = 0.02;
const double snowWetnessPrevWarmThresholdM = 0.05;
const double snowWetnessWarmThresholdM = 0.10;

/// Полуширина плавного перехода температур через ноль, °C.
const double snowWetnessTransitionC = 1.0;

/// Порог снега, выше которого не учитывается фактор травы, метры.
const double snowGrassThresholdM = 0.10;

double _zeroTransition01(double tempC, double halfBandC) {
  if (tempC <= -halfBandC) return 0;
  if (tempC >= halfBandC) return 1;
  final t = (tempC + halfBandC) / (2 * halfBandC);
  return t * t * (3 - 2 * t);
}

/// Порог эффективной глубины снега для исключения влажности и грязи, §5.4.
///
/// Три опорных состояния:
/// - предыдущие дни и день гонки ниже нуля → 2 см;
/// - предыдущие дни выше нуля, день гонки ниже нуля → 5 см;
/// - день гонки выше нуля → 10 см.
///
/// Между ними порог меняется плавно в полосе ±[snowWetnessTransitionC]
/// вокруг нуля, без скачка при переходе температуры через 0 °C.
double wetnessSnowThresholdM({
  required double tempC,
  required double prevAvgTempC,
}) {
  final dayWarm = _zeroTransition01(tempC, snowWetnessTransitionC);
  final prevWarm = _zeroTransition01(prevAvgTempC, snowWetnessTransitionC);
  return snowWetnessColdThresholdM +
      (snowWetnessWarmThresholdM - snowWetnessColdThresholdM) * dayWarm +
      (snowWetnessPrevWarmThresholdM - snowWetnessColdThresholdM) *
          prevWarm *
          (1 - dayWarm);
}

/// Исключать ли влажность почвы и мокрость/грязь под снегом, §5.4.
bool snowExcludesWetness({
  required double snowDepthM,
  required double tempC,
  required double prevAvgTempC,
}) {
  if (snowDepthM <= 0 || !snowDepthM.isFinite) return false;
  return snowDepthM >=
      wetnessSnowThresholdM(tempC: tempC, prevAvgTempC: prevAvgTempC);
}

/// Исключать ли фактор травы под снегом, §8.1.
///
/// Строго глубже 10 см: на границе 10 см трава ещё учитывается.
bool snowExcludesGrass(double snowDepthM) =>
    snowDepthM.isFinite && snowDepthM > snowGrassThresholdM;

/// Базовый снежный множитель для графика и калибровки кривой.
///
/// В отличие от [snowFactor] не добавляет свежий снег, корку и укатку:
/// показывает саму зависимость от температуры/глубины по [curve].
/// [effectiveDepthM] — уже эффективная глубина снега, м.
double snowCurveFactor({
  required ProfileCurve curve,
  required FactorProfile profile,
  required double effectiveDepthM,
  required double tempC,
}) {
  final snow = profile.snow;
  if (effectiveDepthM <= 0 || effectiveDepthM < snow.thresholdM) return 1.0;
  if (tempC > 0) {
    if (effectiveDepthM < snow.dirtBelowM) {
      final t = clampDouble(
        (effectiveDepthM - snow.thresholdM) /
            math.max(0.0001, snow.dirtBelowM - snow.thresholdM),
        0,
        1,
      );
      return clampDouble(
        snow.dirtFactorMin + (snow.dirtFactorMax - snow.dirtFactorMin) * t,
        1.0,
        profile.clampMax,
      );
    }
    final t = clampDouble((effectiveDepthM - snow.slushAboveM) / 0.30, 0, 1);
    return clampDouble(
      snow.slushFactorMin + (snow.slushFactorMax - snow.slushFactorMin) * t,
      1.0,
      profile.clampMax,
    );
  }
  final depth = math.min(effectiveDepthM, snow.maxDepthM);
  final coeff = curve.at(tempC);
  var factor = 1 + snow.depthCoeff * depth * coeff;
  if (depth > snow.deepFromM && tempC >= snow.deepMinTempC) {
    factor += snow.deepCoeff * (depth - snow.deepFromM) * coeff;
  }
  factor = math.min(factor, snow.deepCap);
  return clampDouble(factor, 1.0, profile.clampMax);
}

/// Множитель снега, §5.5 и §8.3.
///
/// [urbanity] — 0..1, [roadClass] — класс дороги, [groomed] — укатанность.
/// [snowDepthM] — сырая глубина из прогноза/архива. [priorTmaxC] и
/// [priorPrecipMm] включают корку после оттепели; без них корка не
/// учитывается.
double snowFactor({
  required double snowDepthM,
  required double tempC,
  required double freshSnowCm,
  required double urbanity,
  required RoadClass roadClass,
  required bool groomed,
  required FactorProfile profile,
  double priorTmaxC = 0,
  double priorPrecipMm = 0,
}) {
  if (snowDepthM <= 0 || !snowDepthM.isFinite) return 1.0;

  final effective = effectiveSnowDepth(
    snowDepthM: snowDepthM,
    urbanity: urbanity,
    roadClass: roadClass,
    groomed: groomed,
    profile: profile,
  );

  final snow = profile.snow;
  if (effective < snow.thresholdM) return 1.0;

  // Плюсовая температура: снег тает и превращается в мокрую грунтовку или
  // слякоть. Формула холодного снега здесь даёт неверный знак. Влажность
  // почвы не участвует: состояние снега задают глубина и температура.
  if (tempC > 0) {
    if (effective < snow.dirtBelowM) {
      final t = clampDouble(
        (effective - snow.thresholdM) /
            math.max(0.0001, snow.dirtBelowM - snow.thresholdM),
        0,
        1,
      );
      return clampDouble(
        snow.dirtFactorMin + (snow.dirtFactorMax - snow.dirtFactorMin) * t,
        1.0,
        profile.clampMax,
      );
    }
    final t = clampDouble((effective - snow.slushAboveM) / 0.30, 0, 1);
    return clampDouble(
      snow.slushFactorMin + (snow.slushFactorMax - snow.slushFactorMin) * t,
      1.0,
      profile.clampMax,
    );
  }

  final tempCoeff = snow.tempCoeff.at(tempC);
  final depth = math.min(effective, snow.maxDepthM);
  final depthPart = snow.depthCoeff * depth * tempCoeff;
  final freshPart = math.min(
    snow.freshAddMax,
    freshSnowCm * snow.freshAddPerCm,
  );
  var factor = 1 + depthPart + freshPart;
  // Глубокий снег выше 30 см замедляет сильнее, чем даёт линейная формула:
  // в рыхлом снегу проваливаются и на каждом шаге тратят больше. Добавка
  // не трогает мелкий/средний снег и отключается в экстремальный мороз,
  // где снег обычно жёсткий или укатанный.
  if (depth > snow.deepFromM && tempC >= snow.deepMinTempC) {
    factor += snow.deepCoeff * (depth - snow.deepFromM) * tempCoeff;
  }
  factor = math.min(factor, snow.deepCap);
  if (groomed) factor = math.min(factor, profile.groomed.factorCap);
  factor *= crustFactor(
    snowDepthM: effective,
    tempC: tempC,
    priorTmaxC: priorTmaxC,
    priorPrecipMm: priorPrecipMm,
    profile: profile,
  );
  return clampDouble(factor, 1.0, profile.clampMax);
}

/// Множитель болота с зимней логикой, §6.5.
///
/// Под снегом ≥ [snowCoverM] болото не мёрзнет: фактор не снижается. Без снега
/// и после недели ≤ −10 °C замерзает только верхняя корка, и фактор всё равно
/// не ниже [frozenTop].
double bogFactor({
  required String kind,
  required double snowDepthM,
  required double avgTemp5C,
  required int frozenDays,
  required FactorProfile profile,
  bool groomed = false,
}) {
  final base = profile.bog[kind] ?? 1.0;
  if (base <= 1.0) return 1.0;

  final snowCover = profile.bog['snowCoverM'] ?? 0.05;
  if (snowDepthM >= snowCover) {
    // Укатка снега не укатывает болото под ним.
    return base;
  }

  final frozenTemp = profile.bog['frozenTopTempC'] ?? -10;
  final minDays = (profile.bog['frozenTopMinDays'] ?? 7).round();
  if (avgTemp5C <= frozenTemp && frozenDays >= minDays) {
    final frozenTop = profile.bog['frozenTop'] ?? 1.20;
    return math.min(base, frozenTop);
  }
  return base;
}

/// Итоговый множитель участка: покрытие × обувь × погода.
double segmentFactor({
  required SurfaceType surface,
  required Wetness wetness,
  required bool isBog,
  required double bogFactorValue,
  required ShoeKind? shoe,
  required bool isFord,
  required double heatFactorValue,
  required double snowFactorValue,
  required double snowDepthM,
  required double tempC,
  required double prevAvgTempC,
  required FactorProfile profile,
}) {
  final excludeWetness = snowExcludesWetness(
    snowDepthM: snowDepthM,
    tempC: tempC,
    prevAvgTempC: prevAvgTempC,
  );
  final factorWetness = excludeWetness ? Wetness.dry : wetness;
  final type = effectiveSurfaceType(surface);
  final surfaceForFactor = excludeWetness && type == SurfaceType.mud
      ? SurfaceType.dirt
      : type;
  final surfacePart = surfaceFactor(
    surface: surfaceForFactor,
    wetness: factorWetness,
    profile: profile,
    isBog: isBog,
    bogFactor: bogFactorValue,
    snowDepthM: snowDepthM,
  );
  final snowCovers =
      snowFactorValue > 1.0 &&
      !isBog &&
      type != SurfaceType.lakeIce &&
      type != SurfaceType.snowPacked &&
      type != SurfaceType.snowDeep;
  final shoePart = shoeFactor(
    shoe: shoe,
    // На снегу обувь сравнивается со снежным классом, а не с травой или
    // асфальтом под ним. Без глубины выбираем консервативный глубокий снег.
    surface: snowCovers ? SurfaceType.snowDeep : surfaceForFactor,
    wetness: factorWetness,
    profile: profile,
    isFord: isFord,
  );
  return clampDouble(
    surfacePart * shoePart * heatFactorValue * snowFactorValue,
    profile.clampMin,
    profile.clampMax,
  );
}
