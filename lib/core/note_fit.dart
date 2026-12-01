/// Подгонка пользовательской заметки ПП под ширину клетки таблицы.
///
/// Модуль без Flutter: здесь только строковые преобразования. Реальный
/// размер шрифта измеряется в виджете через `TextPainter`.
library;

/// Неразрывный пробел.
const String _nbsp = '\u00A0';

/// Мягкий перенос: невидим, пока строка не разорвана в этом месте.
const String softHyphen = '\u00AD';

/// Гласные русского алфавита.
const String _vowels = 'аеёиоуыэюя';

/// Сочетания согласных, с которых может начинаться слог.
///
/// Список упрощённый: он нужен только для того, чтобы перенос не разрывал
/// привычные начала вроде «прав» или «стра». Если сочетания нет в списке,
/// слог начинается с последней согласной — это допустимый, хотя и менее
/// привычный перенос.
const Set<String> _onsets = {
  'бл',
  'бр',
  'вз',
  'вл',
  'вр',
  'вс',
  'вт',
  'гл',
  'гн',
  'гр',
  'дв',
  'др',
  'жд',
  'зб',
  'зв',
  'зд',
  'зл',
  'зм',
  'зн',
  'зр',
  'кл',
  'кн',
  'кр',
  'кс',
  'мл',
  'мн',
  'мр',
  'пл',
  'пр',
  'пс',
  'пт',
  'рв',
  'рж',
  'ск',
  'сл',
  'см',
  'сн',
  'сп',
  'ст',
  'сх',
  'тв',
  'тр',
  'фл',
  'фр',
  'хв',
  'хл',
  'хр',
  'цв',
  'шв',
  'шк',
  'шл',
  'шм',
  'шн',
  'шп',
  'шт',
  'взб',
  'взг',
  'взд',
  'взл',
  'взм',
  'взн',
  'взр',
  'вск',
  'всп',
  'вст',
  'скв',
  'скл',
  'скр',
  'спл',
  'спр',
  'ств',
  'стр',
};

/// Привязывает разделитель `·` к предыдущему слову.
///
/// В отображении точка не должна оставаться одна на строке, поэтому пробел
/// перед ней заменяется на неразрывный. Пробел после точки остаётся обычным:
/// перенос разрешён только после разделителя, например `Гель ·` / `Вода`.
String bindNoteSeparator(String note) {
  return note.replaceAll(' · ', '$_nbsp· ');
}

/// Делит заметку на неделимые куски по обычным пробелам.
///
/// Неразрывный пробел внутри куска сохраняет `слово ·` единым, поэтому
/// перенос возможен только между кусками. Пустые куски отбрасываются.
List<String> noteUnits(String note) {
  return note.split(' ').where((unit) => unit.isNotEmpty).toList();
}

bool _isVowel(String char) => _vowels.contains(char);

/// Буквы, с которых не может начинаться строка при переносе.
bool _isHardStart(String char) => char == 'ь' || char == 'ъ' || char == 'й';

/// Возможные позиции переноса слова по упрощённым правилам слогоделения.
///
/// Позиция `p` означает, что первая часть занимает `p` символов. Согласные
/// между двумя гласными распределяются по принципу максимального начала
/// слога: `Заправка` → `За|прав|ка`, `Кидекша` → `Ки|дек|ша`.
List<int> hyphenationPoints(String unit) {
  final lower = unit.toLowerCase();
  final n = lower.length;
  final vowels = <int>[
    for (var i = 0; i < n; i++)
      if (_isVowel(lower[i])) i,
  ];
  final points = <int>{};
  for (var v = 0; v + 1 < vowels.length; v++) {
    final left = vowels[v];
    final right = vowels[v + 1];
    final cluster = lower.substring(left + 1, right);
    var onset = 0;
    for (var length = cluster.length; length >= 1; length--) {
      if (_onsets.contains(cluster.substring(cluster.length - length))) {
        onset = length;
        break;
      }
    }
    // Одиночная согласная всегда может начинать слог.
    if (onset == 0 && cluster.isNotEmpty) onset = 1;
    final point = right - onset;
    if (point > 0 && !_isHardStart(lower[point])) points.add(point);
  }
  return points.toList()..sort();
}

/// Дробит слишком длинное слово мягкими переносами.
///
/// [maxChars] — сколько символов помещается в строку при минимальном размере
/// шрифта. Сначала используются позиции по правилам слогоделения, затем —
/// равномерная разбивка. Куски не короче [minFragment] символов, поэтому
/// хвостов из одной буквы не остаётся. Если разбить слово нельзя, оно
/// возвращается целиком — пусть `FittedBox` уменьшит его.
///
/// Неразрывная часть после `\u00A0` (например, `·`) всегда остаётся
/// приклеенной к последнему куску.
String addSoftBreaks(String unit, int maxChars, {int minFragment = 2}) {
  if (maxChars <= 0 || unit.length <= maxChars) return unit;
  final nbspAt = unit.indexOf(_nbsp);
  final head = nbspAt < 0 ? unit : unit.substring(0, nbspAt);
  final tail = nbspAt < 0 ? '' : unit.substring(nbspAt);
  if (head.length <= maxChars) return unit;

  final n = head.length;
  final rulePoints = <int>[
    for (final point in hyphenationPoints(head))
      if (point >= minFragment && n - point >= minFragment) point,
  ];
  // Слово без гласных или незнакомое: режем равномерно, но не перед
  // «ь», «ъ» и «й».
  final uniformPoints = <int>[
    for (var point = minFragment; point <= n - minFragment; point++)
      if (!_isHardStart(head[point])) point,
  ];

  List<int>? breaks;
  if (rulePoints.isNotEmpty) {
    breaks = _partition(n, maxChars, rulePoints, minFragment);
  }
  breaks ??= _partition(n, maxChars, uniformPoints, minFragment);
  if (breaks == null) return unit;

  final parts = <String>[];
  var from = 0;
  for (final to in breaks) {
    parts.add(head.substring(from, to));
    from = to;
  }
  return '${parts.join(softHyphen)}$tail';
}

/// Делит слово длины [length] на куски не длиннее [maxChars].
///
/// Возвращает позиции концов кусков или `null`, если разбить не удалось.
/// Сначала минимизируется число строк, затем — разброс длин кусков.
List<int>? _partition(
  int length,
  int maxChars,
  List<int> points,
  int minFragment,
) {
  final lines = List<int>.filled(length + 1, 1 << 30);
  final cost = List<int>.filled(length + 1, 1 << 30);
  final previous = List<int>.filled(length + 1, -1);
  lines[0] = 0;
  cost[0] = 0;
  for (var from = 0; from <= length; from++) {
    if (lines[from] == 1 << 30) continue;
    final candidates = <int>{
      for (final point in points)
        if (point - from >= minFragment && point - from <= maxChars) point,
      if (length - from >= minFragment && length - from <= maxChars) length,
    };
    for (final to in candidates) {
      final chunk = to - from;
      final nextLines = lines[from] + 1;
      final nextCost = cost[from] + chunk * chunk;
      if (nextLines < lines[to] ||
          (nextLines == lines[to] && nextCost < cost[to])) {
        lines[to] = nextLines;
        cost[to] = nextCost;
        previous[to] = from;
      }
    }
  }
  if (lines[length] == 1 << 30) return null;
  final breaks = <int>[];
  for (var at = length; at > 0; at = previous[at]) {
    breaks.add(at);
  }
  return breaks.reversed.toList();
}
