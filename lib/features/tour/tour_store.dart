import 'package:shared_preferences/shared_preferences.dart';

/// Отметка о пройденном обучающем туре Ultra.
///
/// Хранится отдельно от состояния таблиц: тур относится к приложению, а не к
/// конкретной дистанции. Ключ версионируется, чтобы новую версию тура можно
/// было показать повторно.
class UltraTourStore {
  const UltraTourStore();

  static const String seenKey = 'ultra_tour_seen_v1';

  Future<bool> seen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(seenKey) ?? false;
  }

  Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(seenKey, true);
  }

  /// Сброс нужен тестам и повторному запуску из меню.
  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(seenKey);
  }
}
