import 'dart:io';

import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';

/// A safe host policy failure, never a raw DNS, URL or TLS diagnostic.
final class PluginNetworkException implements Exception {
  /// Carries one closed safe failure.
  const PluginNetworkException(this.code);

  /// Author-observable code.
  final PluginHttpErrorCode code;
}

/// Owns URL, grant and direct-address semantics in one host-controlled place.
abstract final class PluginNetworkPolicy {
  /// Validates a destination without conflating manifest syntax with routing safety.
  static void requireUrl(Uri uri) {
    if (!uri.isAbsolute ||
        !uri.hasAuthority ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.host.endsWith('.') ||
        uri.host.codeUnits.any((unit) => unit > 127) ||
        (InternetAddress.tryParse(uri.host) == null &&
            NetworkHostPattern.tryParse(uri.host) == null)) {
      throw const PluginNetworkException(PluginHttpErrorCode.invalidRequest);
    }
  }

  /// Matches exact hosts or proper subdomains; a wildcard never includes its apex.
  static bool matches(NetworkHostPattern pattern, String host) {
    final normalized = host.toLowerCase();
    return pattern.includeSubdomains
        ? normalized.endsWith('.${pattern.host}') && normalized.length > pattern.host.length + 1
        : normalized == pattern.host;
  }

  /// Whether an approval covers every destination of a requested pattern.
  static bool covers(NetworkHostPattern approved, NetworkHostPattern requested) {
    if (!requested.includeSubdomains) return matches(approved, requested.host);
    return approved.includeSubdomains &&
        (approved.host == requested.host || requested.host.endsWith('.${approved.host}'));
  }

  /// Requires both requested permission and explicit live approval on every hop.
  static void requireGrant(
    Uri uri,
    Iterable<NetworkHostPattern> requested,
    Iterable<NetworkHostPattern> approved,
  ) {
    requireUrl(uri);
    if (!requested.any((pattern) => matches(pattern, uri.host)) ||
        !approved.any((pattern) => matches(pattern, uri.host))) {
      throw const PluginNetworkException(PluginHttpErrorCode.denied);
    }
  }

  /// Rejects non-global unicast addresses, including IPv4-mapped IPv6 aliases.
  static bool isPublicAddress(InternetAddress address) {
    final bytes = address.rawAddress;
    if (bytes.length == 16) {
      if (bytes.take(10).every((value) => value == 0) && bytes[10] == 255 && bytes[11] == 255) {
        return _publicV4(bytes.sublist(12));
      }
      // Only global unicast 2000::/3; exclude protocol/documentation transition ranges.
      if ((bytes[0] & 0xe0) != 0x20) return false;
      if (bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          ((bytes[2] == 0 && bytes[3] <= 0x2f) || (bytes[2] == 0x0d && bytes[3] == 0xb8))) {
        return false;
      }
      if (bytes[0] == 0x20 && bytes[1] == 0x02) return false;
      if (bytes[0] == 0x3f && bytes[1] == 0xff && (bytes[2] & 0xf0) == 0) return false;
      return true;
    }
    return bytes.length == 4 && _publicV4(bytes);
  }

  static bool _publicV4(List<int> bytes) {
    final a = bytes[0];
    final b = bytes[1];
    final c = bytes[2];
    if (a == 0 || a == 10 || a == 127 || a >= 224) return false;
    if (a == 100 && b >= 64 && b <= 127) return false;
    if (a == 169 && b == 254) return false;
    if (a == 172 && b >= 16 && b <= 31) return false;
    if (a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99))) {
      return false;
    }
    if (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) return false;
    if (a == 203 && b == 0 && c == 113) return false;
    return true;
  }
}
