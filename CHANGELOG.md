## 0.4.0

Shinga has been completely rebuilt around plugins and a local-first library, replacing the server-backed catalog and Shinga account system.

### Added

- Added source plugins with ZIP installation and updates, individual settings, and enable, disable, and uninstall controls.
- Added plugin signature and compatibility checks, with network permissions shown before installation.
- Added browsing and search across connected sources, with source-specific filters, sorting, and discovery collections.
- Added a local library with customizable bookmarks, reading progress, personal ratings, notes, and saved reading links.
- Added optional library sync between devices.
- Added editing of saved title metadata and covers.
- Added switching a library title's source while preserving bookmarks, progress, ratings, notes, reading links, and metadata edits.
- Added title removal from the library with confirmation.
- Added direct, system proxy, and custom HTTP proxy modes, along with configurable base HTTP headers for plugins.
- Added searchable plugin logs with copying and JSON export.
- Added a Dart plugin SDK, examples, and a plugin signing tool.

### Changed

- Redesigned the adaptive interface, appearance settings, and title layouts.
- Improved error handling, startup diagnostics, image loading, and operation lifecycle management.

### Removed

- Removed the Shinga backend dependency for catalog access, accounts, and synchronization.

## 0.3.0

This release focuses on application stability, maintainability, and platform compatibility.

### Added

- Added native support for Windows system proxy settings.

### Changed

- Migrated local persistence and network caching from Hive-based storage to Drift and SQLite.
- Replaced several third-party abstractions with native Flutter or project-owned implementations.
- Updated Flutter, Dart, Android build tooling, and project dependencies.
- Improved dependency lifecycle management, asynchronous cleanup, and application state synchronization.
- Refined adaptive layouts, form behavior, bookmark interactions, and loading animations.

### Removed

- Removed the obsolete storage package and unused dependencies.

### Upgrade notes

- Updating from `0.2.0` requires signing in again. Existing local settings, ad blocker subscriptions, and search history are not migrated automatically.

## 0.2.0

Initial release.
