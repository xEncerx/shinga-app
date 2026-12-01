import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shinga/core/network/proxy_http_overrides.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
import 'package:system_proxy_reader/system_proxy_reader.dart';

/// Owns persisted proxy selection and connects it to global transport policy.
final class NetworkSettingsService implements NetworkSettings {
  /// Creates the owner with an optional isolated secure-storage implementation.
  NetworkSettingsService(this._overrides, {FlutterSecureStorage? storage})
    : _storage = storage ?? _defaultStorage;

  static const _channel = MethodChannel('shinga/system_proxy');
  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'shinga_network_proxy',
      resetOnError: false,
      migrateOnAlgorithmChange: false,
    ),
  );
  static const _key = 'network_proxy';
  final ProxyHttpOverrides _overrides;
  final FlutterSecureStorage _storage;
  NetworkProxyMode _mode = NetworkProxyMode.system;
  String _url = '';
  Future<void> _tail = Future.value();
  bool _closed = false;

  @override
  NetworkProxyMode get mode => _mode;
  @override
  String get customUrl => _url;

  /// Loads the applied policy before any app-owned client is created.
  Future<void> initialize() async {
    final data = await _storage.read(key: _key);
    if (data != null) {
      final decoded = jsonDecode(data) as Map<String, dynamic>;
      _mode = NetworkProxyMode.values.byName(decoded['mode'] as String);
      _url = decoded['url'] as String;
      if (_url.isNotEmpty) validateCustom(_url);
    }
    final system = _mode == NetworkProxyMode.system
        ? await _readSystem()
        : const SystemProxySettings();
    _setPolicy(_mode, _url, system);
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed' && !_closed) await refreshSystem();
      });
    }
  }

  @override
  void validateCustom(String customUrl) => ProxyHttpOverrides.validateCustom(customUrl);

  Future<SystemProxySettings> _readSystem() async {
    if (Platform.isWindows) return const WindowsProxyReader().read();
    if (!Platform.isAndroid) return const SystemProxySettings();

    final proxy = await _channel.invokeMapMethod<String, dynamic>('read');
    if (proxy == null) return const SystemProxySettings();
    final pac = proxy['pac'] as String?;
    final host = proxy['host'] as String?;
    final port = proxy['port'] as int?;
    final exclusions = (proxy['exclusions'] as List<Object?>?)?.cast<String>().join(';');
    return SystemProxySettings(
      autoConfigUrl: pac == null || pac.isEmpty ? null : pac,
      proxy: host == null || host.isEmpty || port == null
          ? null
          : '${host.contains(':') && !host.startsWith('[') ? '[$host]' : host}:$port',
      proxyBypass: exclusions,
    );
  }

  void _setPolicy(NetworkProxyMode mode, String url, SystemProxySettings system) {
    switch (mode) {
      case NetworkProxyMode.direct:
        _overrides.useDirect();
      case NetworkProxyMode.system:
        _overrides.useSystem(system);
      case NetworkProxyMode.custom:
        _overrides.useCustom(url);
    }
  }

  @override
  Future<void> refreshSystem() {
    final operation = _tail.then((_) async {
      final system = await _readSystem();
      if (!_closed && _mode == NetworkProxyMode.system) _overrides.useSystem(system);
    });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  @override
  Future<void> apply(NetworkProxyMode mode, String customUrl) {
    final operation = _tail.then((_) async {
      if (mode == NetworkProxyMode.custom || customUrl.isNotEmpty) validateCustom(customUrl);
      final system = mode == NetworkProxyMode.system
          ? await _readSystem()
          : const SystemProxySettings();
      await _storage.write(key: _key, value: jsonEncode({'mode': mode.name, 'url': customUrl}));
      _setPolicy(mode, customUrl, system);
      _mode = mode;
      _url = customUrl;
    });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  @override
  NetworkCheck check(NetworkProxyMode mode, String customUrl) =>
      _NetworkCheck(this, mode, customUrl);

  /// Stops platform notifications and waits for admitted persistence writes.
  Future<void> dispose() async {
    _closed = true;
    if (Platform.isAndroid) _channel.setMethodCallHandler(null);
    await _tail;
  }
}

final class _NetworkCheck implements NetworkCheck {
  _NetworkCheck(this._owner, this._mode, this._url) {
    result = _run().timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        cancel();
        return false;
      },
    );
  }
  final NetworkSettingsService _owner;
  final NetworkProxyMode _mode;
  final String _url;
  HttpClient? _client;
  bool _cancelled = false;
  @override
  late final Future<bool> result;

  Future<bool> _run() async {
    try {
      final system = _mode == NetworkProxyMode.system
          ? await _owner._readSystem()
          : const SystemProxySettings();
      if (_cancelled) return false;
      final policy = ProxyHttpOverrides(system);
      switch (_mode) {
        case NetworkProxyMode.direct:
          policy.useDirect();
        case NetworkProxyMode.system:
          policy.useSystem(system);
        case NetworkProxyMode.custom:
          policy.useCustom(_url);
      }
      final client = (_client = policy.createHttpClient(null))
        ..connectionTimeout = const Duration(seconds: 10);
      final request = await client
          .getUrl(Uri.parse('https://www.google.com/generate_204'))
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 15));
      await response.drain<void>().timeout(const Duration(seconds: 15));
      return !_cancelled && response.statusCode >= 200 && response.statusCode < 400;
    } on IOException {
      return false;
    } on TimeoutException {
      return false;
    } finally {
      _client?.close(force: true);
      _client = null;
    }
  }

  @override
  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }
}
