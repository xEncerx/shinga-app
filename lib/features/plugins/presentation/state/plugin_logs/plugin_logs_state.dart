part of 'plugin_logs_controller.dart';

/// A bounded store snapshot and its current presentation filters.
sealed class PluginLogsState extends Equatable {
  const PluginLogsState({
    this.view,
    this.failed = false,
    this.query = '',
    this.levels = const {},
    this.newestFirst = true,
    this.export = const PluginLogExport$Idle(),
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

  /// Lifecycle of the independently captured export.
  final PluginLogExportState export;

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
    PluginLogExportState? export,
  }) => PluginLogsSnapshot(
    view: view ?? this.view,
    failed: failed ?? this.failed,
    query: query ?? this.query,
    levels: levels ?? this.levels,
    newestFirst: newestFirst ?? this.newestFirst,
    export: export ?? this.export,
  );

  @override
  List<Object?> get props => [view, failed, query, levels, newestFirst, export];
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
    super.export,
  });
}

/// Mutually exclusive export phases.
sealed class PluginLogExportState extends Equatable {
  const PluginLogExportState();

  @override
  List<Object?> get props => [];
}

/// No export is in flight.
final class PluginLogExport$Idle extends PluginLogExportState {
  /// Creates an idle phase.
  const PluginLogExport$Idle();
}

/// The captured report is being encoded or saved.
final class PluginLogExport$Pending extends PluginLogExportState {
  /// Creates a pending phase.
  const PluginLogExport$Pending();
}

/// Export failed and was reported.
final class PluginLogExport$Failure extends PluginLogExportState {
  /// Creates a failure phase.
  const PluginLogExport$Failure();
}
