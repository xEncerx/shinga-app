part of 'sync_controller.dart';

/// Dashboard status is about this host, not global convergence.
enum SyncStatus {
  /// Disabled by explicit preference.
  off,

  /// This is the only group member.
  waiting,

  /// Other members exist but none is connected.
  absent,

  /// No usable link.
  offline,

  /// Sharing changes or awaiting confirmation.
  exchanging,

  /// Current exchanges with all connected devices are confirmed.
  synchronized,

  /// At least one working connection alongside independent issues.
  partial,

  /// A storage or protocol failure needs attention.
  blocked,
}

/// Owner of the serialized session command, for local progress feedback.
enum SyncOperation {
  /// Initial secure storage read.
  opening,

  /// Creating a disabled group.
  creating,

  /// Turning on automatic exchange.
  enabling,

  /// Pausing automatic exchange.
  disabling,

  /// Local cover edit, independent of session recovery.
  repairing,

  /// Reconciling an existing session.
  retrying,

  /// Generating an invitation.
  inviting,

  /// Other exclusive changes.
  updating,
}

/// Immutable public projection. No private credentials or invitation text.
final class SyncState extends Equatable {
  const SyncState._({
    this.operation,
    this.blocked = false,
    this.canRecover = false,
    this.problem,
    this.member,
    this.enabled = false,
    this.joining = false,
    this.online = false,
    this.discoveryFailed = false,
    this.expires,
    this.lastPass,
    this.devices = const [],
    this.nearby = const [],
    this.requests = const [],
    this.progress = false,
    this.conflicts = 0,
    this.issues = const [],
    this.issueCount = 0,
    this.issueOffset = 0,
  });

  /// Exclusive operation in progress.
  final SyncOperation? operation;

  /// A user command owns the session.
  bool get busy => operation != null;

  /// The host must reopen before any further changes.
  final bool blocked;

  /// A controlled local reset is available only for lost authority.
  final bool canRecover;

  /// Current safe recovery category.
  final SyncProblem? problem;

  /// Current public member id.
  final String? member;

  /// Persistent preference, independent of reachability.
  final bool enabled;

  /// A signed application is outstanding.
  final bool joining;

  /// Available LAN interface, not proof of a peer.
  final bool online;

  /// Multicast is unavailable independently of verified links.
  final bool discoveryFailed;

  /// Active invitation deadline, not its secret.
  final DateTime? expires;

  /// Last successful bilateral exchange, independent of live state.
  final DateTime? lastPass;

  /// Published active membership.
  final List<SyncDevice> devices;

  /// Ephemeral nearby choices.
  final List<NearbyDevice> nearby;

  /// Current signed enrollment requests.
  final List<JoinRequest> requests;

  /// At least one authenticated peer has not finished its pass.
  final bool progress;

  /// Number of unresolved source groups.
  final int conflicts;

  /// Current published damage only.
  final List<LibraryIssue> issues;

  /// Number of affected choices including those beyond the current prefix.
  final int issueCount;

  /// First position of the current bounded issue page.
  final int issueOffset;

  /// Failed peers remain visible even if other members are connected.
  Iterable<SyncDevice> get failedPeers => devices.where((row) => row.problem != null);

  /// The current name is keyed by identity, not display text.
  String? get name => devices.where((d) => d.id == member).firstOrNull?.name;

  /// Whether the dashboard needs separate recovery beyond its offline status.
  bool get showAlert =>
      problem != null &&
      !(member != null && problem == SyncProblem.offline && status == SyncStatus.offline);

  /// Membership totals never include this device.
  int get remoteCount => devices.where((row) => row.id != member).length;

  /// Authenticated remote connections only.
  int get onlineCount => devices.where((row) => row.connected && row.id != member).length;

  /// Local status without claiming that every replica has converged.
  SyncStatus get status {
    if (blocked || problem == SyncProblem.full || problem == SyncProblem.storage) {
      return SyncStatus.blocked;
    }
    if (!enabled) return SyncStatus.off;
    if (remoteCount == 0) return SyncStatus.waiting;
    final attention = problem != null && problem != SyncProblem.offline || failedPeers.isNotEmpty;
    if (onlineCount == 0) {
      if (attention) return SyncStatus.blocked;
      return online ? SyncStatus.absent : SyncStatus.offline;
    }
    if (progress || operation == SyncOperation.retrying) return SyncStatus.exchanging;
    if (attention || issueCount > 0 || onlineCount < remoteCount) return SyncStatus.partial;
    return SyncStatus.synchronized;
  }

  @override
  List<Object?> get props => [
    operation,
    blocked,
    canRecover,
    problem,
    member,
    enabled,
    joining,
    online,
    discoveryFailed,
    expires,
    lastPass,
    devices,
    nearby,
    requests,
    progress,
    conflicts,
    issues,
    issueCount,
    issueOffset,
  ];
}
