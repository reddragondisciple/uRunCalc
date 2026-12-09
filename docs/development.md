# Разработка

Документ для локального запуска, проверок и работы с CI. Пользовательское
описание и установка готовых сборок — в [README](../README.md).

## Требования

- Flutter stable.
- Dart 3.14+ (см. `environment.sdk` в `pubspec.yaml`).
- Для Linux-сборки: `clang`, `cmake`, `ninja`, `pkg-config`,
  `libgtk-3-dev`, `libsecret-1-dev` (защищённое хранилище ключей);
  проверить окружение можно командой `flutter doctor`.
- Для запуска защищённого хранилища на Linux нужен keyring:
  `gnome-keyring` или `kwalletmanager`.

CI фиксирует версии Flutter, чтобы `dart format` и анализатор не «плавали»
между релизами:

- job `analyze-and-test` — Flutter `3.50.1`;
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
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test --coverage
```

Точечный запуск тестов:

```bash
flutter test test/rational_test.dart
flutter test test/widget_test.dart
flutter test --plain-name "Ultra"
flutter test integration_test/app_smoke_test.dart -d linux
```

Golden-тесты обновляются командой:

```bash
flutter test test/table_golden_test.dart --update-goldens
```

Они включены только на Linux: шрифты загружаются явно, поэтому CI на
Ubuntu и локальный Linux дают один и тот же результат.

## CI

Конфигурация — `.github/workflows/ci.yml`. На каждый push и pull request
выполняются:

1. `dart format --output=none --set-exit-if-changed lib test`;
2. `flutter analyze`;
3. `flutter test --coverage` и проверка порога 80 %;
4. integration smoke на Linux через `xvfb-run`;
5. сборка Linux-пакетов (`.deb`, `.rpm`, `.tar.gz`) на Ubuntu 22.04;
6. сборка Windows ZIP на `windows-latest`.

Артефакты CI:

- `coverage` — `coverage/lcov.info`;
- `linux-packages` — пакеты и архив Linux-сборки;
- `windows-x64` — ZIP с Windows-сборкой.

## Структура и тесты

Описание слоёв, ключевых модулей и групп тестов — в
[architecture.md](architecture.md). Сборка под платформы — в
[building.md](building.md). Выпуск релиза — в [releasing.md](releasing.md).

## Журнал диагностики

На нативных платформах журнал пишется в
`<каталог поддержки>/logs/uruncalc.log`; при 512 КБ он сдвигается в
`uruncalc.log.1`. На web журнал хранится только в памяти. Посмотреть отчёт
можно в приложении: `Info` → «Диагностика и журнал».

## Web

Web-сборка работает, но импорт GPX на web недоступен: для него нужна
файловая система. Экран работает без хранилища треков.
