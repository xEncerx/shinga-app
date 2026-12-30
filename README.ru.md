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
- Синхронизация библиотеки и пользовательских обложек между устройствами напрямую или через собственный сервер.
- Редактирование метаданных и обложек тайтлов, смена источника с сохранением ваших данных.
- Чтение во встроенном браузере с блокировщиком рекламы или во внешнем браузере.

## Планируется

- Встроенный редактор для создания и редактирования плагинов.

## Скачать

Скачайте приложение на [странице Releases](https://github.com/xEncerx/shinga-app/releases).

<details>
<summary>Сборка из исходников</summary>

### Подготовка

Установите Git, PowerShell 7.4+, Flutter 3.50.4, стабильную версию Rust через rustup и инструменты сборки C++. В Windows включите режим разработчика и установите Visual Studio с компонентами для разработки классических приложений на C++.

Выполните команды в одном сеансе PowerShell. Скрипт генерирует код в отдельном временном кеше Pub. Не удаляйте его до конца сборки. Отдельно скачивать shinga-cloud или настраивать подпись релиза не нужно.

```powershell
git clone https://github.com/xEncerx/shinga-app.git
cd shinga-app
./.github/prepare.ps1
```

### Android

Установите JDK 17 и Android SDK с NDK `28.2.13676358`. Для сборки отладочного APK:

```powershell
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
flutter build apk --debug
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
- [shinga-cloud](https://github.com/xEncerx/shinga-cloud) — синхронизация библиотеки и сервер для самостоятельного размещения.
