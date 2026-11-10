import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_zip_picker.dart';
import 'package:shinga/features/plugins/presentation/view/plugin_candidate_dialog.dart';
import 'package:shinga/i18n/extensions/app_failure_i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Runs acquisition, retryable preparation and a distinct all-host decision.
///
/// Native selection is the default. An explicit caller acquisition callback can
/// supply an already selected package without duplicating installation policy.
Future<InstalledPlugin?> importPluginZip(
  BuildContext context,
  PluginManagerApi manager, {
  Future<PluginPackageAcquisition?> Function()? openPackage,
}) async {
  PluginPackageAcquisition? operation;
  try {
    operation = await (openPackage ?? () => PluginZipPicker.open(manager))();
    if (operation == null) return null;
    if (!context.mounted) return null;
    final PluginInstallDecision? candidate;
    if (operation.state == PluginPackageOpenState.passwordRequired) {
      candidate = await showDialog<PluginInstallDecision>(
        context: context,
        builder: (_) => _PasswordPreparation(operation: operation!),
      );
    } else {
      candidate = await operation.prepare();
    }
    if (candidate == null || !context.mounted) return null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => PluginCandidateDialog(candidate: candidate!),
    );
    if (confirmed != true || !context.mounted) return null;
    return await manager.install(
      candidate,
      grantedHosts: candidate.manifest.permissions.network?.hosts ?? [],
      acknowledgedWarnings: candidate.warnings.toSet(),
      cleanReplacement: candidate.kind == PluginInstallKind.cleanReplacement,
    );
  } on Object catch (error, stack) {
    if (error is! AppFailure) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    }
    if (context.mounted) {
      final t = Translations.of(context);
      final failure = error is AppFailure ? error : const PluginOperationFailed();
      await showInfoDialog(
        context,
        t.plugins.addPlugin.importZip,
        failure.toMessage(t).description,
      );
    }
    return null;
  } finally {
    operation?.close();
  }
}

final class _PasswordPreparation extends StatefulWidget {
  const _PasswordPreparation({required this.operation});

  final PluginPackageAcquisition operation;

  @override
  State<_PasswordPreparation> createState() => _PasswordPreparationState();
}

final class _PasswordPreparationState extends State<_PasswordPreparation> {
  final _password = TextEditingController();
  bool _isLoading = false;
  AppFailure? _failure;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaAppDialog(
      title: SaText(t.plugins.passwordDialog.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.m,
        children: [
          SaText(t.plugins.passwordDialog.description, style: AppTextStyle.body),
          SaTextField(
            controller: _password,
            enabled: !_isLoading,
            labelText: t.plugins.passwordDialog.title,
            isPassword: true,
            errorText: _failure?.toMessage(t).description,
            errorMaxLines: 2,
            onSubmitted: (_) => _prepare(),
            passwordToggleLabel: (isVisible) =>
                isVisible ? t.common.fields.hideLabel : t.common.fields.showLabel,
          ),
        ],
      ),
      actions: [
        SaTextButton(
          onPressed: () {
            widget.operation.close();
            context.router.pop();
          },
          child: SaText(t.common.cancel),
        ),
        SaPrimaryButton(
          isLoading: _isLoading,
          onPressed: switch (_failure) {
            null || PluginArchivePasswordRequired() || PluginArchiveDecryptionFailed() => _prepare,
            _ => null,
          },
          child: SaText(t.plugins.passwordDialog.prepare),
        ),
      ],
    );
  }

  Future<void> _prepare() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final candidate = await widget.operation.prepare(password: _password.text);
      _password.clear();
      if (mounted) context.router.pop(candidate);
    } on Object catch (error, stack) {
      if (error is! AppFailure) {
        FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
      }
      if (mounted) {
        setState(() => _failure = error is AppFailure ? error : const PluginOperationFailed());
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}
