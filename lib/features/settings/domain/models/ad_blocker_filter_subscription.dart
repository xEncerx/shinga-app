import 'package:freezed_annotation/freezed_annotation.dart';

part 'ad_blocker_filter_subscription.freezed.dart';

/// A remote filter list subscribed to by the ad blocker.
@freezed
abstract class AdBlockerFilterSubscription with _$AdBlockerFilterSubscription {
  /// Creates an ad blocker filter subscription for [url].
  const factory AdBlockerFilterSubscription({required String url}) = _AdBlockerFilterSubscription;
}
