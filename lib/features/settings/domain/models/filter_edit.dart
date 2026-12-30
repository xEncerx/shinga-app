import 'package:shinga/features/settings/domain/models/ad_blocker_filter_subscription.dart';

/// Corrections for a proposed remote subscription.
enum FilterProblem {
  /// Not a complete HTTP(S) URL.
  invalid,

  /// Another source resolves to the same URL.
  duplicate,
}

/// Parses a subscription URL only if its percent-encoded components are
/// valid UTF-8. Legacy subscriptions are not necessarily safe to decode.
Uri? parseFilterAddress(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !url.contains('%')) return uri;
  try {
    Uri.decodeFull(uri.toString());
    return uri;
  } on FormatException {
    return null;
  }
}

/// One mutation against an ordered subscription snapshot. Index disambiguates
/// duplicate URLs saved by earlier editors.
class FilterEdit {
  /// Omit the position when adding a subscription.
  const FilterEdit(this.sources, {this.position});

  /// Committed sources at the start of editing.
  final List<AdBlockerFilterSubscription> sources;

  /// Original position when replacing or removing a subscription.
  final int? position;

  /// Initial URL for the field, if any.
  String? get original => position == null ? null : sources[position!].url;

  /// Validates without changing the saved spelling of an accepted address.
  FilterProblem? validate(String text) {
    final url = text.trim();
    final uri = parseFilterAddress(url);
    if (uri == null ||
        uri.scheme != 'http' && uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.port < 1 ||
        uri.port > 65535 ||
        url.contains(_unsupported) ||
        uri.host.contains('%')) {
      return FilterProblem.invalid;
    }
    final address = uri.removeFragment();
    for (final (index, source) in sources.indexed) {
      if (position == index) continue;
      if (Uri.tryParse(source.url)?.removeFragment() == address) return FilterProblem.duplicate;
    }
    return null;
  }

  static final _unsupported = RegExp(r'[\s\\]|%(?![\da-fA-F]{2})');

  /// A null replacement removes the selected source.
  List<AdBlockerFilterSubscription> apply(String? text) {
    final next = List.of(sources);
    final index = position;
    if (text == null) {
      next.removeAt(index!);
    } else {
      final source = AdBlockerFilterSubscription(url: text.trim());
      if (index == null) {
        next.add(source);
      } else {
        next[index] = source;
      }
    }
    return next;
  }
}
