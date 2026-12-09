import 'package:flutter/foundation.dart';

/// Пересоздаёт дерево экранов без выхода из приложения.
///
/// Нужен после восстановления резервной копии: `SharedPreferences` уже
/// содержат новые значения, но загруженные экраны держат старые в памяти.
/// `CalculatorApp` слушает [revision] и меняет ключ `CalculatorPage`, поэтому
/// `PaceView` и остальные экраны проходят `initState` заново.
class AppReload {
  AppReload._();

  static final AppReload instance = AppReload._();

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  void reload() {
    revision.value++;
  }
}
