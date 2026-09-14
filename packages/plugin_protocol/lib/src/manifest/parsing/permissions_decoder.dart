import 'package:plugin_protocol/src/common/common.dart';
import 'package:plugin_protocol/src/manifest/models/models.dart';

const DiagnosticCode _unknownPermissionCode = 'manifest.permissions.unknown';
const DiagnosticCode _invalidHostPatternCode = 'manifest.permissions.network.host.invalid';
const DiagnosticCode _duplicateHostPatternCode = 'manifest.permissions.network.host.duplicate';

/// Decodes plugin permissions, treating a missing object as no permissions.
PluginPermissions? decodePermissions(
  JsonObjectReader? reader,
  DiagnosticCollector diagnostics,
) {
  if (reader == null) {
    return const PluginPermissions();
  }

  final initialDiagnosticCount = diagnostics.diagnostics.length;
  for (final permission in reader.value.keys) {
    if (permission != 'network') {
      diagnostics.error(
        code: _unknownPermissionCode,
        path: reader.path.field(permission),
        message: 'Unknown permission "$permission".',
      );
    }
  }

  NetworkPermission? network;
  if (reader.value.containsKey('network')) {
    final networkReader = reader.optionalObject('network');
    if (networkReader != null) {
      network = _decodeNetworkPermission(networkReader, diagnostics);
    }
  }

  if (diagnostics.hasErrorsSince(initialDiagnosticCount)) {
    return null;
  }
  return PluginPermissions(network: network);
}

NetworkPermission? _decodeNetworkPermission(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final initialDiagnosticCount = diagnostics.diagnostics.length;
  final hostsPath = reader.path.field('hosts');
  final hosts = <NetworkHostPattern>[];
  final hostPaths = <JsonPath>[];

  if (!reader.value.containsKey('hosts')) {
    diagnostics.reportMissingField(hostsPath);
  } else {
    final rawHosts = reader.value['hosts'];
    if (rawHosts is! JsonArray) {
      diagnostics.reportTypeMismatch(
        path: hostsPath,
        expected: 'array',
        actual: rawHosts,
      );
    } else {
      for (final (index, rawHost) in rawHosts.indexed) {
        final hostPath = hostsPath.index(index);
        if (rawHost is! String) {
          diagnostics.reportTypeMismatch(
            path: hostPath,
            expected: 'string',
            actual: rawHost,
          );
          continue;
        }

        final pattern = NetworkHostPattern.tryParse(rawHost);
        if (pattern == null) {
          diagnostics.error(
            code: _invalidHostPatternCode,
            path: hostPath,
            message: 'Invalid network host pattern "$rawHost".',
          );
          continue;
        }
        hosts.add(pattern);
        hostPaths.add(hostPath);
      }
    }
  }

  reader.reportUnknownFields(const {'hosts'});
  for (final index in NetworkPermission.duplicateHostIndexes(hosts)) {
    diagnostics.error(
      code: _duplicateHostPatternCode,
      path: hostPaths[index],
      message: 'Network host pattern "${hosts[index]}" is duplicated.',
    );
  }
  if (diagnostics.hasErrorsSince(initialDiagnosticCount)) {
    return null;
  }
  return NetworkPermission(hosts: hosts);
}
