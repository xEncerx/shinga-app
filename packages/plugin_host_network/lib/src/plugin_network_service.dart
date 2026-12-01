import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_host_network/src/plugin_network_policy.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Host-only resolver seam; every returned direct address is checked before use.
typedef PluginNetworkResolver = Future<List<InternetAddress>> Function(String host);

/// Host-only physical connector receiving an already checked direct address.
///
/// Tests may route logical public hosts to fixtures here, never through URL policy.
typedef PluginCheckedConnector =
    Future<ConnectionTask<Socket>> Function(InternetAddress address, int port);

const _workKey = #pluginNetworkWork;
final _headerToken = RegExp(r"^[!#$%&'*+.^_`|~0-9a-z-]+$");
const _defaultHeaders = <String, String>{
  'user-agent': 'Shinga',
  'accept': '*/*',
  'accept-encoding': 'gzip',
};

/// Owns clients by installation identity, independently of persistence/backend HTTP.
final class PluginNetworkService {
  /// Creates a transport honoring the trusted global HttpOverrides creation policy.
  PluginNetworkService({
    Map<String, String> headers = _defaultHeaders,
    PluginNetworkResolver? resolver,
    PluginCheckedConnector? connector,
    this.idleTimeout = const Duration(minutes: 2),
  }) : _headers = _globalHeaders(headers),
       _resolver = resolver ?? InternetAddress.lookup,
       _connector = connector ?? Socket.startConnect {
    if (idleTimeout <= Duration.zero) throw ArgumentError.value(idleTimeout, 'idleTimeout');
  }

  /// Built-in host headers used until replaced by a user configuration.
  static const Map<String, String> defaultHeaders = _defaultHeaders;

  Map<String, String> _headers;

  /// Validates editor entries without changing the active base headers.
  static Map<String, String> validateUserHeaders(Iterable<MapEntry<String, String>> entries) {
    final values = <String, String>{};
    for (final entry in entries) {
      final name = entry.key.toLowerCase();
      if (values.containsKey(name)) {
        throw const PluginNetworkException(PluginHttpErrorCode.invalidHeaders);
      }
      values[name] = entry.value;
    }
    return _globalHeaders(values);
  }

  /// Replaces all host-wide headers; null restores the built-in defaults.
  void replaceUserHeaders(Iterable<MapEntry<String, String>>? entries) {
    _headers = entries == null ? _defaultHeaders : validateUserHeaders(entries);
  }

  final PluginNetworkResolver _resolver;
  final PluginCheckedConnector _connector;

  /// Idle client lifetime; this is not a request or invocation timeout.
  final Duration idleTimeout;
  final Set<PluginNetworkSession> _sessions = {};
  bool _disposed = false;
  Future<void>? _disposal;
  final _cleanup = Completer<void>();
  static final Set<_RequestWork> _outstanding = {};

  /// Passive global ceiling, derived from existing worker and native-call limits.
  static const int maxOutstanding =
      PluginRuntimeLimits.maxConcurrency * PluginRuntimeLimits.maxPendingHostCalls;

  /// Physically unsettled operations process-wide, including cancelled old bindings.
  int get outstandingRequests => _outstanding.length;

  /// Completes after disposal's deferred physical cleanup, which may await native TLS.
  Future<void> get deferredCleanup => _cleanup.future;

  void _sessionSettled(PluginNetworkSession session) {
    _sessions.remove(session);
    if (_disposed && _sessions.isEmpty && !_cleanup.isCompleted) _cleanup.complete();
  }

  /// Captures host-supplied requested permission and separately approved live grants.
  PluginNetworkSession bindInstallation(
    String installationId, {
    required Iterable<NetworkHostPattern> requestedHosts,
    required Iterable<NetworkHostPattern> grantedHosts,
  }) {
    if (_disposed ||
        !isPluginInstallationId(installationId) ||
        _sessions.any((session) => session.installationId == installationId && !session._stopped)) {
      throw StateError('Invalid or duplicate network installation');
    }
    final session = PluginNetworkSession._(
      this,
      installationId,
      List.unmodifiable(requestedHosts),
      List.unmodifiable(grantedHosts),
    );
    _sessions.add(session);
    return session;
  }

  /// Stops admission and aborts available handles without hanging on native TLS.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    await Future.wait(_sessions.toList().map((session) => session.stop()));
    if (_sessions.isEmpty && !_cleanup.isCompleted) _cleanup.complete();
  }
}

/// Live host-owned HTTP authority, captured with one installation binding.
final class PluginNetworkSession implements PluginHttpSession {
  PluginNetworkSession._(this._owner, this.installationId, this._requested, this._granted);
  final PluginNetworkService _owner;

  /// Opaque host-generated installation identity, never an author plugin ID.
  @override
  final String installationId;

  final List<NetworkHostPattern> _requested;
  List<NetworkHostPattern> _granted;
  final Set<_RequestWork> _active = {};
  HttpClient? _client;
  Timer? _idle;
  bool _stopped = false;
  Future<void>? _stop;

  /// Replaces live approvals, aborting work whose current hop is no longer granted.
  void replaceGrants(Iterable<NetworkHostPattern> grantedHosts) {
    if (_stopped) throw StateError('Network installation is stopped');
    _granted = List.unmodifiable(grantedHosts);
    for (final work in _active.toList()) {
      try {
        _require(work.destination);
      } on PluginNetworkException catch (error) {
        work.abort(error.code);
      }
    }
  }

  void _require(Uri uri) {
    if (_stopped || _owner._disposed) {
      throw const PluginNetworkException(PluginHttpErrorCode.stopped);
    }
    PluginNetworkPolicy.requireGrant(uri, _requested, _granted);
  }

  HttpClient _getClient() => _client ??= HttpClient()
    ..autoUncompress = false
    ..userAgent = null
    ..authenticate = ((_, _, _) async => false)
    ..connectionFactory = _connect;

  Future<ConnectionTask<Socket>> _connect(Uri uri, String? proxyHost, int? proxyPort) async {
    final work = Zone.current[_workKey]! as _RequestWork..check();
    // Authentication can reopen CONNECT with a scheme-less internal URI.
    // Plugin authority always belongs to the current logical destination.
    _require(work.destination);
    if (proxyHost != null && !uri.hasScheme) {
      // Dart can resend rejected proxy credentials without another auth callback.
      // Permit the challenge retry, but never loop until the request deadline.
      if (work.proxyAuthenticationRetried) {
        throw const PluginNetworkException(PluginHttpErrorCode.transportFailed);
      }
      work.proxyAuthenticationRetried = true;
    }
    ConnectionTask<Socket> task;
    if (proxyHost != null) {
      // The device proxy is trusted to resolve the ultimate origin. Do not
      // substitute plugin routing or accidentally apply origin policy to it.
      task = await Socket.startConnect(proxyHost, proxyPort!);
    } else {
      final literal = InternetAddress.tryParse(uri.host);
      final addresses = literal == null ? await _owner._resolver(uri.host) : [literal];
      work.check();
      _require(uri);
      if (addresses.isEmpty ||
          addresses.any((address) => !PluginNetworkPolicy.isPublicAddress(address))) {
        throw const PluginNetworkException(PluginHttpErrorCode.unsafeAddress);
      }
      task = await _owner._connector(addresses.first, uri.port);
    }
    work.task = task;
    if (work.failure != null) task.cancel();
    final connected = task.socket.then<Socket>((socket) async {
      var connection = socket;
      work
        ..socket = connection
        ..check();
      _require(work.destination);
      if (proxyHost == null && uri.scheme == 'https') {
        // Upgrade the physically pinned socket while checking the logical TLS
        // hostname. SecureSocket.secure does not perform another DNS lookup.
        connection = await SecureSocket.secure(connection, host: uri.host);
        work
          ..socket = connection
          ..check();
        _require(uri);
      }
      return connection;
    });
    return ConnectionTask.fromSocket(connected, task.cancel);
  }

  /// Executes without cookies, caching or retries, retaining physical ownership.
  ///
  /// Cancellation and optional timeout settle the logical call promptly. Native
  /// TLS handshakes may not be physically cancellable through Dart's public API;
  /// their operation and global capacity remain owned until actual settlement.
  @override
  Future<PluginHttpOutcome> execute(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) {
    if (command is PluginHttpRejected) {
      return Future.value(PluginHttpFailure(command.error));
    }
    if (_stopped || _owner._disposed) {
      return Future.value(const PluginHttpFailure(PluginHttpErrorCode.stopped));
    }
    if (PluginNetworkService._outstanding.length >= PluginNetworkService.maxOutstanding) {
      return Future.value(const PluginHttpFailure(PluginHttpErrorCode.resourceLimit));
    }
    final request = command as PluginHttpRequest;
    final work = _RequestWork(request.url);
    _idle?.cancel();
    _active.add(work);
    PluginNetworkService._outstanding.add(work);
    final registration = cancellationToken?.register(
      () => work.abort(PluginHttpErrorCode.cancelled),
    );
    final timeout = request.timeout == null
        ? null
        : Timer(request.timeout!, () => work.abort(PluginHttpErrorCode.timeout));
    work.physical = _runPhysical(request, work, registration, timeout);
    return Future.any([
      work.physical!,
      work.aborted.future.then<PluginHttpOutcome>(PluginHttpFailure.new),
    ]);
  }

  Future<PluginHttpOutcome> _runPhysical(
    PluginHttpRequest request,
    _RequestWork work,
    PluginCancellationRegistration? registration,
    Timer? timeout,
  ) async {
    try {
      return await runZoned(() => _execute(request, work), zoneValues: {_workKey: work});
    } on PluginNetworkException catch (error) {
      return PluginHttpFailure(error.code);
    } on FormatException {
      return PluginHttpFailure(work.failure ?? PluginHttpErrorCode.decodeFailed);
    } on Object {
      return PluginHttpFailure(work.failure ?? PluginHttpErrorCode.transportFailed);
    } finally {
      registration?.unregister();
      timeout?.cancel();
      // DNS/connect/upload/body futures have actually settled, not a raced
      // cancellation facade. Closing this request never closes a sibling client.
      work.request?.abort(
        PluginNetworkException(work.failure ?? PluginHttpErrorCode.transportFailed),
      );
      work.socket?.destroy();
      _active.remove(work);
      PluginNetworkService._outstanding.remove(work);
      if (_active.isEmpty) {
        if (_stopped) {
          _closeClient();
        } else {
          _idle = Timer(_owner.idleTimeout, _closeClient);
        }
      }
    }
  }

  Future<PluginHttpOutcome> _execute(PluginHttpRequest input, _RequestWork work) async {
    work.check();
    var uri = input.url.removeFragment();
    final query = input.query
        .map(
          (field) => '${Uri.encodeQueryComponent(field[0])}=${Uri.encodeQueryComponent(field[1])}',
        )
        .join('&');
    if (query.isNotEmpty) {
      uri = uri.replace(
        query: [if (uri.hasQuery && uri.query.isNotEmpty) uri.query, query].join('&'),
      );
    }
    var method = input.method;
    var body = _encodeBody(input);
    final headers = <String, String>{
      ..._owner._headers,
      ..._checkedHeaders(input.defaults),
      ..._checkedHeaders(input.headers),
    };
    if (input.bodyKind != null && !headers.containsKey('content-type')) {
      headers['content-type'] = switch (input.bodyKind) {
        'json' => 'application/json; charset=utf-8',
        'form' => 'application/x-www-form-urlencoded; charset=utf-8',
        _ => 'text/plain; charset=utf-8',
      };
    }
    _requireHeaderBudget(headers);
    for (var redirects = 0; ; redirects++) {
      work
        ..destination = uri
        ..proxyAuthenticationRetried = false
        ..check();
      _require(uri);
      final outgoing = await _getClient().openUrl(method, uri);
      work
        ..request = outgoing
        ..check();
      _require(uri);
      outgoing
        ..followRedirects = false
        // No pooled stale-connection retry or connection shared by siblings.
        ..persistentConnection = false
        ..contentLength = body?.length ?? 0;
      for (final header in headers.entries) {
        outgoing.headers.set(header.key, header.value);
      }
      _requireOutgoingHeaderBudget(outgoing.headers);
      if (body != null) outgoing.add(body);
      final response = await outgoing.close();
      work.check();
      _require(uri);
      final responseHeaders = _responseHeaders(response);
      final redirect =
          input.followRedirects && const {301, 302, 303, 307, 308}.contains(response.statusCode);
      final bytes = await _readBody(response, work, keep: !redirect);
      work
        ..request = null
        ..check();
      _require(uri);
      if (!redirect) {
        try {
          return PluginHttpSuccess(
            status: response.statusCode,
            finalUrl: uri,
            headers: responseHeaders,
            body: bytes!,
            responseKind: input.responseKind,
          );
        } on FormatException {
          throw const PluginNetworkException(PluginHttpErrorCode.decodeFailed);
        }
      }
      if (redirects >= PluginHttpLimits.redirects) {
        throw const PluginNetworkException(PluginHttpErrorCode.redirectFailed);
      }
      final locations = responseHeaders['location'];
      if (locations == null || locations.length != 1 || locations.single.isEmpty) {
        throw const PluginNetworkException(PluginHttpErrorCode.redirectFailed);
      }
      Uri next;
      try {
        next = uri.resolve(locations.single).removeFragment();
      } on FormatException {
        throw const PluginNetworkException(PluginHttpErrorCode.redirectFailed);
      }
      _require(next);
      if (uri.scheme != next.scheme ||
          uri.host.toLowerCase() != next.host.toLowerCase() ||
          uri.port != next.port) {
        const retained = {
          'accept',
          'accept-charset',
          'accept-language',
          'accept-encoding',
          'user-agent',
          'content-type',
          'content-encoding',
          'content-language',
          'content-location',
          'cache-control',
          'pragma',
          'if-match',
          'if-none-match',
          'if-modified-since',
          'if-unmodified-since',
          'if-range',
          'range',
          'referer',
          'origin',
        };
        headers.removeWhere((name, _) => !retained.contains(name));
      }
      if ((response.statusCode == 303 && method != 'HEAD') ||
          ((response.statusCode == 301 || response.statusCode == 302) && method == 'POST')) {
        method = 'GET';
        body = null;
        headers.removeWhere((name, _) => name.startsWith('content-'));
      }
      // QUERY retains its body for 301/302/307/308; defaults are not reapplied.
      uri = next;
    }
  }

  /// Stops authority promptly; uninterruptible native TLS cleanup stays retained.
  @override
  Future<void> stop() => _stop ??= _stopSession();

  Future<void> _stopSession() {
    _stopped = true;
    _idle?.cancel();
    final active = _active.toList();
    for (final work in active) {
      work.abort(PluginHttpErrorCode.stopped);
    }
    // Stop the native client too; retain its reference while physical work drains.
    _client?.close(force: true);
    _closeClient();
    return Future.value();
  }

  void _closeClient() {
    if (_active.isNotEmpty) return;
    _client?.close(force: true);
    _client = null;
    _idle?.cancel();
    _idle = null;
    if (_stopped) _owner._sessionSettled(this);
  }
}

List<int>? _encodeBody(PluginHttpRequest input) => switch (input.bodyKind) {
  null => null,
  'text' => utf8.encode(input.body! as String),
  'json' => utf8.encode(jsonEncode(input.body)),
  'form' => utf8.encode(
    (input.body! as List<List<String>>)
        .map(
          (field) => '${Uri.encodeQueryComponent(field[0])}=${Uri.encodeQueryComponent(field[1])}',
        )
        .join('&'),
  ),
  _ => throw const PluginNetworkException(PluginHttpErrorCode.invalidRequest),
};

Map<String, String> _globalHeaders(Map<String, String> input) {
  final headers = _checkedHeaders(input);
  if (headers.keys.any(
    (name) =>
        name == 'authorization' ||
        name == 'cookie' ||
        name == 'cache-control' ||
        name == 'pragma' ||
        name.startsWith('if-'),
  )) {
    throw ArgumentError('Global plugin defaults cannot carry credentials or cache state');
  }
  return headers;
}

Map<String, String> _checkedHeaders(Map<String, String> input) {
  final output = <String, String>{};
  const protected = {
    'host',
    'content-length',
    'connection',
    'keep-alive',
    'transfer-encoding',
    'te',
    'trailer',
    'upgrade',
    'expect',
    'proxy-authorization',
    'proxy-connection',
    'proxy-authenticate',
  };
  for (final entry in input.entries) {
    final name = entry.key.toLowerCase();
    if (!_headerToken.hasMatch(name) ||
        protected.contains(name) ||
        name.startsWith('proxy-') ||
        entry.value.codeUnits.any(
          (unit) => (unit < 32 && unit != 9) || unit == 127 || unit > 255,
        )) {
      throw const PluginNetworkException(PluginHttpErrorCode.invalidHeaders);
    }
    output[name] = entry.value;
  }
  _requireHeaderBudget(output);
  return Map.unmodifiable(output);
}

void _requireHeaderBudget(Map<String, String> headers) {
  var total = 0;
  for (final entry in headers.entries) {
    total +=
        PluginHostBridgeProtocol.utf8Bytes(entry.key) +
        PluginHostBridgeProtocol.utf8Bytes(entry.value) +
        4;
    if (total > PluginHttpLimits.headerBytes) {
      throw const PluginNetworkException(PluginHttpErrorCode.invalidHeaders);
    }
  }
}

void _requireOutgoingHeaderBudget(HttpHeaders headers) {
  var total = 0;
  // Include the host-owned Host, framing and connection headers, not just input.
  headers.forEach((name, values) {
    for (final value in values) {
      total +=
          PluginHostBridgeProtocol.utf8Bytes(name) + PluginHostBridgeProtocol.utf8Bytes(value) + 4;
      if (total > PluginHttpLimits.headerBytes) {
        throw const PluginNetworkException(PluginHttpErrorCode.invalidHeaders);
      }
    }
  });
}

Map<String, List<String>> _responseHeaders(HttpClientResponse response) {
  var total = 0;
  final headers = <String, List<String>>{};
  response.headers.forEach((name, values) {
    for (final value in values) {
      total +=
          PluginHostBridgeProtocol.utf8Bytes(name) + PluginHostBridgeProtocol.utf8Bytes(value) + 4;
      if (total > PluginHttpLimits.headerBytes) {
        throw const PluginNetworkException(PluginHttpErrorCode.responseTooLarge);
      }
    }
    headers[name] = List.unmodifiable(values);
  });
  return headers;
}

Future<Uint8List?> _readBody(
  HttpClientResponse response,
  _RequestWork work, {
  required bool keep,
}) async {
  if (response.contentLength > PluginHttpLimits.bodyBytes) {
    throw const PluginNetworkException(PluginHttpErrorCode.responseTooLarge);
  }
  final sink = _BoundedBodySink(keep);
  final encodings = response.headers['content-encoding'];
  if (encodings != null && encodings.length != 1) {
    throw const PluginNetworkException(PluginHttpErrorCode.decodeFailed);
  }
  final encoding = encodings?.single.toLowerCase();
  final decoder = switch (encoding) {
    null || '' || 'identity' => null,
    'gzip' => gzip.decoder.startChunkedConversion(sink),
    'deflate' => ZLibDecoder().startChunkedConversion(sink),
    _ => throw const PluginNetworkException(PluginHttpErrorCode.decodeFailed),
  };
  var wire = 0;
  final done = Completer<void>();
  Object? streamFailure;
  var decoderClosed = false;
  void closeDecoder() {
    if (decoder != null && !decoderClosed) {
      decoderClosed = true;
      decoder.close();
    }
  }

  void fail(Object error, StackTrace stack) {
    if (!done.isCompleted) {
      streamFailure = error;
      done.completeError(error, stack);
    }
  }

  final subscription = response.listen(
    (chunk) {
      try {
        work.check();
        wire += chunk.length;
        if (wire > PluginHttpLimits.bodyBytes) {
          throw const PluginNetworkException(PluginHttpErrorCode.responseTooLarge);
        }
        if (decoder == null) {
          sink.add(chunk);
        } else {
          // Bound each inflater input before it can allocate its output batch.
          for (var start = 0; start < chunk.length; start += 1024) {
            final end = start + 1024 < chunk.length ? start + 1024 : chunk.length;
            decoder.addSlice(chunk, start, end, false);
          }
        }
      } on Object catch (error, stack) {
        fail(error, stack);
      }
    },
    onError: fail,
    onDone: () {
      try {
        closeDecoder();
        if (!done.isCompleted) done.complete();
      } on Object catch (error, stack) {
        fail(error, stack);
      }
    },
  );
  work.cancelBody = () async {
    try {
      await subscription.cancel();
    } on Object catch (error, stack) {
      fail(error, stack);
      return;
    }
    fail(PluginNetworkException(work.failure!), StackTrace.current);
  };
  if (work.failure != null) unawaited(work.cancelBody!());
  try {
    await done.future;
  } finally {
    try {
      await subscription.cancel();
    } on Object {
      if (streamFailure == null) {
        rethrow;
      }
    } finally {
      work.cancelBody = null;
      try {
        closeDecoder();
      } on Object {
        // Preserve the observed read/budget/cancellation failure over cleanup.
        if (streamFailure == null) {
          rethrow;
        }
      }
    }
  }
  return sink.bytes?.takeBytes();
}

final class _BoundedBodySink extends ByteConversionSink {
  _BoundedBodySink(bool keep) : bytes = keep ? BytesBuilder(copy: false) : null;

  final BytesBuilder? bytes;
  int count = 0;

  @override
  void add(List<int> chunk) {
    count += chunk.length;
    if (count > PluginHttpLimits.bodyBytes) {
      throw const PluginNetworkException(PluginHttpErrorCode.responseTooLarge);
    }
    bytes?.add(chunk);
  }

  @override
  void close() {}
}

final class _RequestWork {
  _RequestWork(this.destination);

  Uri destination;
  bool proxyAuthenticationRetried = false;
  ConnectionTask<Socket>? task;
  Socket? socket;
  HttpClientRequest? request;
  Future<void> Function()? cancelBody;
  PluginHttpErrorCode? failure;
  final aborted = Completer<PluginHttpErrorCode>();
  Future<PluginHttpOutcome>? physical;

  void check() {
    if (failure != null) throw PluginNetworkException(failure!);
  }

  void abort(PluginHttpErrorCode code) {
    if (failure != null) return;
    failure = code;
    aborted.complete(code);
    task?.cancel();
    request?.abort(PluginNetworkException(code));
    socket?.destroy();
    final cancel = cancelBody;
    if (cancel != null) unawaited(cancel());
  }
}
