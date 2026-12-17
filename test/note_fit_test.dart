import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/note_fit.dart';

void main() {
  group('bindNoteSeparator', () {
    test('привязывает точку к предыдущему слову', () {
      expect(bindNoteSeparator('Гель · Вода'), 'Гель\u00A0· Вода');
    });

    test('не трогает заметку без разделителя', () {
      expect(bindNoteSeparator('Вода'), 'Вода');
    });

    test('обрабатывает несколько разделителей', () {
      expect(
        bindNoteSeparator('Гель · Вода · Кола'),
        'Гель\u00A0· Вода\u00A0· Кола',
      );
    });
  });

  group('noteUnits', () {
    test('держит «слово ·» единым куском', () {
      expect(noteUnits(bindNoteSeparator('Гель · Вода')), [
        'Гель\u00A0·',
        'Вода',
      ]);
    });

    test('отбрасывает пустые куски', () {
      expect(noteUnits('  Гель   Вода '), ['Гель', 'Вода']);
    });
  });

  group('hyphenationPoints', () {
    test('делит слово по слогам', () {
      expect(hyphenationPoints('Заправка'), [2, 6]);
      expect(hyphenationPoints('Кидекша'), [2, 5]);
      expect(hyphenationPoints('Изотоник'), [1, 3, 5]);
    });

    test('не трогает односложное слово', () {
      expect(hyphenationPoints('Гель'), isEmpty);
    });
  });

  group('layoutNoteLines', () {
    double measure(String text) => text.length * 10.0;

    test('пустая заметка не даёт строк', () {
      expect(layoutNoteLines('  ', width: 100, measure: measure), isEmpty);
    });

    test('переносит слова и держит разделитель при предыдущем', () {
      expect(layoutNoteLines('Гель · Вода', width: 100, measure: measure), [
        'Гель\u00A0·',
        'Вода',
      ]);
    });

    test('дробит длинное слово по слогам с дефисом', () {
      final lines = layoutNoteLines('Заправка', width: 45, measure: measure);
      expect(lines.length, greaterThan(1));
      expect(lines.join().replaceAll('-', ''), 'Заправка');
      expect(lines.every((line) => measure(line) <= 45), isTrue);
      final fragments = lines.map((line) => line.replaceAll('-', '')).toList();
      expect(fragments.every((part) => part.length >= 2), isTrue);
    });

    test('неразбиваемое слово оставляет целиком', () {
      expect(layoutNoteLines('Кидекша', width: 20, measure: measure), [
        'Кидекша',
      ]);
    });
  });

  group('addSoftBreaks', () {
    test('дробит длинное слово по слогам', () {
      expect(addSoftBreaks('Заправка', 4), 'За\u00ADправ\u00ADка');
      expect(addSoftBreaks('Заправка', 6), 'За\u00ADправка');
      expect(addSoftBreaks('Кидекша', 5), 'Ки\u00ADдекша');
    });

    test('не оставляет хвост из одной буквы', () {
      for (final maxChars in [2, 3, 4, 5, 6]) {
        final parts = addSoftBreaks('Заправка', maxChars).split(softHyphen);
        expect(
          parts.every((part) => part.length >= 2),
          isTrue,
          reason: 'maxChars=$maxChars',
        );
      }
    });

    test('слово, которое нельзя разбить без одной буквы, не трогает', () {
      expect(addSoftBreaks('Кидекша', 2), 'Кидекша');
    });

    test('не начинает строку с «ь», «ъ» и «й»', () {
      for (final word in ['Ладью', 'Майка', 'Объезд', 'Полька']) {
        for (final maxChars in [2, 3, 4]) {
          final parts = addSoftBreaks(word, maxChars).split(softHyphen);
          expect(
            parts.skip(1).every((part) => !'ьъй'.contains(part[0])),
            isTrue,
            reason: '$word, maxChars=$maxChars: $parts',
          );
        }
      }
    });

    test('короткое слово не трогает', () {
      expect(addSoftBreaks('Вода', 6), 'Вода');
    });

    test('сохраняет точку с последним куском', () {
      expect(
        addSoftBreaks('Заправка\u00A0·', 5),
        'За\u00ADправ\u00ADка\u00A0·',
      );
    });
  });
}
