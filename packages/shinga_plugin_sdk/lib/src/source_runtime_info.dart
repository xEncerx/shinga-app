import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_values.dart';

part 'source_runtime_info.g.dart';
part 'source_runtime_info.native_graph.g.dart';

/// An immutable description of the selected execution profile.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceRuntimeInfo {
  SourceRuntimeInfo._(this.platform, this.locale, Set<String> capabilities)
    : capabilities = Set.unmodifiable(capabilities);

  /// The execution platform.
  final String platform;

  /// The host-selected effective application locale captured after admission.
  final LocaleTag locale;

  /// Profile-supported capabilities, not operation grants.
  final Set<String> capabilities;
}

/// Creates host-owned runtime information for one invocation.
SourceRuntimeInfo createNativeSourceRuntimeInfo(
  String platform,
  LocaleTag locale,
  Set<String> capabilities,
) => SourceRuntimeInfo._(platform, locale, capabilities);
