# Shinga

[![English](https://img.shields.io/badge/lang-English-blue.svg)](README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](README.ru.md)

Shinga — open-source Flutter-приложение для поиска, организации и чтения манги, манхвы, маньхуа, вебтунов, комиксов и новелл.

## Платформы

| Windows | Android | Web | Linux | macOS | iOS |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ❌ | 🕒 | 🕒 | 🕒 |

✅ Поддерживается · ❌ Не поддерживается · 🕒 Планируется

## Возможности

- Подключение источников через плагины для просмотра и поиска тайтлов.
- Локальная библиотека с настраиваемыми закладками, прогрессом чтения, оценками и заметками.
- Редактирование метаданных и обложек тайтлов, смена источника с сохранением ваших данных.
- Чтение во встроенном браузере с блокировщиком рекламы или во внешнем браузере.

## Планируется

- Встроенный редактор для создания и редактирования плагинов.
- Синхронизация между устройствами.

## Скачать

Скачайте приложение на [странице Releases](https://github.com/xEncerx/shinga-app/releases).

<details>
<summary>Сборка из исходников</summary>

### Подготовка

Установите Flutter и инструменты сборки для целевой платформы.

```bash
git clone https://github.com/xEncerx/shinga-app.git
cd shinga-app
flutter pub get
dart run slang
dart run build_runner build --delete-conflicting-outputs
```

### Android

Release-сборка Android должна быть подписана. Поместите keystore в `android/app/release-keystore.jks` и создайте `android/app/key.properties`:

```properties
storeFile=release-keystore.jks
storePassword=
keyAlias=
keyPassword=
```

Не публикуйте keystore и `key.properties`.

```bash
flutter build apk --release --split-per-abi
```

### Windows

```bash
flutter build windows --release
```

</details>

## Связанные проекты

- [shinga-plugin-resources](https://github.com/xEncerx/shinga-plugin-resources) — документация и ресурсы для плагинов.
- [d4rt](https://github.com/xEncerx/d4rt) — форк интерпретатора Dart для выполнения плагинов.
- [webview_guardian](https://github.com/xEncerx/webview_guardian) — библиотека блокировки рекламы в WebView.
