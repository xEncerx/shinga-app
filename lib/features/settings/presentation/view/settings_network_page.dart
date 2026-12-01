import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_content.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits the global HTTP routing policy.
@RoutePage()
class SettingsNetworkPage extends StatefulWidget {
  /// Creates the network settings screen.
  const SettingsNetworkPage({super.key});

  @override
  State<SettingsNetworkPage> createState() => _SettingsNetworkPageState();
}

class _SettingsNetworkPageState extends State<SettingsNetworkPage> {
  late final NetworkSettings _settings;
  late final TextEditingController _url;
  late NetworkProxyMode _mode;
  late final NetworkSettingsCubit _owner;

  @override
  void initState() {
    super.initState();
    _settings = context.deps.networkSettings;
    _mode = _settings.mode;
    _owner = NetworkSettingsCubit(_settings);
    _url = TextEditingController(text: _settings.customUrl)..addListener(_edited);
  }

  @override
  void dispose() {
    unawaited(_owner.close());
    _url.removeListener(_edited);
    _url.dispose();
    super.dispose();
  }

  void _edited() => _owner.editCustom();

  void _test() => unawaited(_owner.check(_mode, _url.text));

  void _apply() => unawaited(_owner.apply(_mode, _url.text));

  void _changeMode(NetworkProxyMode? newMode) {
    if (_owner.state.apply is NetworkApply$Pending || newMode == null) return;
    setState(() => _mode = newMode);
    _owner.editMode();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<NetworkSettingsCubit, NetworkSettingsState>(
    bloc: _owner,
    builder: (context, state) {
      final saving = state.apply is NetworkApply$Pending;
      final checks = state.checks;
      final t = Translations.of(context).settings;
      final n = t.network;
      return Scaffold(
        appBar: AppBar(
          title: SaText('${t.sectionName} | ${n.title}'),
          leading: const SaBackButton(),
        ),
        body: SafeArea(
          child: SettingsContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.l,
              children: [
                SaSectionCard(
                  headerLabel: SaText(n.proxyTitle),
                  headerIcon: const SaIcon(
                    icon: SaIconSource.huge(HugeIconsStrokeRounded.internet),
                  ),
                  contentPadding: const EdgeInsets.all(AppSpacing.l),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.l,
                    children: [
                      RadioGroup<NetworkProxyMode>(
                        groupValue: _mode,
                        onChanged: _changeMode,
                        child: Column(
                          spacing: AppSpacing.s,
                          children: [
                            for (final (mode, label) in [
                              (NetworkProxyMode.direct, n.direct),
                              (NetworkProxyMode.system, n.system),
                              (NetworkProxyMode.custom, n.custom),
                            ])
                              SaListTile(
                                enabled: !saving,
                                leading: Radio<NetworkProxyMode>(value: mode),
                                title: SaText(label, style: AppTextStyle.bodyL),
                                trailing: checks[mode] is NetworkCheck$Pending
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : checks[mode] is NetworkCheck$Result
                                    ? SizedBox.square(
                                        dimension: 12,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: (checks[mode]! as NetworkCheck$Result).connected
                                                ? context.appColors.lightGreen
                                                : context.colors.error,
                                          ),
                                        ),
                                      )
                                    : null,
                                tileColor: _mode == mode
                                    ? context.colors.primary.withValues(alpha: 0.08)
                                    : Colors.transparent,
                                onTap: () => _changeMode(mode),
                              ),
                          ],
                        ),
                      ),
                      if (_mode == NetworkProxyMode.custom) ...[
                        const SaDivider(),
                        SaTextField(
                          controller: _url,
                          enabled: !saving,
                          labelText: n.url,
                          hintText: 'http://user:pass@127.0.0.1:8080',
                          errorText: state.apply is NetworkApply$Invalid ? n.invalid : null,
                          contentPadding: const EdgeInsets.all(AppSpacing.l),
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          enableSuggestions: false,
                        ),
                      ],
                    ],
                  ),
                ),
                if (state.apply is NetworkApply$Failure)
                  SaText(
                    n.saveFailure,
                    style: AppTextStyle.bodyL.copyWith(color: context.colors.error),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: AppSpacing.m,
                  children: [
                    Flexible(
                      child: SaTextButton(
                        onPressed: checks[_mode] is NetworkCheck$Pending || saving ? null : _test,
                        child: SaText(n.test, style: AppTextStyle.buttonS),
                      ),
                    ),
                    SaPrimaryButton(
                      isLoading: saving,
                      onPressed: saving ? null : _apply,
                      child: SaText(n.apply),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
