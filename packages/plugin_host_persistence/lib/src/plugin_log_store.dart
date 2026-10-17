import 'dart:async';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_runtime/plugin_runtime.dart' show PluginHostLog;

/// A bounded redacted diagnostic entry with host-owned correlation.
final class PluginLogEntry {
  const PluginLogEntry._(
    this.pluginId,
    this.version,
    this.invocationId,
    this.level,
    this.message,
    this.details,
    this.time,
    this.callId,
    this._encodedBytes,
    this._sequence,
  );

  /// Host-bound plugin ID.
  final String pluginId;

  /// Inspected artifact version.
  final String version;

  /// Supervisor invocation ID.
  final String invocationId;

  /// Debug, info, warn, or error.
  final String level;

  /// Redacted diagnostic text.
  final String message;

  /// Redacted JSON-compatible details.
  final Object? details;

  /// Host timestamp.
  final DateTime time;

  /// Worker call identifier when this entry correlates with a host request.
  final int? callId;

  final int _encodedBytes;
  final int _sequence;
}

/// Plugin-local diagnostic entries and rejected-entry count.
final class PluginLogView {
  /// Creates an immutable host view.
  PluginLogView(List<PluginLogEntry> entries, this.droppedCount)
    : entries = List.unmodifiable(entries);

  /// Redacted entries.
  final List<PluginLogEntry> entries;

  /// Rejected best-effort entries since the last clear.
  final int droppedCount;
}

/// In-memory bounded per-plugin and global diagnostic journal.
final class PluginLogStore {
  final Map<String, List<PluginLogEntry>> _rings = {};
  final Map<String, int> _dropped = {};
  final Map<String, Set<String>> _secrets = {};
  final Map<String, int> _sizes = {};
  int _globalBytes = 0;
  int _nextSequence = 0;
  bool _disposed = false;
  final _events = StreamController<(String, PluginLogEntry)>.broadcast(sync: true);

  /// Observes only redacted admitted entries for one host installation.
  Stream<PluginLogEntry> watch(String id) =>
      _events.stream.where((entry) => entry.$1 == id).map((entry) => entry.$2);

  /// Retains snapshot secrets until drained retirement or host disposal.
  ///
  /// An admitted old session can still log after a clear or settings update.
  /// Keeping its redaction vocabulary prevents that session exposing a secret.
  void retainSecrets(String id, List<String> secrets) {
    if (_disposed) return;
    (_secrets[id] ??= <String>{}).addAll(secrets.where((s) => s.isNotEmpty));
  }

  String _redact(String id, String value) {
    var redacted = value;
    for (final secret in _secrets[id] ?? const <String>{}) {
      redacted = redacted.replaceAll(secret, '[REDACTED]');
    }
    return redacted;
  }

  Object? _redactDetails(String id, Object? value) => switch (value) {
    final String v => _redact(id, v),
    final List<Object?> v => List<Object?>.unmodifiable(v.map((item) => _redactDetails(id, item))),
    final Map<Object?, Object?> v => Map<String, Object?>.unmodifiable(
      v.map((key, item) => MapEntry(_redact(id, key! as String), _redactDetails(id, item))),
    ),
    _ => value,
  };

  /// Redacts an admitted log and enforces the final host-metadata entry budget.
  bool add(
    String id,
    String pluginId,
    String version,
    String invocationId,
    PluginHostLog log, {
    int? callId,
  }) {
    if (_disposed) return false;
    try {
      final safeMessage = _redact(id, log.message);
      final safeDetails = _redactDetails(id, log.details);
      final now = DateTime.now();
      final size =
          const BoundedJsonCodec(
            maxBytes: 8192,
            hardMaxBytes: PluginProtocolLimits.maxInputBytes,
          ).serializedBytes({
            'pluginId': pluginId,
            'version': version,
            'invocationId': invocationId,
            'callId': callId,
            'time': now.toIso8601String(),
            'level': log.level.id,
            'message': safeMessage,
            'details': safeDetails,
          });
      final entry = PluginLogEntry._(
        pluginId,
        version,
        invocationId,
        log.level.id,
        safeMessage,
        safeDetails,
        now,
        callId,
        size,
        ++_nextSequence,
      );
      final ring = _rings.putIfAbsent(id, () => [])..add(entry);
      _sizes[id] = (_sizes[id] ?? 0) + size;
      _globalBytes += size;
      while (ring.length > 256 || (_sizes[id] ?? 0) > 1024 * 1024) {
        _evict(id);
      }
      while (_globalBytes > 8 * 1024 * 1024) {
        String? oldest;
        for (final item in _rings.entries) {
          if (item.value.isNotEmpty &&
              (oldest == null || item.value.first._sequence < _rings[oldest]!.first._sequence)) {
            oldest = item.key;
          }
        }
        if (oldest == null) break;
        _evict(oldest);
      }
      _events.add((id, entry));
      return true;
    } on PluginProtocolException {
      drop(id, 1);
      return false;
    }
  }

  /// Records rejected plugin entries without retaining payload bytes.
  void drop(String id, int count) {
    if (_disposed) return;
    _dropped[id] = (_dropped[id] ?? 0) + count;
  }

  void _evict(String id) {
    final entry = _rings[id]!.removeAt(0);
    _sizes[id] = _sizes[id]! - entry._encodedBytes;
    _globalBytes -= entry._encodedBytes;
  }

  /// Returns redacted entries filtered by optional severity.
  PluginLogView read(String id, {String? level}) => PluginLogView([
    for (final entry in _rings[id] ?? const <PluginLogEntry>[])
      if (level == null || entry.level == level) entry,
  ], _dropped[id] ?? 0);

  /// Clears entries and dropped count for one installation.
  void clear(String id) {
    _globalBytes -= _sizes.remove(id) ?? 0;
    _rings.remove(id);
    _dropped.remove(id);
  }

  /// Releases all diagnostic state after this installation's sessions drain.
  ///
  /// Unlike [clear], this forgets plaintext redaction vocabulary. The host must
  /// revoke admission and settle all old sessions before calling it.
  void retire(String id) {
    clear(id);
    _secrets.remove(id);
  }

  /// Permanently stops writes and discards the in-memory journal on shutdown.
  void dispose() {
    _disposed = true;
    unawaited(_events.close());
    _rings.clear();
    _sizes.clear();
    _dropped.clear();
    _secrets.clear();
    _globalBytes = 0;
  }
}
