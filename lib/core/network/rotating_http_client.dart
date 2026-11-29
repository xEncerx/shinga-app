import 'dart:async';
import 'dart:io';

/// Keeps caller configuration while replacing its transport after policy changes.
final class RotatingHttpClient implements HttpClient {
  /// Creates a client whose factory applies the current global transport policy.
  RotatingHttpClient(this._create, this._revision) : _client = _create(), _applied = _revision();

  final HttpClient Function() _create;
  final int Function() _revision;
  HttpClient _client;
  int _applied;
  bool _closed = false;
  final _retired = <WeakReference<HttpClient>>[];
  final _credentials = <(Uri, String, HttpClientCredentials)>[];
  final _proxyCredentials = <(String, int, String, HttpClientCredentials)>[];
  String Function(Uri)? _findProxy;
  bool _findProxySet = false;
  Future<bool> Function(Uri, String, String?)? _authenticate;
  bool _authenticateSet = false;
  Future<bool> Function(String, int, String, String?)? _authenticateProxy;
  bool _authenticateProxySet = false;
  Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? _connectionFactory;
  bool _connectionFactorySet = false;
  bool Function(X509Certificate, String, int)? _badCertificateCallback;
  bool _badCertificateSet = false;
  dynamic Function(String)? _keyLog;
  bool _keyLogSet = false;
  static const _callbackClient = #rotatingHttpClientCallback;

  HttpClient get _current {
    if (_closed) throw StateError('HTTP client is closed');
    final revision = _revision();
    if (revision != _applied) {
      final old = _client;
      final next = _create()
        ..idleTimeout = old.idleTimeout
        ..connectionTimeout = old.connectionTimeout
        ..maxConnectionsPerHost = old.maxConnectionsPerHost
        ..autoUncompress = old.autoUncompress
        ..userAgent = old.userAgent;
      _configure(next);
      _client = next;
      _applied = revision;
      _retired.removeWhere((reference) => reference.target == null);
      _retired.add(WeakReference(old));
    }
    return _client;
  }

  void _configure(HttpClient client) {
    if (_findProxySet) client.findProxy = _findProxy;
    if (_authenticateSet) _setAuthenticate(client, _authenticate);
    if (_authenticateProxySet) _setAuthenticateProxy(client, _authenticateProxy);
    if (_connectionFactorySet) client.connectionFactory = _connectionFactory;
    if (_badCertificateSet) client.badCertificateCallback = _badCertificateCallback;
    if (_keyLogSet) client.keyLog = _keyLog;
    for (final (uri, realm, credentials) in _credentials) {
      client.addCredentials(uri, realm, credentials);
    }
    for (final (host, port, realm, credentials) in _proxyCredentials) {
      client.addProxyCredentials(host, port, realm, credentials);
    }
  }

  void _setAuthenticate(HttpClient client, Future<bool> Function(Uri, String, String?)? callback) {
    client.authenticate = callback == null
        ? null
        : (uri, scheme, realm) =>
              runZoned(() => callback(uri, scheme, realm), zoneValues: {_callbackClient: client});
  }

  void _setAuthenticateProxy(
    HttpClient client,
    Future<bool> Function(String, int, String, String?)? callback,
  ) {
    client.authenticateProxy = callback == null
        ? null
        : (host, port, scheme, realm) => runZoned(
            () => callback(host, port, scheme, realm),
            zoneValues: {_callbackClient: client},
          );
  }

  @override
  Duration get idleTimeout => _client.idleTimeout;
  @override
  set idleTimeout(Duration value) => _client.idleTimeout = value;
  @override
  Duration? get connectionTimeout => _client.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _client.connectionTimeout = value;
  @override
  int? get maxConnectionsPerHost => _client.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _client.maxConnectionsPerHost = value;
  @override
  bool get autoUncompress => _client.autoUncompress;
  @override
  set autoUncompress(bool value) => _client.autoUncompress = value;
  @override
  String? get userAgent => _client.userAgent;
  @override
  set userAgent(String? value) => _client.userAgent = value;

  @override
  set findProxy(String Function(Uri)? value) {
    _findProxySet = true;
    _findProxy = value;
    _client.findProxy = value;
  }

  @override
  set authenticate(Future<bool> Function(Uri, String, String?)? value) {
    _authenticateSet = true;
    _authenticate = value;
    _setAuthenticate(_client, value);
  }

  @override
  set authenticateProxy(Future<bool> Function(String, int, String, String?)? value) {
    _authenticateProxySet = true;
    _authenticateProxy = value;
    _setAuthenticateProxy(_client, value);
  }

  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri, String?, int?)? value) {
    _connectionFactorySet = true;
    _connectionFactory = value;
    _client.connectionFactory = value;
  }

  @override
  set badCertificateCallback(bool Function(X509Certificate, String, int)? value) {
    _badCertificateSet = true;
    _badCertificateCallback = value;
    _client.badCertificateCallback = value;
  }

  @override
  set keyLog(dynamic Function(String)? value) {
    _keyLogSet = true;
    _keyLog = value;
    _client.keyLog = value;
  }

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) {
    _credentials.add((url, realm, credentials));
    (Zone.current[_callbackClient] as HttpClient? ?? _client).addCredentials(
      url,
      realm,
      credentials,
    );
  }

  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) {
    _proxyCredentials.add((host, port, realm, credentials));
    (Zone.current[_callbackClient] as HttpClient? ?? _client).addProxyCredentials(
      host,
      port,
      realm,
      credentials,
    );
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _current.open(method, host, port, path);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _current.openUrl(method, url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _current.get(host, port, path);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _current.getUrl(url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _current.post(host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _current.postUrl(url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _current.put(host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _current.putUrl(url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _current.delete(host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _current.deleteUrl(url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _current.patch(host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _current.patchUrl(url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _current.head(host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _current.headUrl(url);

  @override
  void close({bool force = false}) {
    _closed = true;
    _client.close(force: force);
    for (final reference in _retired) {
      reference.target?.close(force: force);
    }
    if (force) _retired.clear();
  }
}
