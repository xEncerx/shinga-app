import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test(
    'available non-TLS connection cancellation closes the peer and cannot resume late',
    () async {
      expect(await runAvailableConnectCancellationScenario(), {
        'logical': 'http.cancelled',
        'cancelledTasks': 1,
        'taskSettled': true,
        'peerBytes': 0,
        'siblingStatus': 200,
        'siblingRequests': 1,
        'physicalBeforeCancel': 2,
        'physicalAfterCancelledSettlement': 1,
        'physicalAfterSibling': 0,
      });
    },
  );
  test(
    'actual partial upload cancellation closes the peer and leaves a sibling intact',
    () async {
      expect(
        await runUploadCancellationScenario(),
        {
          'logical': 'http.cancelled',
          'writeGatePending': true,
          'partialBodyReceived': true,
          'socketDestroyed': true,
          'writerSettled': true,
          'noLateProgress': true,
          'peerClosed': true,
          'truncated': true,
          'commits': 0,
          'requests': 2,
          'siblingStatus': 200,
          'physicalBeforeCancel': 2,
          'physicalAfterCancelledSettlement': 1,
          'physicalAfterSibling': 0,
        },
      );
    },
  );
}

/// Holds a checked real TCP handoff until its available cancellation handle fires.
Future<Map<String, Object?>> runAvailableConnectCancellationScenario() async {
  final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final peers = <Socket>[];
  final peerClosed = Completer<void>();
  var peerBytes = 0;
  raw.listen((peer) {
    peers.add(peer);
    peer.listen(
      (bytes) => peerBytes += bytes.length,
      onDone: () {
        if (!peerClosed.isCompleted) peerClosed.complete();
      },
    );
  });
  final siblingEntered = Completer<void>();
  final siblingRelease = Completer<void>();
  var requests = 0;
  server.listen((request) async {
    requests++;
    siblingEntered.complete();
    await siblingRelease.future;
    request.response.write('sibling');
    await request.response.close();
  });
  final connected = Completer<void>();
  final releaseHandoff = Completer<void>();
  final handoff = Completer<Socket>();
  var taskSettled = false;
  final observedSettlement = handoff.future.then<void>(
    (_) => taskSettled = true,
    onError: (Object error, StackTrace stack) {
      taskSettled = true;
    },
  );
  Socket? heldSocket;
  var connects = 0;
  var cancelledTasks = 0;
  final service = PluginNetworkService(
    resolver: (_) async => [InternetAddress('8.8.8.8')],
    connector: (_, _) async {
      if (++connects != 1) {
        return await Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      }
      final task = await Socket.startConnect(InternetAddress.loopbackIPv4, raw.port);
      unawaited(
        task.socket.then<void>(
          (socket) async {
            heldSocket = socket;
            connected.complete();
            await releaseHandoff.future;
            if (!handoff.isCompleted) handoff.complete(socket);
          },
          onError: (Object error, StackTrace stack) {
            if (!handoff.isCompleted) handoff.completeError(error, stack);
          },
        ),
      );
      return ConnectionTask.fromSocket(handoff.future, () {
        if (cancelledTasks != 0) return;
        cancelledTasks++;
        task.cancel();
        heldSocket?.destroy();
        if (!handoff.isCompleted) {
          handoff.completeError(const SocketException('Checked handoff cancelled'));
        }
      });
    },
  );
  final session = _session(service);
  final cancellation = PluginCancellationController();
  try {
    final pending = session.execute(_command(), cancellation.token);
    await connected.future.timeout(const Duration(seconds: 5));
    final sibling = session.execute(_command(), null);
    await siblingEntered.future.timeout(const Duration(seconds: 5));
    final before = service.outstandingRequests;
    cancellation.cancel();
    final outcome = await pending;
    await observedSettlement;
    await peerClosed.future.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    final afterCancelled = service.outstandingRequests;
    releaseHandoff.complete();
    siblingRelease.complete();
    final siblingResult = await sibling;
    final logical = _code(outcome);
    final status = siblingResult is PluginHttpSuccess ? siblingResult.status : null;
    final afterSibling = service.outstandingRequests;
    if (logical != 'http.cancelled' ||
        cancelledTasks != 1 ||
        !taskSettled ||
        peerBytes != 0 ||
        status != 200 ||
        requests != 1 ||
        before != 2 ||
        afterCancelled != 1 ||
        afterSibling != 0) {
      throw StateError('Available checked connection cancellation violated ownership');
    }
    return {
      'logical': logical,
      'cancelledTasks': cancelledTasks,
      'taskSettled': taskSettled,
      'peerBytes': peerBytes,
      'siblingStatus': status,
      'siblingRequests': requests,
      'physicalBeforeCancel': before,
      'physicalAfterCancelledSettlement': afterCancelled,
      'physicalAfterSibling': afterSibling,
    };
  } finally {
    if (!releaseHandoff.isCompleted) releaseHandoff.complete();
    if (!siblingRelease.isCompleted) siblingRelease.complete();
    await service.dispose();
    for (final peer in peers) {
      peer.destroy();
    }
    await raw.close();
    await server.close(force: true);
    await service.deferredCleanup;
  }
}

/// Proves partial real HTTP upload cancellation without a test-runner lifecycle.
///
/// A local socket gate keeps the bounded upload unfinished regardless of platform
/// TCP buffering; the real HTTP peer separately confirms partial body receipt.
Future<Map<String, Object?>> runUploadCancellationScenario() async {
  const bodyLength = 240 * 1024 + 29;
  const deadline = Duration(seconds: 5);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final uploadEntered = Completer<void>();
  final uploadEnded = Completer<void>();
  final siblingEntered = Completer<void>();
  final siblingRelease = Completer<void>();
  StreamSubscription<List<int>>? bodySubscription;
  Future<void>? siblingHandler;
  Object? serverError;
  Object? uploadError;
  Object? siblingError;
  var declaredBodyLength = 0;
  var received = 0;
  var commits = 0;
  var requests = 0;
  final serverSubscription = server.listen(
    (request) {
      requests++;
      if (request.uri.path == '/upload') {
        declaredBodyLength = request.contentLength;
        bodySubscription = request.listen(
          (bytes) {
            received += bytes.length;
            if (!uploadEntered.isCompleted) uploadEntered.complete();
          },
          onError: (Object error, StackTrace stack) => uploadError = error,
          onDone: () {
            if (received == declaredBodyLength) commits++;
            uploadEnded.complete();
          },
        );
      } else {
        siblingEntered.complete();
        siblingHandler = () async {
          try {
            await siblingRelease.future;
            request.response.write('sibling');
            await request.response.close();
          } on Object catch (error) {
            siblingError = error;
          }
        }();
      }
    },
    onError: (Object error, StackTrace stack) => serverError = error,
  );
  _UploadWriteGateSocket? uploadSocket;
  final socketReady = Completer<_UploadWriteGateSocket>();
  var connects = 0;
  final service = PluginNetworkService(
    resolver: (_) async => [InternetAddress('8.8.8.8')],
    connector: (_, _) async {
      final task = await Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      if (++connects != 1) return task;
      return ConnectionTask.fromSocket(
        task.socket.then<Socket>((socket) {
          final gated = uploadSocket = _UploadWriteGateSocket(socket);
          socketReady.complete(gated);
          return gated;
        }),
        task.cancel,
      );
    },
  );
  final session = _session(service);
  final cancellation = PluginCancellationController();
  try {
    final pending = session.execute(_command(upload: true), cancellation.token);
    final socket = await socketReady.future.timeout(deadline);
    await socket.gateEntered.timeout(deadline);
    await uploadEntered.future.timeout(deadline);
    final sibling = session.execute(_command(), null);
    await siblingEntered.future.timeout(deadline);
    final gatePending = socket.isGatePending;
    final partialBody =
        declaredBodyLength == bodyLength && received > 0 && received < declaredBodyLength;
    if (!gatePending || !partialBody) {
      throw StateError('Fixture did not suspend a real partial HTTP upload');
    }
    final forwardedBeforeCancel = socket.forwardedBytes;
    final before = service.outstandingRequests;
    cancellation.cancel();
    final outcome = await pending.timeout(deadline);
    await socket.writerSettled.timeout(deadline);
    await uploadEnded.future.timeout(deadline);
    final receivedAtEof = received;
    // The logical result races physical cleanup. Wait for the actual ownership
    // transition, not an elapsed-time assumption, while keeping the sibling held.
    await (() async {
      while (service.outstandingRequests > 1) {
        await Future<void>.delayed(Duration.zero);
      }
    })().timeout(deadline);
    final afterCancelled = service.outstandingRequests;
    siblingRelease.complete();
    final siblingResult = await sibling.timeout(deadline);
    await siblingHandler;
    final logical = _code(outcome);
    final status = siblingResult is PluginHttpSuccess ? siblingResult.status : null;
    final afterSibling = service.outstandingRequests;
    final truncated = received > 0 && received < declaredBodyLength;
    final noLateProgress =
        socket.forwardedBytes == forwardedBeforeCancel && received == receivedAtEof;
    final transportEof = uploadError is HttpException && uploadEnded.isCompleted;
    if (logical != 'http.cancelled' ||
        !socket.isDestroyed ||
        !socket.isWriterSettled ||
        !noLateProgress ||
        !transportEof ||
        !truncated ||
        commits != 0 ||
        requests != 2 ||
        status != 200 ||
        serverError != null ||
        siblingError != null ||
        before != 2 ||
        afterCancelled != 1 ||
        afterSibling != 0) {
      throw StateError(
        'Partial upload cancellation violated transport ownership: '
        'logical=$logical, received=$received/$declaredBodyLength, '
        'uploadError=$uploadError, serverError=$serverError, siblingError=$siblingError, '
        'physical=$before->$afterCancelled->$afterSibling',
      );
    }
    return {
      'logical': logical,
      'writeGatePending': gatePending,
      'partialBodyReceived': partialBody,
      'socketDestroyed': socket.isDestroyed,
      'writerSettled': socket.isWriterSettled,
      'noLateProgress': noLateProgress,
      'peerClosed': uploadEnded.isCompleted,
      'truncated': truncated,
      'commits': commits,
      'requests': requests,
      'siblingStatus': status,
      'physicalBeforeCancel': before,
      'physicalAfterCancelledSettlement': afterCancelled,
      'physicalAfterSibling': afterSibling,
    };
  } finally {
    if (!siblingRelease.isCompleted) siblingRelease.complete();
    await service.dispose();
    uploadSocket?.destroy();
    if (uploadSocket?.hasWriter == true) await uploadSocket!.writerSettled;
    await bodySubscription?.cancel();
    await server.close(force: true);
    await serverSubscription.cancel();
    await siblingHandler;
    await service.deferredCleanup;
  }
}

PluginNetworkSession _session(PluginNetworkService service) {
  final hosts = [NetworkHostPattern.tryParse('api.example.com')!];
  return service.bindInstallation('b' * 32, requestedHosts: hosts, grantedHosts: hosts);
}

PluginHttpCommand _command({bool upload = false}) => PluginHttpCommand.fromNative({
  'method': upload ? 'POST' : 'GET',
  'url': 'http://api.example.com/${upload ? 'upload' : 'sibling'}',
  'responseKind': 'text',
  'followRedirects': true,
  'query': <Object?>[],
  'defaults': <String, String>{},
  'headers': <String, String>{},
  'timeoutMicros': null,
  'body': upload
      ? {
          'kind': 'form',
          'value': [
            for (var index = 0; index < 5; index++) ['part', 'x' * (48 * 1024)],
          ],
        }
      : null,
});
String _code(PluginHttpOutcome outcome) =>
    outcome is PluginHttpFailure ? outcome.error.id : 'success';

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}

// Gate only the asynchronous upload writer; all input and other public socket
// operations still belong to the real TCP socket. No HTTP outcomes are simulated.
final class _UploadWriteGateSocket extends StreamView<Uint8List> implements Socket {
  _UploadWriteGateSocket(this._socket) : super(_socket);

  final Socket _socket;
  final _entered = Completer<void>();
  final _release = Completer<void>();
  final _settled = Completer<void>();
  bool _destroyed = false;
  bool _hasWriter = false;
  int _forwardedBytes = 0;

  Future<void> get gateEntered => _entered.future;
  Future<void> get writerSettled => _settled.future;
  bool get hasWriter => _hasWriter;
  bool get isDestroyed => _destroyed;
  bool get isWriterSettled => _settled.isCompleted;
  bool get isGatePending => _entered.isCompleted && !_release.isCompleted && !_settled.isCompleted;
  int get forwardedBytes => _forwardedBytes;

  @override
  Future<dynamic> addStream(Stream<List<int>> stream) async {
    final drained = Completer<void>();
    var started = false;
    Stream<List<int>> prefix() async* {
      started = true;
      // This is a fixture prefix size, not an OS capacity assumption. The server
      // independently verifies that it contains headers and some (not all) body.
      var remaining = 1024;
      try {
        await for (final bytes in stream) {
          if (_destroyed) return;
          final length = bytes.length < remaining ? bytes.length : remaining;
          final chunk = length == bytes.length
              ? bytes
              : bytes is Uint8List
              ? Uint8List.sublistView(bytes, 0, length)
              : bytes.sublist(0, length);
          _forwardedBytes += length;
          yield chunk;
          remaining -= length;
          if (remaining == 0) {
            _entered.complete();
            await _release.future;
            // Release only accompanies destruction. Never forward the retained
            // remainder, even if cancellation resumes this generator late.
            return;
          }
        }
      } finally {
        drained.complete();
      }
    }

    _hasWriter = true;
    try {
      return await _socket.addStream(prefix());
    } finally {
      if (started) await drained.future;
      if (!_settled.isCompleted) _settled.complete();
    }
  }

  @override
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    _socket.destroy();
    if (!_release.isCompleted) _release.complete();
  }

  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  void add(List<int> bytes) => _socket.add(bytes);
  @override
  void addError(Object error, [StackTrace? stackTrace]) => _socket.addError(error, stackTrace);
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  Future<dynamic> flush() => _socket.flush();
  @override
  Future<dynamic> close() => _socket.close();
  @override
  Future<dynamic> get done => _socket.done;
  @override
  InternetAddress get address => _socket.address;
  @override
  int get port => _socket.port;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get remotePort => _socket.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) => _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
