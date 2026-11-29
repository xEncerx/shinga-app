import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/core/network/proxy_http_overrides.dart';
import 'package:shinga/features/settings/data/network_settings_service.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
import 'package:system_proxy_reader/system_proxy_reader.dart';

final class _Storage extends FlutterSecureStorage {
  String? value;
  bool fail = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => value;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (fail) throw StateError('storage unavailable');
    this.value = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('secure write failure leaves applied routing unchanged and storage restores', () async {
    final storage = _Storage();
    final policy = ProxyHttpOverrides(const SystemProxySettings());
    final settings = NetworkSettingsService(policy, storage: storage);
    await settings.initialize();
    await settings.apply(NetworkProxyMode.custom, 'http://user:p%40ss@127.0.0.1:8080');
    final destination = Uri.parse('https://example.org');
    expect(policy.findProxy(destination), 'PROXY 127.0.0.1:8080');
    storage.fail = true;
    await expectLater(settings.apply(NetworkProxyMode.direct, ''), throwsStateError);
    expect(settings.mode, NetworkProxyMode.custom);
    expect(policy.findProxy(destination), 'PROXY 127.0.0.1:8080');
    await settings.dispose();
    final restoredPolicy = ProxyHttpOverrides(const SystemProxySettings());
    final restored = NetworkSettingsService(restoredPolicy, storage: storage);
    await restored.initialize();
    expect(restored.mode, NetworkProxyMode.custom);
    expect(restoredPolicy.findProxy(destination), 'PROXY 127.0.0.1:8080');
    await restored.dispose();
  });
}
