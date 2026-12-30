import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Network preferences and plugin request headers.
@RoutePage()
class SettingsNetworkPage extends StatelessWidget {
  /// Creates the network settings screen.
  const SettingsNetworkPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsT = context.t.settings;
    return SettingsContent(
      title: settingsT.network.title,
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s24,
          children: [
            const _ProxyEditor(),
            SaListTile.standalone(
              title: SaText(settingsT.plugins.headersTitle),
              leading: const SaIcon(icon: AppIcons.plugins),
              trailing: const SaIcon(icon: AppIcons.forward),
              constraints: const BoxConstraints(minHeight: 60),
              onTap: () => context.router.push(const SettingsBaseHeadersRoute()),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProxyEditor extends StatefulWidget {
  const _ProxyEditor();

  @override
  State<_ProxyEditor> createState() => _ProxyEditorState();
}

class _ProxyEditorState extends State<_ProxyEditor> {
  late final NetworkSettings _settings = context.deps.networkSettings;
  late final NetworkSettingsCubit _owner = context.read<NetworkSettingsCubit>();
  late final TextEditingController _url = TextEditingController(text: _owner.initialUrl);
  late NetworkProxyMode _mode = _owner.initialMode;

  @override
  void initState() {
    super.initState();
    _owner.enterEditor();
  }

  @override
  void dispose() {
    _owner.releaseEditor();
    _url.dispose();
    super.dispose();
  }

  void _change(NetworkProxyMode? mode) {
    if (mode == null || mode == _mode || _owner.state.apply is NetworkApply$Pending) return;
    _owner.editMode();
    setState(() => _mode = mode);
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<NetworkSettingsCubit, NetworkSettingsState>(
    bloc: _owner,
    listenWhen: (before, after) =>
        before.apply != after.apply && after.apply is NetworkApply$Failure,
    listener: (context, state) {
      if (settingsVisible(context)) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: context.t.settings.network.saveFailure,
        );
      }
    },
    builder: (context, state) {
      final t = context.t;
      final networkT = t.settings.network;
      final saving = state.apply is NetworkApply$Pending;
      final dirty = _owner.differs(_mode, _url.text);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s16,
        children: [
          SettingsHeading(networkT.proxyTitle),
          RadioGroup<NetworkProxyMode>(
            groupValue: _mode,
            onChanged: _change,
            child: SaListGroup(
              children: [
                for (final mode in NetworkProxyMode.values)
                  MergeSemantics(
                    child: SaListTile(
                      enabled: !saving,
                      constraints: const BoxConstraints(minHeight: 58),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s16,
                        vertical: AppSpacing.s8,
                      ),
                      leading: Radio<NetworkProxyMode>(
                        value: mode,
                        enabled: !saving,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      tileColor: mode == _mode ? context.colors.primaryContainer : null,
                      title: Wrap(
                        spacing: AppSpacing.s12,
                        runSpacing: AppSpacing.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SaText(mode.i18n(t)),
                          if (dirty && _settings.mode == mode)
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const StadiumBorder(),
                                color: context.colors.secondaryContainer,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s12,
                                  vertical: AppSpacing.s4,
                                ),
                                child: SaText(
                                  mode == _mode ? networkT.previous : networkT.active,
                                  style: AppTextStyle.labelMedium.copyWith(
                                    color: context.colors.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      trailing: _CheckStatus(state.checks[mode]),
                      onTap: () => _change(mode),
                    ),
                  ),
              ],
            ),
          ),
          if (_mode == NetworkProxyMode.custom)
            SaTextField(
              controller: _url,
              enabled: !saving,
              labelText: networkT.url,
              hintText: 'http://127.0.0.1:8080',
              obscureText: true,
              keyboardType: TextInputType.url,
              enableSuggestions: false,
              autocorrect: false,
              errorText: state.apply is NetworkApply$Invalid ? networkT.invalid : null,
              errorMaxLines: 3,
              onChanged: (_) {
                _owner.editCustom();
                setState(() {});
              },
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SaButtonGroup.connected(
              children: [
                SaButton.tonal(
                  size: SaButtonSize.medium,
                  onPressed: saving || state.checks[_mode] is NetworkCheck$Pending
                      ? null
                      : () => _owner.check(_mode, _url.text),
                  label: SaText(networkT.test),
                ),
                SaButton.filled(
                  size: SaButtonSize.medium,
                  isLoading: saving,
                  onPressed: saving || !dirty ? null : () => _owner.apply(_mode, _url.text),
                  label: SaText(networkT.apply),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _CheckStatus extends StatelessWidget {
  const _CheckStatus(this.state);

  final NetworkCheckState? state;

  @override
  Widget build(BuildContext context) {
    final networkT = context.t.settings.network;
    final (label, icon) = switch (state) {
      null => ('', const SizedBox.shrink()),
      NetworkCheck$Pending() => (networkT.pending, const SaLoadingIndicator(size: 20)),
      NetworkCheck$Result(:final connected) =>
        connected
            ? (networkT.connected, SaIcon(icon: AppIcons.success, color: context.appColors.success))
            : (networkT.disconnected, SaIcon(icon: AppIcons.error, color: context.colors.error)),
    };
    return SizedBox.square(
      dimension: 32,
      child: state == null
          ? null
          : Semantics(
              liveRegion: true,
              label: label,
              child: Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: Center(child: icon),
              ),
            ),
    );
  }
}
