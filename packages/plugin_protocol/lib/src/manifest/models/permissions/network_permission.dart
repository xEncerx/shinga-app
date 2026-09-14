import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/manifest/models/permissions/network_host_pattern.dart';

/// Permission to access a fixed set of network hosts.
@immutable
final class NetworkPermission {
  /// Creates a network permission from a defensive copy of [hosts].
  NetworkPermission({required List<NetworkHostPattern> hosts})
    : hosts = List.unmodifiable(_validateHosts(hosts));

  /// Yields indexes after the first occurrence of each normalized host pattern.
  ///
  /// Lets parsers retain source-specific diagnostics without maintaining a second
  /// uniqueness policy beside the public model boundary.
  static Iterable<int> duplicateHostIndexes(Iterable<NetworkHostPattern> hosts) sync* {
    final uniqueHosts = <NetworkHostPattern>{};
    for (final (index, host) in hosts.indexed) {
      if (!uniqueHosts.add(host)) yield index;
    }
  }

  /// The allowed host patterns in declaration order.
  final List<NetworkHostPattern> hosts;
}

List<NetworkHostPattern> _validateHosts(List<NetworkHostPattern> hosts) {
  if (NetworkPermission.duplicateHostIndexes(hosts).isNotEmpty) {
    throw ArgumentError.value(
      hosts,
      'hosts',
      'must not contain duplicate normalized host patterns',
    );
  }
  return hosts;
}
