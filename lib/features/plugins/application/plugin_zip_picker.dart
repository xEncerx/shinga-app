import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Selects a native ZIP and hands bounded exact bytes to the application manager.
final class PluginZipPicker {
  /// Keeps native file authority outside presentation widgets.
  const PluginZipPicker();

  /// Cancellation is non-mutating; archive validation remains manager-owned.
  Future<PluginPackageOpen?> open(PluginManager manager) async {
    try {
      final selected = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'ZIP',
            extensions: ['zip'],
            mimeTypes: ['application/zip'],
            uniformTypeIdentifiers: ['public.zip-archive'],
          ),
        ],
      );
      if (selected == null) return null;
      if (await selected.length() > PluginZipArchive.maxInputBytes) {
        throw const PluginArchiveTooLarge();
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in selected.openRead()) {
        if (bytes.length + chunk.length > PluginZipArchive.maxInputBytes) {
          throw const PluginArchiveTooLarge();
        }
        bytes.add(chunk);
      }
      return manager.openZip(bytes.takeBytes());
    } on FileSystemException {
      throw const PluginPersistenceUnavailable();
    }
  }
}
