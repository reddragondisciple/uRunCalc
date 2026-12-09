# Сборка

Документ для сборки приложения под целевую платформу. Установка готовых
сборок и обзор режимов — в [README](../README.md). Выпуск релиза и подпись
Android — в [releasing.md](releasing.md).

## Linux

Десктопная поддержка включена по умолчанию
(`flutter config --enable-linux-desktop`). Нужны `clang`, `cmake`, `ninja`,
`pkg-config`, `libgtk-3-dev` и `libsecret-1-dev`; проверить окружение можно
командой `flutter doctor`. Для защищённого хранилища ключей во время работы
нужен `gnome-keyring` или `kwalletmanager`.

```bash
flutter build linux --release
```

Готовое приложение — `build/linux/x64/release/bundle/` (бинарник `uruncalc`,
каталоги `lib/` и `data/`). Запуск:

```bash
./build/linux/x64/release/bundle/uruncalc
```

Архив для раздачи:

```bash
tar -czf uruncalc-linux-x64.tar.gz -C build/linux/x64/release bundle
```

### Пакеты .deb и .rpm

Конфигурация nfpm лежит в `packaging/nfpm.yaml`. Скачать nfpm (версия
зафиксирована в CI) и собрать оба пакета:

```bash
curl -fsSLO https://github.com/goreleaser/nfpm/releases/download/v2.49.0/nfpm_2.49.0_Linux_x86_64.tar.gz
curl -fsSLO https://github.com/goreleaser/nfpm/releases/download/v2.49.0/checksums.txt
grep ' nfpm_2.49.0_Linux_x86_64.tar.gz$' checksums.txt | sha256sum -c -
tar xzf nfpm_2.49.0_Linux_x86_64.tar.gz nfpm

mkdir -p build/packages
./nfpm package -f packaging/nfpm.yaml -p deb -t build/packages/
./nfpm package -f packaging/nfpm.yaml -p rpm -t build/packages/
```

Пакеты кладут приложение в `/opt/uRunCalc`, запускалку — в
`/usr/bin/uruncalc`, desktop-файл и иконку — в `/usr/share`. Установка
(версию подставьте из `packaging/nfpm.yaml`):

```bash
sudo apt install ./build/packages/uruncalc_<version>-1_amd64.deb
sudo dnf install ./build/packages/uruncalc-<version>-1.x86_64.rpm
```

Пакеты x86_64 под glibc; arm64 и musl (Alpine) требуют отдельных сборок.
Готовые пакеты пока без криптографической подписи.

## Windows

Только на Windows с Visual Studio (workload «Desktop development with C++»).
На Linux/macOS собрать Windows-приложение нельзя — для этого в CI есть job
`build-windows` на `windows-latest`.

```bat
flutter build windows --release
```

Результат — `build/windows/x64/runner/Release/`. Для раздачи папку
архивируют в ZIP; то же делает CI, загружая артефакт `windows-x64`.

## macOS

Только на macOS с Xcode (`xcode-select --install`). На Linux собрать нельзя —
в `flutter build` даже нет macos-таргета.

```bash
flutter build macos --release
```

Результат — `build/macos/Build/Products/Release/uRunCalc.app`. Для публикации
нужны подпись Developer ID и нотаризация; для импорта GPX через
`file_selector` в sandbox в `macos/Runner/*.entitlements` добавлен entitlement
`com.apple.security.files.user-selected.read-write`.

## Web

```bash
flutter build web --release
```

Результат — `build/web/`. Web-сборка работает, но импорт GPX на web
недоступен: для него нужна файловая система. Карта на web использует
браузерный кэш вместо файлового.

## CI-артефакты

- `linux-packages` — `.deb`, `.rpm` и `uruncalc-linux-x64.tar.gz`;
- `windows-x64` — `uruncalc-windows-x64.zip`.

Android APK/AAB собираются отдельно; см. [releasing.md](releasing.md).
