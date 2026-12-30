import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/fields/fields.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_setting_header.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/setting_draft.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// One independently rebuilding editor inside a connected group.
final class PluginSettingField extends StatelessWidget {
  /// Borrows an editor bound to the current revision.
  const PluginSettingField({required this.draft, required this.enabled, super.key});

  /// Owner of the field's baseline and edits.
  final SettingDraft draft;

  /// Blocks editing during a host operation.
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final definition = draft.definition;
      final t = Translations.of(context);
      final s = t.plugins.settings;
      final label = definition.label.resolveLocale(t);
      final title = PluginSettingHeader(draft: draft);
      final menu = PluginSettingMenu(draft: draft, enabled: enabled);
      final input = draft.controller;
      final error = draft.missing
          ? s.requiredValue
          : draft.invalidNumber
          ? s.invalidValue
          : null;
      final message = error == null
          ? null
          : Semantics(
              liveRegion: true,
              child: SaText(
                error,
                style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
              ),
            );
      if (input != null) {
        if (draft.masked) {
          return SaListTile(
            title: title,
            trailing: menu,
            subtitle: Wrap(
              spacing: AppSpacing.s12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SaText.icon(
                  draft.removed ? s.secretRemoved : s.secretSaved,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.lock),
                ),
                if (!draft.removed)
                  SaButton.tonal(
                    onPressed: enabled ? draft.replace : null,
                    label: SaText(s.change),
                  ),
              ],
            ),
          );
        }
        final secret = definition.kind == PluginSettingKind.secret;
        return SaListTile(
          title: title,
          trailing: menu,
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s4,
            children: [
              const SizedBox(height: AppSpacing.s4),
              Semantics(
                label: definition.required ? '$label, ${s.required}' : label,
                child: definition.kind == PluginSettingKind.number
                    ? SaNumericField(
                        controller: input,
                        focusNode: draft.focus,
                        label: '',
                        enabled: enabled,
                        invalidText: s.invalidValue,
                        onChanged: draft.number,
                      )
                    : SaFormTextField(
                        controller: input,
                        focusNode: draft.focus,
                        enabled: enabled,
                        isPassword: secret,
                        passwordVisible: secret ? draft.revealed : null,
                        onPasswordVisibilityChanged: secret ? draft.reveal : null,
                        autofocus: secret && draft.canUndo,
                        hintText: secret ? s.secretHint : null,
                        passwordToggleLabel: secret
                            ? (visible) =>
                                  visible ? t.common.fields.hideLabel : t.common.fields.showLabel
                            : null,
                        suffixIcon: !secret && input.text.isNotEmpty
                            ? SaIconButton.standard(
                                tooltip: t.common.clear,
                                icon: AppIcons.close,
                                onPressed: enabled
                                    ? () {
                                        input.clear();
                                        draft.change('');
                                      }
                                    : null,
                              )
                            : null,
                        onChanged: draft.change,
                      ),
              ),
              ?message,
            ],
          ),
        );
      }
      final choiceActions = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.s4,
        children: [
          menu,
          const SaIcon(icon: AppIcons.expand),
        ],
      );
      return Focus(
        focusNode: draft.focus,
        skipTraversal: true,
        child: switch (definition) {
          BooleanPluginSettingDefinition() => SaSwitchListTile(
            title: Row(
              children: [
                Expanded(child: title),
                menu,
              ],
            ),
            subtitle: message,
            enabled: enabled,
            value: draft.value == true,
            onChanged: draft.change,
          ),
          SelectPluginSettingDefinition(:final options) => SelectSettingField(
            title: title,
            trailing: choiceActions,
            options: options,
            value: draft.value as String?,
            label: label,
            enabled: enabled,
            onChanged: draft.change,
          ),
          MultiSelectPluginSettingDefinition(:final options) => MultiSelectSettingField(
            title: title,
            trailing: choiceActions,
            options: options,
            value: draft.value as List<String>? ?? const [],
            label: label,
            enabled: enabled,
            onChanged: draft.change,
          ),
          _ => throw StateError('A text editor needs a controller'),
        },
      );
    },
  );
}
