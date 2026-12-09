import 'package:flutter/foundation.dart';

/// События о состоянии локальных данных.
///
/// Экран слушает [corruptStore] и показывает уведомление, когда
/// `PersistedJsonStore` обнаруживает повреждённый JSON и сохраняет его копию.
class DataHealth {
  DataHealth._();

  /// Ключ последнего хранилища, для которого сохранена повреждённая копия.
  static String? lastCorruptKey;

  /// Счётчик событий: увеличивается при каждой новой сохранённой копии.
  static final ValueNotifier<int> corruptStore = ValueNotifier<int>(0);

  /// Сообщает о сохранённой копии повреждённых данных.
  static void reportCorruptStore(String storageKey) {
    lastCorruptKey = storageKey;
    corruptStore.value++;
  }
}
