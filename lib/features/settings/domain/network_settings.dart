/// Routing mode for app-owned HTTP clients.
enum NetworkProxyMode {
  /// Connect without a proxy.
  direct,

  /// Use the current platform configuration.
  system,

  /// Use a user-supplied HTTP proxy.
  custom,
}

/// A cancellable network connectivity check.
abstract interface class NetworkCheck {
  /// Completes with whether the HTTPS check succeeded.
  Future<bool> get result;

  /// Cancels the owned request and closes its client.
  void cancel();
}

/// Applied network settings and draft-check operations.
abstract interface class NetworkSettings {
  /// Currently committed routing mode.
  NetworkProxyMode get mode;

  /// Last committed custom URL, including any user-entered credentials.
  String get customUrl;

  /// Refreshes the current system routing snapshot.
  Future<void> refreshSystem();

  /// Persists and applies the selected routing policy.
  Future<void> apply(NetworkProxyMode mode, String customUrl);

  /// Starts an independently cancellable check of a draft policy.
  NetworkCheck check(NetworkProxyMode mode, String customUrl);

  /// Rejects an unsupported or malformed custom proxy URL.
  void validateCustom(String customUrl);
}
