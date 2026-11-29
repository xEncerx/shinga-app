import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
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
  final _checks = <NetworkProxyMode, NetworkCheck>{};
  final _results = <NetworkProxyMode, bool>{};
  bool _saving = false;
  bool _invalid = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _settings = context.deps.networkSettings;
    _mode = _settings.mode;
    _url = TextEditingController(text: _settings.customUrl)..addListener(_edited);
    unawaited(_refreshSystem());
  }

  Future<void> _refreshSystem() async {
    try {
      await _settings.refreshSystem();
    } on Object {
      if (mounted) setState(() => _results[NetworkProxyMode.system] = false);
    }
  }

  void _edited() {
    _checks.remove(NetworkProxyMode.custom)?.cancel();
    if (mounted) {
      setState(() {
        _results.remove(NetworkProxyMode.custom);
        _invalid = false;
        _saveFailed = false;
      });
    }
  }

  @override
  void dispose() {
    for (final check in _checks.values) {
      check.cancel();
    }
    _url.removeListener(_edited);
    _url.dispose();
    super.dispose();
  }

  bool _valid() {
    try {
      if (_mode == NetworkProxyMode.custom) {
        _settings.validateCustom(_url.text);
      }
      return true;
    } on FormatException {
      setState(() => _invalid = true);
      return false;
    }
  }

  Future<void> _test() async {
    if (!_valid()) return;
    final mode = _mode;
    _checks.remove(mode)?.cancel();
    final check = _settings.check(mode, _url.text);
    setState(() {
      _checks[mode] = check;
      _results.remove(mode);
    });
    final success = await check.result;
    if (!mounted || !identical(check, _checks[mode])) return;
    setState(() {
      _checks.remove(mode);
      _results[mode] = success;
    });
  }

  Future<void> _apply() async {
    if (!_valid()) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await _settings.apply(
        _mode,
        _mode == NetworkProxyMode.custom ? _url.text : _settings.customUrl,
      );
    } on Object {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _changeMode(NetworkProxyMode? newMode) {
    if ((_saving || newMode == null) && newMode != _mode) return;
    setState(() {
      _mode = newMode!;
      _invalid = false;
      _saveFailed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).settings;
    final n = t.network;
    return Scaffold(
      appBar: AppBar(title: SaText('${t.sectionName} | ${n.title}'), leading: const SaBackButton()),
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
                              enabled: !_saving,
                              leading: Radio<NetworkProxyMode>(value: mode),
                              title: SaText(label, style: AppTextStyle.bodyL),
                              trailing: _checks.containsKey(mode)
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : _results.containsKey(mode)
                                  ? SizedBox.square(
                                      dimension: 12,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: _results[mode] == true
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
                        enabled: !_saving,
                        labelText: n.url,
                        hintText: 'http://user:pass@127.0.0.1:8080',
                        errorText: _invalid ? n.invalid : null,
                        contentPadding: const EdgeInsets.all(AppSpacing.l),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        enableSuggestions: false,
                      ),
                    ],
                  ],
                ),
              ),
              if (_saveFailed)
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
                      onPressed: _checks.containsKey(_mode) || _saving ? null : _test,
                      child: SaText(n.test, style: AppTextStyle.buttonS),
                    ),
                  ),
                  SaPrimaryButton(
                    isLoading: _saving,
                    onPressed: _saving ? null : _apply,
                    child: SaText(n.apply),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
