# Разработка

Документ для локального запуска, проверок и работы с CI. Пользовательское
описание и установка готовых сборок — в [README](../README.md).

## Требования

- Flutter stable.
- Dart 3.9+ (см. `environment.sdk` в `pubspec.yaml`).
- Для Linux-сборки: `clang`, `cmake`, `ninja`, `pkg-config`,
  `libgtk-3-dev`; проверить окружение можно командой `flutter doctor`.

CI фиксирует версии Flutter, чтобы `dart format` и анализатор не «плавали»
между релизами:

- job `analyze-and-test` — Flutter `3.47.7`;
- jobs `build-linux-packages` и `build-windows` — Flutter `3.50.1`.

Обновлять версии нужно осознанно, вместе с переформатом.

## Запуск

```bash
flutter pub get
flutter run
```

Для запуска на конкретной платформе:

```bash
flutter run -d linux
flutter run -d windows
flutter run -d macos
flutter run -d chrome
```

## Проверки

Перед коммитом и pull request:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

Точечный запуск тестов:

```bash
flutter test test/rational_test.dart
flutter test test/widget_test.dart
flutter test --plain-name "Ultra"
```

## CI

Конфигурация — `.github/workflows/ci.yml`. На каждый push и pull request
выполняются:

1. `dart format --output=none --set-exit-if-changed lib test`;
2. `flutter analyze`;
3. `flutter test`;
4. сборка Linux-пакетов (`.deb`, `.rpm`, `.tar.gz`) на Ubuntu 22.04;
5. сборка Windows ZIP на `windows-latest`.

Артефакты CI:

- `linux-packages` — пакеты и архив Linux-сборки;
- `windows-x64` — ZIP с Windows-сборкой.

## Структура и тесты

Описание слоёв, ключевых модулей и групп тестов — в
[architecture.md](architecture.md). Сборка под платформы — в
[building.md](building.md). Выпуск релиза — в [releasing.md](releasing.md).

## Web

Web-сборка работает, но импорт GPX на web недоступен: для него нужна
файловая система. Экран работает без хранилища треков.
