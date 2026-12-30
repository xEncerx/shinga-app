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
- Sync your library and custom covers across devices, directly or through an optional self-hosted server.
- Customize title metadata and covers, and switch sources while keeping your data.
- Read in the built-in browser with ad blocking or in an external browser.

## Planned

- Built-in plugin editor for creating and editing plugins.

## Download

Get the app from our [Releases page](https://github.com/xEncerx/shinga-app/releases).

<details>
<summary>Build from source</summary>

### Setup

Install Git, PowerShell 7.4+, Flutter 3.50.4, stable Rust via rustup, and a native C++ toolchain. On Windows, enable Developer Mode and install Visual Studio's Desktop development with C++ workload.

Run these commands in the same PowerShell session. Preparation generates code in a private temporary Pub cache; keep it until you're done building. No separate cloud checkout or release credentials are needed.

```powershell
git clone https://github.com/xEncerx/shinga-app.git
cd shinga-app
./.github/prepare.ps1
```

### Android

Install JDK 17 and the Android SDK with NDK `28.2.13676358`. For a debug APK:

```powershell
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
flutter build apk --debug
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
- [shinga-cloud](https://github.com/xEncerx/shinga-cloud) — library sync and optional self-hosted server.
