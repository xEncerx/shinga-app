import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_content.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_entry_dialog.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Host-wide request headers under Network.
@RoutePage()
class SettingsBaseHeadersPage extends StatelessWidget {
  /// Opens the persisted header list.
  const SettingsBaseHeadersPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => PluginHeadersCubit(
      context.deps.appSettingsRepository,
      context.deps.validatePluginHeaders,
      context.deps.defaultPluginHeaders,
    ),
    child: const _Headers(),
  );
}

class _Headers extends StatelessWidget {
  const _Headers();

  Future<void> _edit(BuildContext context, [MapEntry<String, String>? entry]) async {
    final owner = context.read<PluginHeadersCubit>()..edited();
    await showDialog<void>(
      context: context,
      builder: (_) => _HeaderEditor(owner: owner, entry: entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final headersT = t.settings.plugins;
    final owner = context.read<PluginHeadersCubit>();
    final (loaded, overrides) = context.select<AppSettingsCubit, (bool, Map<String, String>?)>(
      (c) => (c.state.hasLoaded, c.state.settings.pluginHeaders),
    );
    final headers = owner.effective(overrides).entries.toList(growable: false);

    return BlocBuilder<PluginHeadersCubit, PluginHeadersState>(
      buildWhen: (before, after) =>
          (before is PluginHeaders$Pending) != (after is PluginHeaders$Pending),
      builder: (context, state) {
        final busy = state is PluginHeaders$Pending;
        return SettingsContent(
          nested: true,
          title: context.isTabletOrLarger ? headersT.headersTitle : headersT.shortTitle,
          actions: [
            PopupMenuButton<bool>(
              icon: const SaIcon(icon: AppIcons.more),
              enabled: !busy,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: true,
                  enabled: loaded && owner.canRestore(overrides),
                  child: SaText(headersT.restore),
                ),
              ],
              onSelected: (_) async {
                await showDialog<bool>(
                  context: context,
                  builder: (_) => SaConfirmationDialog(
                    title: headersT.restore,
                    description: headersT.confirmRestore,
                    cancelText: t.common.cancel,
                    confirmText: t.common.reset,
                    onConfirm: () async {
                      final restored = await owner.restore();
                      if (!restored && context.mounted && settingsVisible(context)) {
                        ScaffoldMessengerHelper.showError(context: context, title: headersT.failed);
                      }
                    },
                  ),
                );
              },
            ),
          ],
          sliver: SettingsPreferences(
            child: SliverMainAxisGroup(
              slivers: [
                if (headers.isNotEmpty)
                  SaSliverListGroup(
                    itemCount: headers.length,
                    itemBuilder: (context, index) {
                      final entry = headers[index];
                      return SaListTile(
                        key: ValueKey(entry.key),
                        enabled: !busy,
                        onTap: () => _edit(context, entry),
                        constraints: const BoxConstraints(minHeight: 60),
                        trailing: const SaIcon(icon: AppIcons.edit),
                        title: _HeaderEntry(entry),
                      );
                    },
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: headers.isEmpty ? 0 : AppSpacing.s16),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SaButton.tonal(
                        size: SaButtonSize.medium,
                        icon: AppIcons.add,
                        label: SaText(headersT.add),
                        onPressed: busy ? null : () => _edit(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeaderEntry extends StatelessWidget {
  const _HeaderEntry(this.entry);

  final MapEntry<String, String> entry;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final name = SaText(entry.key, maxLines: 2, overflow: TextOverflow.ellipsis);
      final value = SaText(
        entry.value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
      );
      if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(400)) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, value]);
      }
      return Row(
        spacing: AppSpacing.s16,
        children: [
          Expanded(flex: 2, child: name),
          Expanded(flex: 3, child: value),
        ],
      );
    },
  );
}

class _HeaderEditor extends StatefulWidget {
  const _HeaderEditor({required this.owner, required this.entry});

  final PluginHeadersCubit owner;
  final MapEntry<String, String>? entry;

  @override
  State<_HeaderEditor> createState() => _HeaderEditorState();
}

class _HeaderEditorState extends State<_HeaderEditor> {
  late final TextEditingController _name = TextEditingController(text: widget.entry?.key);
  late final TextEditingController _value = TextEditingController(text: widget.entry?.value);

  void _edit(String text) {
    widget.owner.edited();
    setState(() {});
  }

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final headersT = context.t.settings.plugins;
    final original = widget.entry;
    final owner = widget.owner;
    return BlocBuilder<PluginHeadersCubit, PluginHeadersState>(
      bloc: owner,
      builder: (context, state) {
        final problem = state is PluginHeaders$Invalid ? state.problem : null;
        return SettingsEntryDialog(
          title: original == null ? headersT.add : headersT.edit,
          failure: state is PluginHeaders$Failure ? headersT.failed : null,
          delete: original == null ? null : () => owner.delete(original.key),
          save:
              _name.text.isEmpty || (_name.text == original?.key && _value.text == original?.value)
              ? null
              : () => owner.save(MapEntry(_name.text, _value.text), original: original?.key),
          fields: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.s16,
            children: [
              SaTextField(
                controller: _name,
                autofocus: original == null,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: _edit,
                textInputAction: TextInputAction.next,
                labelText: headersT.name,
                errorMaxLines: 4,
                errorText: switch (problem) {
                  HeaderProblem.name => headersT.invalidName,
                  HeaderProblem.duplicate => headersT.duplicate,
                  _ => null,
                },
              ),
              SaTextField(
                controller: _value,
                autofocus: original != null,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: _edit,
                labelText: headersT.value,
                errorMaxLines: 4,
                errorText: switch (problem) {
                  HeaderProblem.value => headersT.invalidValue,
                  HeaderProblem.budget => headersT.tooLarge,
                  _ => null,
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
