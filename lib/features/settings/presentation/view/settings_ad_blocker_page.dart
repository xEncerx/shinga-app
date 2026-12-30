import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/application/ad_blocker_control.dart';
import 'package:shinga/features/settings/domain/models/filter_edit.dart';
import 'package:shinga/features/settings/presentation/widgets/filter_editor.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// The reader's independent settings route shares its controls with Reading.
@RoutePage()
class SettingsAdBlockerPage extends StatelessWidget {
  /// Opens ad blocking directly from the embedded browser.
  const SettingsAdBlockerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final readerT = context.t.settings.reader;
    return SettingsContent(
      nested: true,
      title: readerT.title,
      sliver: AdblockService.supportedPlatforms.contains(defaultTargetPlatform)
          ? const SettingsPreferences(child: AdBlockerPreferences())
          : SliverToBoxAdapter(child: SaStateMessage.error(title: readerT.adBlocker.failed)),
    );
  }
}

/// Persisted toggle, engine status and individual subscription controls.
class AdBlockerPreferences extends StatelessWidget {
  /// Uses the application engine, not a local count of saved subscriptions.
  const AdBlockerPreferences({super.key});

  @override
  Widget build(BuildContext context) {
    final (enabled, toggling) = context.select<AppSettingsCubit, (bool, bool)>(
      (owner) => (
        owner.state.settings.isAdBlockerEnabled,
        owner.state.toggleWrite is AdBlockerWrite$Pending,
      ),
    );
    final control = context.deps.filters;
    return ValueListenableBuilder(
      valueListenable: control.status,
      builder: (context, status, _) => SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.s16,
              children: [
                MergeSemantics(
                  child: SaSwitchListTile(
                    tileColor: context.colors.surfaceContainer,
                    constraints: const BoxConstraints(minHeight: 76),
                    leading: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.userShield01),
                    ),
                    title: SaText(context.t.settings.reader.adBlocker.title),
                    subtitle: enabled ? _EngineSummary(status) : null,
                    value: enabled,
                    onChanged: toggling
                        ? null
                        : context.read<AppSettingsCubit>().changeAdBlockerStatus,
                  ),
                ),
                if (enabled && status.failed)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SaButton.text(
                      onPressed: status.clearing ? null : control.retry,
                      label: SaText(context.t.common.retry),
                    ),
                  ),
              ],
            ),
          ),
          if (enabled)
            SliverPadding(
              padding: const EdgeInsets.only(top: AppSpacing.s16),
              sliver: _Filters(status),
            ),
        ],
      ),
    );
  }
}

class _EngineSummary extends StatelessWidget {
  const _EngineSummary(this.status);

  final FilterStatus status;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final blockerT = t.settings.reader.adBlocker;
    final rules = status.rules;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rules != null)
            SaText(
              rules == 0
                  ? blockerT.empty
                  : blockerT.rules(count: MaterialLocalizations.of(context).formatDecimal(rules)),
            )
          else if (!status.failed)
            SaText(t.common.loading),
          if (status.failed)
            SaText(
              blockerT.failed,
              style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
            ),
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters(this.status);

  final FilterStatus status;

  Future<void> _edit(BuildContext context, [int? position]) async {
    final owner = context.read<AppSettingsCubit>();
    final edit = FilterEdit(owner.state.settings.adBlockerFilterSubscriptions, position: position);
    await showDialog<void>(
      context: context,
      builder: (_) => FilterEditor(edit: edit, owner: owner),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final t = context.t;
    final clearT = t.settings.reader.adBlocker.clearCache;
    await showDialog<bool>(
      context: context,
      builder: (_) => SaConfirmationDialog(
        title: clearT.title,
        description: clearT.description,
        confirmText: t.common.clear,
        cancelText: t.common.cancel,
        onConfirm: () async {
          final success = await context.deps.filters.clearCache();
          if (!context.mounted || !settingsVisible(context)) return;
          if (success) {
            ScaffoldMessengerHelper.showMessage(context: context, title: clearT.success);
          } else {
            ScaffoldMessengerHelper.showError(
              context: context,
              title: clearT.failed,
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final blockerT = t.settings.reader.adBlocker;
    final (sources, saving) = context
        .select<AppSettingsCubit, (List<AdBlockerFilterSubscription>, bool)>(
          (owner) => (
            owner.state.settings.adBlockerFilterSubscriptions,
            owner.state.filtersWrite is AdBlockerWrite$Pending,
          ),
        );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s12),
            child: Row(
              spacing: AppSpacing.s4,
              children: [
                Expanded(child: SettingsHeading(blockerT.filters)),
                if (sources.isNotEmpty)
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: SaButton.tonal(
                        icon: AppIcons.add,
                        label: SaText(t.common.add),
                        onPressed: saving ? null : () => _edit(context),
                      ),
                    ),
                  ),
                SizedBox.square(
                  dimension: 48,
                  child: status.clearing
                      ? const Center(child: SaLoadingIndicator(size: 20))
                      : PopupMenuButton<bool>(
                          icon: const SaIcon(icon: AppIcons.more),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: true,
                              enabled: status.rules != null,
                              child: SaText(blockerT.clearCache.title),
                            ),
                          ],
                          onSelected: (_) => _clear(context),
                        ),
                ),
              ],
            ),
          ),
        ),
        if (sources.isEmpty)
          SliverToBoxAdapter(
            child: SaButton.tonal(
              size: SaButtonSize.large,
              icon: AppIcons.add,
              label: SaText(blockerT.add),
              onPressed: saving ? null : () => _edit(context),
            ),
          )
        else
          SaSliverListGroup(
            itemCount: sources.length,
            itemBuilder: (context, index) => _FilterRow(
              key: ObjectKey(sources[index]),
              url: sources[index].url,
              onTap: saving ? null : () => _edit(context, index),
            ),
          ),
      ],
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.url, required this.onTap, super.key});

  final String url;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= AppBreakpoints.tablet;
      final uri = wide ? null : parseFilterAddress(url);
      final file = uri?.pathSegments.lastOrNull;
      final split = file != null && file.isNotEmpty;
      return SaListTile(
        constraints: BoxConstraints(minHeight: wide ? 60 : 72),
        onTap: onTap,
        leading: wide ? const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.link01)) : null,
        title: SaText(split ? file : url, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: split
            ? SaText(
                '${uri!.authority.split('@').last}${uri.path.substring(0, uri.path.lastIndexOf('/') + 1)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        trailing: const SaIcon(icon: AppIcons.edit),
      );
    },
  );
}
