# Shinga

[![English](https://img.shields.io/badge/lang-English-blue.svg)](README.md)
[![Русский](https://img.shields.io/badge/lang-Русский-red.svg)](README.ru.md)

Shinga is an open-source Flutter app for discovering, organizing, and reading manga, manhwa, manhua, webtoons, comics, and novels.

## Platforms

| Windows | Android | Web | Linux | macOS | iOS |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ❌ | 🕒 | 🕒 | 🕒 |

✅ Supported · ❌ Not supported · 🕒 Planned

## Features

- Connect sources through plugins to browse and search titles.
- Keep a local library with custom bookmarks, reading progress, ratings, and notes.
- Customize title metadata and covers, and switch sources while keeping your data.
- Read in the built-in browser with ad blocking or in an external browser.

## Planned

- Built-in plugin editor for creating and editing plugins.
- Synchronization between devices.

## Download

Get the app from our [Releases page](https://github.com/xEncerx/shinga-app/releases).

<details>
<summary>Build from source</summary>

### Setup

Install Flutter and the build tools for your target platform.

```bash
git clone https://github.com/xEncerx/shinga-app.git
cd shinga-app
flutter pub get
dart run slang
dart run build_runner build --delete-conflicting-outputs
```

### Android

Release Android builds must be signed. Put your keystore at `android/app/release-keystore.jks` and create `android/app/key.properties`:

```properties
storeFile=release-keystore.jks
storePassword=
keyAlias=
keyPassword=
```

Keep the keystore and `key.properties` private.

```bash
flutter build apk --release --split-per-abi
```

### Windows

```bash
flutter build windows --release
```

</details>

## Related projects

- [shinga-plugin-resources](https://github.com/xEncerx/shinga-plugin-resources) — plugin documentation and resources.
- [d4rt](https://github.com/xEncerx/d4rt) — Dart interpreter fork used to run plugins.
- [webview_guardian](https://github.com/xEncerx/webview_guardian) — WebView ad-blocking library.
