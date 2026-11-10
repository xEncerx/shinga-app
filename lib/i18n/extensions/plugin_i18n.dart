import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Extension on [PluginSignerStatus] to resolve its localized string representation.
extension PluginSignerStatusI18n on PluginSignerStatus {
  /// Returns the localized string corresponding to this [PluginSignerStatus].
  String get i18n => switch (this) {
    PluginSignerStatus.shingaDeveloper => t.plugins.signer.developer,
    PluginSignerStatus.trustedPublisher => t.plugins.signer.trusted,
    PluginSignerStatus.unknownSigned => t.plugins.signer.unknown,
    PluginSignerStatus.unsigned => t.plugins.signer.unsigned,
    PluginSignerStatus.invalid => t.plugins.signer.invalid,
  };
}

/// Extension on [PluginReadiness] to resolve its localized string representation.
extension PluginReadinessX on PluginReadiness {
  /// Returns the localized string corresponding to this [PluginReadiness].
  String get i18n => switch (this) {
    PluginReadiness.ready => t.plugins.status.ready,
    PluginReadiness.disabled => t.plugins.status.disabled,
    PluginReadiness.configurationRequired => t.plugins.status.configurationRequired,
    PluginReadiness.incompatible => t.plugins.status.incompatible,
  };
}

/// Extension on [CatalogHomeKind] to resolve its localized string representation.
extension CatalogHomeKindX on CatalogHomeKind {
  /// Returns the localized string corresponding to this [CatalogHomeKind].
  String get i18n => switch (this) {
    CatalogHomeKind.recommended => t.home.recommended,
    CatalogHomeKind.latest => t.home.latest,
    CatalogHomeKind.popular => t.home.popular,
    CatalogHomeKind.trending => t.home.trending,
    CatalogHomeKind.custom => '',
  };
}
