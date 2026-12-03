import 'package:flutter/widgets.dart';

/// Глобальное состояние обучающего тура.
///
/// Оверлей живёт выше `Navigator`, поэтому состояние вынесено в синглтон:
/// экран Ultra, диалоги и карта только показывают шаг и подписывают действие
/// кнопки «Далее». Логика сценария остаётся в `pace_tour_part.dart`.
class UltraTourController extends ChangeNotifier {
  UltraTourController._();

  static final UltraTourController instance = UltraTourController._();

  /// Прямоугольники подсвечиваемых элементов. Заполняется виджетами
  /// [TourAnchor], когда они появляются на экране.
  final TourAnchors anchors = TourAnchors();

  static const int _totalSteps = 17;

  bool _active = false;
  int _step = 1;
  String _text = '';
  List<String> _anchorIds = const <String>[];
  bool _busy = false;
  bool _last = false;
  bool _dim = true;
  bool _canBack = false;
  int _pulse = 0;
  int _pulseStrength = 1;
  VoidCallback? _advance;
  VoidCallback? _back;
  VoidCallback? _skip;

  bool get active => _active;
  int get step => _step;
  int get totalSteps => _totalSteps;
  String get text => _text;
  List<String> get anchorIds => _anchorIds;
  bool get busy => _busy;
  bool get last => _last;

  /// Затемнять ли всё вокруг подсвеченного участка.
  bool get dim => _dim;

  /// Доступна ли кнопка «Назад».
  bool get canBack => _canBack;

  /// Счётчик «покажи нажатие». Оверлей замечает изменение и запускает волну.
  int get pulse => _pulse;

  /// 1 — обычная волна, 2 — заметная: дольше и расходится дальше.
  int get pulseStrength => _pulseStrength;

  /// Показывает шаг. [anchorIds] — один или несколько элементов, которые
  /// нужно вырезать из затемнения (прямоугольники объединяются).
  void show({
    required int step,
    required String text,
    List<String> anchorIds = const <String>[],
    bool busy = false,
    bool last = false,
    bool dim = true,
    bool canBack = false,
  }) {
    _active = true;
    _step = step;
    _text = text;
    _anchorIds = List<String>.of(anchorIds);
    _busy = busy;
    _last = last;
    _dim = dim;
    _canBack = canBack;
    notifyListeners();
  }

  /// Обновляет только текст/якорь, не сбрасывая действие «Далее».
  void update({String? text, List<String>? anchorIds, bool? busy, bool? last}) {
    if (text != null) _text = text;
    if (anchorIds != null) _anchorIds = List<String>.of(anchorIds);
    if (busy != null) _busy = busy;
    if (last != null) _last = last;
    notifyListeners();
  }

  /// Подписывает действие кнопки «Далее». Вызывается экраном, диалогом или
  /// картой на время текущего шага.
  void bindAdvance(VoidCallback action) => _advance = action;

  void clearAdvance() => _advance = null;

  /// Нажатие «Далее». Обработчик снимается до вызова, чтобы повторное нажатие
  /// не сработало дважды.
  void next() {
    if (_busy) return;
    final action = _advance;
    if (action == null) return;
    _advance = null;
    action();
  }

  /// Подписывает действие кнопки «Назад».
  void bindBack(VoidCallback action) => _back = action;

  /// Нажатие «Назад».
  void back() {
    if (_busy) return;
    _back?.call();
  }

  void bindSkip(VoidCallback action) => _skip = action;

  void skip() {
    final action = _skip;
    if (action == null) return;
    _skip = null;
    action();
  }

  /// Волна «здесь нажали». Действие при этом выполняет сценарий.
  void emitPulse({int strength = 1}) {
    _pulse++;
    _pulseStrength = strength;
    notifyListeners();
  }

  /// Завершает тур и прячет оверлей.
  void finish() {
    _active = false;
    _busy = false;
    _last = false;
    _dim = true;
    _canBack = false;
    _anchorIds = const <String>[];
    _advance = null;
    _back = null;
    _skip = null;
    notifyListeners();
  }

  /// Сброс между тестами.
  void resetForTest() {
    _active = false;
    _step = 1;
    _text = '';
    _anchorIds = const <String>[];
    _busy = false;
    _last = false;
    _dim = true;
    _canBack = false;
    _pulse = 0;
    _pulseStrength = 1;
    _advance = null;
    _back = null;
    _skip = null;
    anchors.clear();
  }
}

/// Реестр подсвечиваемых элементов: id → контекст виджета.
class TourAnchors {
  final Map<String, BuildContext> _contexts = <String, BuildContext>{};

  void register(String id, BuildContext context) {
    _contexts[id] = context;
  }

  void unregister(String id, BuildContext context) {
    if (identical(_contexts[id], context)) {
      _contexts.remove(id);
    }
  }

  /// Прямоугольник элемента в глобальных координатах. `null`, если элемент
  /// ещё не построен или уже удалён.
  Rect? rect(String id) {
    final context = _contexts[id];
    if (context == null) return null;
    final object = context.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize) {
      return null;
    }
    final origin = object.localToGlobal(Offset.zero);
    return origin & object.size;
  }

  /// Прокручивает элемент в видимую область. Нужно для рядов длинной таблицы
  /// и пунктов меню, которые могут не поместиться на экране.
  Future<void> ensureVisible(String id) async {
    final context = _contexts[id];
    if (context == null) return;
    try {
      await Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } catch (_) {
      // Элемент вне прокрутки или уже исчез — это не ошибка тура.
    }
  }

  void clear() => _contexts.clear();
}
