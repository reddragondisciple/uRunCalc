import 'app_strings.dart';

/// Подписи клавиш экранных клавиатур для screen reader.
///
/// Символы вроде `⌫`, `√` и `×` читаются плохо или не читаются совсем,
/// поэтому для них заданы словесные подписи. Неизвестные клавиши (цифры и
/// буквы) возвращаются как есть.
String semanticKeyLabel(String key) {
  return switch (key) {
    'C' => AppStrings.keyClearHistory,
    'Сброс' => AppStrings.keyResetField,
    '⌫' => AppStrings.keyDelete,
    '00' => AppStrings.keyDoubleZero,
    '000' => AppStrings.keyTripleZero,
    'ОК' => AppStrings.keyDone,
    ':' => AppStrings.keyColon,
    '.' => AppStrings.keyDot,
    '/' => AppStrings.keyFractionSlash,
    '√' => AppStrings.keySquareRoot,
    '^' => AppStrings.keyPower,
    '÷' => AppStrings.keyDivide,
    '×' => AppStrings.keyMultiply,
    '%' => AppStrings.keyPercent,
    '±' => AppStrings.keySignToggle,
    '=' => AppStrings.keyEquals,
    '(' => AppStrings.keyOpenParen,
    ')' => AppStrings.keyCloseParen,
    _ => key,
  };
}
