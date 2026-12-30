import 'package:flutter/foundation.dart';

/// A missing count means no ready engine. A partial build can have both rules and failures.
typedef FilterStatus = ({int? rules, bool failed, bool clearing});

/// Live engine state and user-initiated maintenance, shared with the reader.
abstract interface class AdBlockerControl {
  /// Only loaded engine rules are counted, never the number of saved sources.
  ValueListenable<FilterStatus> get status;

  /// Rebuilds the latest persisted subscriptions after an engine or fetch failure.
  Future<void> retry();

  /// Returns true only after successful invalidation of the cache.
  Future<bool> clearCache();
}
