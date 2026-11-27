part of 'plugin_logs_controller.dart';

/// A bounded store snapshot and its current presentation filters.
sealed class PluginLogsState extends Equatable {
  const PluginLogsState({
    this.view,
    this.failed = false,
    this.query = '',
    this.levels = const {},
    this.newestFirst = true,
  });

  /// Current authoritative snapshot.
  final PluginLogView? view;

  /// Whether the installation could not be read.
  final bool failed;

  /// Case-insensitive search query.
  final String query;

  /// Selected severity levels; empty means all.
  final Set<String> levels;

  /// Whether admission order is reversed.
  final bool newestFirst;

  /// Entries in display order, before filtering.
  List<PluginLogEntry> get ordered {
    final entries = view?.entries ?? const <PluginLogEntry>[];
    return newestFirst ? entries.reversed.toList() : entries;
  }

  /// Entries matching both the selected levels and search.
  List<PluginLogEntry> get filtered {
    final needle = query.trim().toLowerCase();
    return ordered
        .where(
          (entry) =>
              (levels.isEmpty || levels.contains(entry.level)) &&
              (needle.isEmpty ||
                  entry.message.toLowerCase().contains(needle) ||
                  jsonEncode(entry.details).toLowerCase().contains(needle)),
        )
        .toList();
  }

  /// Returns an updated immutable state.
  PluginLogsState copyWith({
    PluginLogView? view,
    bool? failed,
    String? query,
    Set<String>? levels,
    bool? newestFirst,
  }) => PluginLogsSnapshot(
    view: view ?? this.view,
    failed: failed ?? this.failed,
    query: query ?? this.query,
    levels: levels ?? this.levels,
    newestFirst: newestFirst ?? this.newestFirst,
  );

  @override
  List<Object?> get props => [view, failed, query, levels, newestFirst];
}

/// Current screen projection and its filters.
final class PluginLogsSnapshot extends PluginLogsState {
  /// Creates a snapshot projection.
  const PluginLogsSnapshot({
    super.view,
    super.failed,
    super.query,
    super.levels,
    super.newestFirst,
  });
}
