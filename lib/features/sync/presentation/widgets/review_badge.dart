import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// One source-group count across both navigation shapes and settings rows.
class ReviewBadge extends StatelessWidget {
  /// Wraps a row icon without changing its layout or hit target.
  const ReviewBadge({required this.child, super.key});

  /// Icon receiving a top-end badge.
  final Widget child;
  static int _count(BuildContext context) =>
      context.select<SyncCubit?, int>((owner) => owner?.state.conflicts ?? 0);

  /// Keeps navigation semantics on the single selectable parent.
  static SaNavigationItem settings(BuildContext context, Translations t) {
    final count = _count(context);
    final label = t.settings.sectionName;
    return SaNavigationItem(
      icon: const SaIconSource.huge(HugeIconsStrokeRounded.settings02),
      label: label,
      semanticsLabel: count == 0 ? label : '$label. ${t.sync.reviewCount(count: count)}',
      decorateIcon: count == 0 ? null : (icon) => Badge.count(count: count, child: icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _count(context);
    if (count == 0) return child;
    return Semantics(
      label: context.t.sync.reviewCount(count: count),
      excludeSemantics: true,
      child: Badge.count(count: count, child: child),
    );
  }
}
