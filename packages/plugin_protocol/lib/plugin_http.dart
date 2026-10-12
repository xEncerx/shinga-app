import 'dart:collection';
import 'dart:convert';

final _httpMethodToken = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Z-]+$");

/// Accepts generic uppercase HTTP tokens without silently normalizing authors.
bool isPluginHttpMethod(String value) => _httpMethodToken.hasMatch(value);

/// Memory defenses for the private HTTP path, independent of provider JSON.
abstract final class PluginHttpLimits {
  /// Inclusive compressed and decompressed body ceilings.
  static const int bodyBytes = 8 * 1024 * 1024;

  /// Inclusive aggregate header bytes, including names and repeated values.
  static const int headerBytes = 64 * 1024;

  /// Inclusive decoded JSON value and property-name count.
  static const int jsonNodes = 100000;

  /// Inclusive JSON container nesting, with the root at depth zero.
  static const int jsonDepth = 32;

  /// Maximum number of followed redirects.
  static const int redirects = 5;
}

/// Closed, safe failures which an author may catch without host details.
enum PluginHttpErrorCode {
  /// The request syntax or body is invalid.
  invalidRequest('http.invalid_request'),

  /// A header is unsafe or exceeds its budget.
  invalidHeaders('http.invalid_headers'),

  /// Requested and explicitly approved authority do not both cover the URL.
  denied('http.denied'),

  /// A direct destination is not a public routable address.
  unsafeAddress('http.unsafe_address'),

  /// The installation's authority or lifetime ended.
  stopped('http.stopped'),

  /// This request was cancelled.
  cancelled('http.cancelled'),

  /// The optional request timeout elapsed.
  timeout('http.timeout'),

  /// The global ceiling of physically unsettled HTTP operations is full.
  resourceLimit('http.resource_limit'),

  /// Body bytes or response headers exceed a passive memory defense.
  responseTooLarge('http.response_too_large'),

  /// The response cannot decode as the selected kind within its bounded graph.
  decodeFailed('http.decode_failed'),

  /// Redirect syntax or the redirect count is invalid.
  redirectFailed('http.redirect_failed'),

  /// A transport operation failed without exposing network or TLS details.
  transportFailed('http.transport_failed');

  const PluginHttpErrorCode(this.id);

  /// Stable safe code returned by the host.
  final String id;
}

/// Decodes an HTTP JSON body after bounding its lexical graph before allocation.
///
/// The JSON parser still owns grammar validation. This preflight prevents deeply
/// nested or very wide input from allocating an unbounded decoded graph first.
Object? decodePluginHttpJson(String text) {
  var nodes = 0;
  var depth = -1;
  for (var index = 0; index < text.length; index++) {
    final unit = text.codeUnitAt(index);
    if (unit == 0x7b || unit == 0x5b) {
      if (++depth > PluginHttpLimits.jsonDepth) throw const FormatException('HTTP JSON depth');
      nodes++;
    } else if (unit == 0x7d || unit == 0x5d) {
      depth--;
    } else if (unit == 0x22) {
      nodes++;
      for (++index; index < text.length; index++) {
        final next = text.codeUnitAt(index);
        if (next == 0x5c) {
          index++;
        } else if (next == 0x22) {
          break;
        }
      }
    } else if (unit == 0x2d ||
        (unit >= 0x30 && unit <= 0x39) ||
        unit == 0x74 ||
        unit == 0x66 ||
        unit == 0x6e) {
      nodes++;
      while (index + 1 < text.length) {
        final next = text.codeUnitAt(index + 1);
        if (next == 0x2c || next == 0x7d || next == 0x5d || next <= 0x20) break;
        index++;
      }
    }
    if (nodes > PluginHttpLimits.jsonNodes) throw const FormatException('HTTP JSON nodes');
  }
  return _ownHttpJson(jsonDecode(text));
}

Object? _ownHttpJson(Object? value) {
  if (value is List<Object?>) {
    for (var index = 0; index < value.length; index++) {
      value[index] = _ownHttpJson(value[index]);
    }
    return UnmodifiableListView<Object?>(value);
  }
  if (value is Map<String, Object?>) {
    for (final key in value.keys) {
      value[key] = _ownHttpJson(value[key]);
    }
    return UnmodifiableMapView<String, Object?>(value);
  }
  if (value is num && !value.isFinite) throw const FormatException('HTTP JSON number');
  return value;
}
