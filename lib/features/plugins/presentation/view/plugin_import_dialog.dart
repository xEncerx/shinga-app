import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_zip_picker.dart';
import 'package:shinga/features/plugins/presentation/state/plugin_library/plugin_library_controller.dart';
import 'package:shinga/features/plugins/presentation/view/plugin_candidate_dialog.dart';
import 'package:shinga/i18n/extensions/app_failure_i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Presents native and confirmation UI for the library's import interaction.
Future<void> importPluginZip(
  BuildContext context, {
  Future<PluginPackageAcquisition?> Function()? openPackage,
}) async {
  final owner = context.read<PluginLibraryController>();
  final manager = openPackage == null ? context.deps.pluginManager : null;
  final acquire = openPackage ?? () => PluginZipPicker.open(manager!);
  if (owner.state.interaction is! PluginImport$Idle) return;
  final route = ModalRoute.of(context);
  try {
    await owner.begin(acquire);
    if (!context.mounted || route?.isCurrent != true) return;
    if (owner.state.interaction is PluginImport$Password) {
      final prepared = await showDialog<bool>(
        context: context,
        builder: (_) => BlocProvider.value(value: owner, child: const _PasswordPreparation()),
      );
      if (prepared != true) return;
    }
    if (!context.mounted || route?.isCurrent != true) return;
    final phase = owner.state.interaction;
    if (phase is PluginImport$Failure) {
      await _showFailure(context, phase.failure);
      return;
    }
    if (phase is! PluginImport$Candidate) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => PluginCandidateDialog(candidate: phase.candidate),
    );
    if (confirmed != true || !context.mounted || route?.isCurrent != true) return;
    await owner.install();
    if (!context.mounted || route?.isCurrent != true) return;
    final outcome = owner.state.interaction;
    if (outcome is PluginImport$Failure) {
      await _showFailure(context, outcome.failure);
    } else if (outcome is PluginImport$Installed) {
      final installed = outcome.plugin;
      owner.cancel();
      if (installed.readiness == PluginReadiness.configurationRequired) {
        await context.router.push(PluginInfoRoute(reference: installed.reference));
      } else {
        await context.router.push(SourceHomeRoute(source: installed.reference));
      }
    }
  } finally {
    if (!owner.isClosed) owner.cancel();
  }
}

Future<void> _showFailure(BuildContext context, AppFailure failure) async {
  final t = Translations.of(context);
  await showInfoDialog(context, t.plugins.addPlugin.importZip, failure.toMessage(t).description);
}

final class _PasswordPreparation extends StatefulWidget {
  const _PasswordPreparation();
  @override
  State<_PasswordPreparation> createState() => _PasswordPreparationState();
}

final class _PasswordPreparationState extends State<_PasswordPreparation> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return BlocConsumer<PluginLibraryController, PluginLibraryState>(
      listenWhen: (a, b) => a.interaction != b.interaction,
      listener: (context, state) {
        if (state.interaction is PluginImport$Candidate) {
          _password.clear();
          final route = ModalRoute.of(context);
          if (route != null && route.isActive) Navigator.of(context).removeRoute(route, true);
        }
      },
      builder: (context, state) {
        final phase = state.interaction;
        final pending = phase is PluginImport$Preparing;
        final failure = phase is PluginImport$PasswordFailure ? phase.failure : null;
        return SaAppDialog(
          title: SaText(t.plugins.passwordDialog.title),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.s12,
            children: [
              SaText(t.plugins.passwordDialog.description, style: AppTextStyle.bodyMedium),
              Semantics(
                label: t.plugins.passwordDialog.title,
                child: SaTextField(
                  controller: _password,
                  enabled: !pending,
                  isPassword: true,
                  errorText: failure?.toMessage(t).description,
                  errorMaxLines: 2,
                  onSubmitted: (_) => _prepare(),
                  passwordToggleLabel: (visible) =>
                      visible ? t.common.fields.hideLabel : t.common.fields.showLabel,
                ),
              ),
            ],
          ),
          actions: [
            SaButton.text(
              onPressed: () {
                context.read<PluginLibraryController>().cancel();
                Navigator.of(context).pop();
              },
              label: SaText(t.common.cancel),
            ),
            SaButton.filled(
              isLoading: pending,
              onPressed: switch (failure) {
                null ||
                PluginArchivePasswordRequired() ||
                PluginArchiveDecryptionFailed() => _prepare,
                _ => null,
              },
              label: SaText(t.plugins.passwordDialog.prepare),
            ),
          ],
        );
      },
    );
  }

  void _prepare() =>
      unawaited(context.read<PluginLibraryController>().prepare(password: _password.text));
}
