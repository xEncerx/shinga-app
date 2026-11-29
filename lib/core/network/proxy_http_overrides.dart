import 'dart:io';

import 'package:shinga/core/network/rotating_http_client.dart';
import 'package:system_proxy_reader/system_proxy_reader.dart';

/// Applies direct, system, or custom HTTP-proxy routing to app-owned clients.
class ProxyHttpOverrides extends HttpOverrides {
  /// Creates a [ProxyHttpOverrides] instance.
  ProxyHttpOverrides(this.proxySettings);

  /// The proxy settings to apply to the HTTP client.
  SystemProxySettings proxySettings;
  _CustomProxy? _custom;
  bool _direct = false;

  /// Changes whenever the applied transport policy is replaced.
  int get revision => _revision;
  int _revision = 0;

  /// Applies direct routing to subsequent requests.
  void useDirect() {
    _direct = true;
    _custom = null;
    _revision++;
  }

  /// Applies a manual system-proxy snapshot.
  void useSystem(SystemProxySettings settings) {
    proxySettings = settings;
    _direct = false;
    _custom = null;
    _revision++;
  }

  /// Applies an HTTP proxy URL, after validating its authority and credentials.
  void useCustom(String value) {
    final proxy = _CustomProxy.parse(value);
    _custom = proxy;
    _direct = false;
    _revision++;
  }

  /// Validates an HTTP proxy URL without retaining its credentials.
  static void validateCustom(String value) => _CustomProxy.parse(value);

  /// Resolves the currently applied proxy policy for [uri].
  String findProxy(Uri uri) => _findProxy(uri, proxySettings, _custom, _direct);

  static String _findProxy(
    Uri uri,
    SystemProxySettings settings,
    _CustomProxy? custom,
    bool direct,
  ) {
    if (direct) return 'DIRECT';
    if (custom != null) return 'PROXY ${custom.authority}';
    if (_shouldBypass(uri, settings)) return 'DIRECT';

    final proxy = _proxyForScheme(uri.scheme, settings);
    return proxy == null ? 'DIRECT' : 'PROXY $proxy';
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return RotatingHttpClient(() => _createClient(context), () => revision);
  }

  HttpClient _createClient(SecurityContext? context) {
    final proxy = _custom;
    final system = proxySettings;
    final direct = _direct;
    final attemptedChallenges = <(String, String?)>{};
    final client = super.createHttpClient(context)
      ..findProxy = (uri) => _findProxy(uri, system, proxy, direct);
    client.authenticateProxy = (host, port, scheme, realm) async {
      if (proxy == null || proxy.host != host || proxy.port != port || proxy.username == null) {
        return false;
      }
      final normalizedScheme = scheme.toLowerCase();
      // A repeated challenge means these credentials were rejected.
      if (!attemptedChallenges.add((normalizedScheme, realm))) return false;
      final credentials = switch (normalizedScheme) {
        'basic' => HttpClientBasicCredentials(proxy.username!, proxy.password!),
        'digest' => HttpClientDigestCredentials(proxy.username!, proxy.password!),
        _ => null,
      };
      if (credentials == null) return false;
      client.addProxyCredentials(host, port, realm ?? '', credentials);
      return true;
    };
    return client;
  }

  static String? _proxyForScheme(String scheme, SystemProxySettings settings) {
    final proxyList = settings.proxy;
    if (proxyList == null) return null;

    String? defaultProxy;
    for (final rawEntry in proxyList.split(';')) {
      final entry = rawEntry.trim();
      if (entry.isEmpty) continue;

      final separator = entry.indexOf('=');
      if (separator == -1) {
        defaultProxy ??= _normalizeProxy(entry);
        continue;
      }

      final entryScheme = entry.substring(0, separator).trim();
      if (entryScheme.toLowerCase() == scheme.toLowerCase()) {
        return _normalizeProxy(entry.substring(separator + 1));
      }
    }

    return defaultProxy;
  }

  static bool _shouldBypass(Uri uri, SystemProxySettings settings) {
    final bypassList = settings.proxyBypass;
    if (bypassList == null) return false;

    for (final rawRule in bypassList.split(';')) {
      var rule = rawRule.trim();
      if (rule.isEmpty) continue;

      if (rule.toLowerCase() == '<local>') {
        if (!uri.host.contains('.')) return true;
        continue;
      }

      rule = rule.replaceFirst(RegExp('^[a-z][a-z0-9+.-]*://', caseSensitive: false), '');
      rule = rule.replaceFirst(RegExp(r'/+$'), '');
      if (_matchesRule(rule, uri.host) || _matchesRule(rule, '${uri.host}:${uri.port}')) {
        return true;
      }
    }

    return false;
  }
}

final class _CustomProxy {
  const _CustomProxy(this.host, this.port, this.username, this.password);

  final String host;
  final int port;
  final String? username;
  final String? password;
  static final _authorityPattern = RegExp(
    r'^http://(?:[^@/?#]+@)?(?:\[[^\]]+\]|[^@:/?#]+):[0-9]+/?$',
    caseSensitive: false,
  );

  String get authority => '${host.contains(':') && !host.startsWith('[') ? '[$host]' : host}:$port';

  static _CustomProxy parse(String value) {
    try {
      final uri = Uri.parse(value);
      if (!_authorityPattern.hasMatch(value)) throw const FormatException();
      if (uri.scheme != 'http' ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          uri.port < 1 ||
          uri.port > 65535 ||
          (uri.path.isNotEmpty && uri.path != '/') ||
          uri.hasQuery ||
          uri.hasFragment) {
        throw const FormatException();
      }
      String? user;
      String? password;
      if (uri.userInfo.isNotEmpty) {
        final separator = uri.userInfo.indexOf(':');
        if (separator < 0) throw const FormatException();
        user = Uri.decodeComponent(uri.userInfo.substring(0, separator));
        password = Uri.decodeComponent(uri.userInfo.substring(separator + 1));
      }
      return _CustomProxy(uri.host, uri.port, user, password);
    } on Object {
      throw const FormatException('Invalid HTTP proxy URL');
    }
  }
}

String? _normalizeProxy(String value) {
  var proxy = value.trim();
  if (proxy.contains('@')) {
    throw const FormatException('Unsupported system proxy authority');
  }
  final scheme = RegExp('^([a-z][a-z0-9+.-]*)://', caseSensitive: false).firstMatch(proxy);
  if (scheme != null) {
    if (scheme.group(1)!.toLowerCase() != 'http') {
      throw const FormatException('Unsupported proxy transport');
    }
    proxy = proxy.substring(scheme.end);
  }
  proxy = proxy.replaceFirst(RegExp(r'/+$'), '');
  return proxy.isEmpty ? null : proxy;
}

bool _matchesRule(String rule, String value) {
  final pattern = RegExp.escape(rule).replaceAll(r'\*', '.*').replaceAll(r'\?', '.');
  return RegExp('^$pattern\$', caseSensitive: false).hasMatch(value);
}
