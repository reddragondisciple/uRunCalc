# Релиз

Документ для подготовки и публикации сборок. Пользовательская установка — в
[README](../README.md), сборка под платформы — в [building.md](building.md).

## Версия

Перед релизом синхронизируйте версию:

- `pubspec.yaml` — `version: X.Y.Z+build`;
- `packaging/nfpm.yaml` — `version: X.Y.Z`;
- тег GitHub Release.

Текущий опубликованный релиз — `3.0.0`; в нём выложен APK для Android arm64.

## Android APK и AAB

Собрать универсальный APK:

```bash
flutter build apk --release
```

Файл появится в `build/app/outputs/flutter-apk/app-release.apk`. Для меньшего
размера можно собрать отдельные файлы под архитектуры:

```bash
flutter build apk --release --split-per-abi
```

Для Google Play обычно собирают bundle:

```bash
flutter build appbundle
```

Результат — `build/app/outputs/bundle/release/app-release.aab`.

## Подпись release-сборки Android

Реквизиты ключа хранятся вне репозитория: `android/key.properties`, сам ключ —
`android/key.jks` (оба в `.gitignore`). Шаблон —
`android/key.properties.example`.

Создать ключ и заполнить `key.properties`:

```bash
keytool -genkeypair -v -keystore android/key.jks -keyalg RSA \
  -keysize 2048 -validity 10000 -alias uruncalc
cp android/key.properties.example android/key.properties
# вписать storePassword/keyPassword и оставить storeFile=../key.jks
```

`android/app/build.gradle.kts` подписывает release этим ключом, если файл
`android/key.properties` существует. Без него release собирается отладочным
ключом с предупреждением в логе — такой APK нельзя публиковать.

Проверить подпись:

```bash
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

Ключ `key.jks` и пароли нужно сохранить в надёжном месте: потеря ключа не
даст выпускать обновления.

## GitHub Release

1. Открыть `https://github.com/reddragondisciple/uRunCalc/releases`.
2. Нажать `Draft a new release`.
3. Указать новый тег, например `3.0.0`, и заголовок релиза.
4. Приложить APK из `build/app/outputs/flutter-apk/` в раздел `Assets`.
5. Нажать `Publish release`.

Через GitHub CLI:

```bash
gh release create 3.0.0 build/app/outputs/flutter-apk/app-release.apk \
  --title "uRunCalc 3.0.0" --notes "Описание изменений"
```

Для prerelease добавьте `--prerelease`.

## Идентификаторы

Единый идентификатор приложения: `com.reddragondisciple.uruncalc`
(Android `applicationId`/`namespace`, iOS/macOS bundle ID, Linux
`APPLICATION_ID`).

## Чек-лист перед публикацией

- [ ] Версия обновлена в `pubspec.yaml` и `packaging/nfpm.yaml`.
- [ ] `dart format --output=none --set-exit-if-changed lib test` — чисто.
- [ ] `flutter analyze` — без замечаний.
- [ ] `flutter test` — все тесты проходят.
- [ ] Release подписан ключом из `android/key.properties`, а не отладочным.
- [ ] `key.jks` и пароли сохранены вне репозитория.
- [ ] `android:allowBackup="false"`: личные GPX-треки и таблицы не попадают в
      облачный бэкап Android.
- [ ] Лицензия — проприетарная, см. `LICENSE`.
- [ ] Проверен импорт большого и битого GPX.
- [ ] Проверены карта, сохранение района и работа без интернета.
- [ ] Web-сборка работает; импорт GPX на web осознанно недоступен.
- [ ] Пункт «Править высоты вручную» скрыт до реализации ручных D+/D−.
