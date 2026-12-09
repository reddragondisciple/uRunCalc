# AGENTS.md

Краткая памятка для AI-агентов и новых контрибьюторов.
Пользовательская документация — `README.md`, техническая — `docs/`,
план и статусы — `docs/work-plan.md`.

## Проект

uRunCalc (`ultra_run_calc`) — Flutter-приложение для трейловых
ультрамарафонов: калькулятор темпа, таблицы чекпойнтов, GPX, профиль высот,
карта, погода и покрытие, PDF-печать. Android, iOS, Linux, Windows, macOS, Web.

- Flutter stable, Dart `^3.14.0`.
- CI фиксирует Flutter `3.50.1` для format/analyze/test и сборок.
  Версия не «плавает»; менять только осознанно и вместе с переформатом.

## Быстрый старт

```bash
flutter pub get
flutter run -d linux          # linux | windows | macos | chrome | android
```

## Проверки перед коммитом (как в CI)

```bash
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test --coverage
```

Точечно:

```bash
flutter test test/rational_test.dart
flutter test --plain-name "Ultra"
```

## Язык и стиль

- Комментарии, `///`-доккомментарии, документация и тексты UI — по-русски;
  идентификаторы — по-английски.
- Строки интерфейса — только через `lib/core/app_strings.dart`, без хардкода.
- Форматирование — `dart format`, линты — `flutter_lints`.
  `// ignore` — только с пояснением рядом.
- Документация держится ~80 колонок.

## Архитектура

- `lib/core/` — чистая логика без Flutter: `rational`, `expression_parser`,
  `time_math`, `persisted_json_store`, `app_strings`.
- `lib/features/<режим>/` — экраны. `pace_view.dart` намеренно разбит на
  `part`-файлы; не сливать их обратно.
- `lib/widgets/`, `lib/theme/` — переиспользуемые виджеты и палитра.
- Новую логику выносить в чистые модули и покрывать unit-тестами.

## Данные и совместимость

- Состояние — `SharedPreferences` через `PersistedJsonStore`
  (debounce, последовательная запись, версия схемы).
- Ключи версионируются: `*_vN`. Миграции не удалять — старые данные должны
  открываться (пример: `100M → VR` у Mad Fox Ultra).
- GPX лежат в каталоге приложения, в prefs — только метаданные; лимит 50 МБ.
- Web: нет GPX-импорта и файлового кэша карт. GPS — только Android/iOS.
  Это ограничения платформы, а не баги.

## Тесты

- Фикстуры — только `test/fixtures/`, на файлы в корне не ссылаться.
- Чистая логика — unit-тесты, интерфейс — widget-тесты.
- Личные треки (`/*.gpx`, `EventsTracks/`, `userTracks/`) не коммитить.

## Процесс

- Коммит по-русски с префиксом области: `Pace:`, `Ultra:`, `GPX:`, `Карта:`,
  `CI:`. Один коммит — одно логическое изменение.
- Изменил поведение — обнови `docs/architecture.md`; статусы и чекбоксы —
  в `docs/work-plan.md`; пользовательское — в `README.md`.
- Новые зависимости — только с обоснованием.
- Не трогать `build/`, `android/`, `ios/`, `linux/`, `windows/`, `macos/`,
  `web/` без необходимости; анализатор их исключает.
- После правок Dart/Flutter — hot reload или hot restart через dart MCP.

## Ориентиры

- `docs/development.md` — запуск и CI.
- `docs/architecture.md` — слои, модули, хранение, тесты.
- `docs/building.md` — сборка платформ и пакетов.
- `docs/releasing.md` — релизы и подпись Android.
