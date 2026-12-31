import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_editor_cover.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_editor_field.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits a saved library entry by its durable identity.
@RoutePage()
class MetadataEditorPage extends StatelessWidget {
  /// Opens an editor for a saved entry UUID.
  const MetadataEditorPage({@PathParam('id') required this.id, this.opened, super.key});

  /// Durable library membership identity.
  final String id;

  /// Incarnation displayed before navigation.
  final EntryTarget? opened;

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ValueKey((id, opened)),
    create: (_) => MetadataEditorCubit(
      context.deps.library,
      id,
      LocaleTag.tryParse(context.t.$meta.locale.languageTag)!,
      opened: opened,
    ),
    child: const _Editor(),
  );
}

class _Editor extends StatefulWidget {
  const _Editor();
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  bool _allowPop = false;
  bool _confirming = false;

  void _pop() {
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && route!.isCurrent) Navigator.of(context).pop();
    });
  }

  Future<void> _exit() async {
    final state = context.read<MetadataEditorCubit>().state;
    if (state.saving || _confirming || _allowPop) return;
    if (state.dirty) {
      _confirming = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) {
          final t = context.t;
          final dialogT = t.library.metadataEditor.discardDialog;
          return SaAppDialog(
            title: SaText(dialogT.title),
            scrollable: true,
            content: SaText(dialogT.description),
            actions: [
              SaButton.text(
                onPressed: () => Navigator.of(context).pop(false),
                label: SaText(t.common.cancel),
              ),
              SaButton.filled(
                tone: SaButtonTone.destructive,
                onPressed: () => Navigator.of(context).pop(true),
                label: SaText(dialogT.confirm),
              ),
            ],
          );
        },
      );
      _confirming = false;
      if (!mounted || discard != true) return;
    }
    _pop();
  }

  Future<void> _save() async {
    if (await context.read<MetadataEditorCubit>().save() && mounted) _pop();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<MetadataEditorCubit, MetadataEditorState>(
    listenWhen: (previous, current) =>
        current.entry != null && current.failure != null && previous.failure != current.failure,
    listener: (context, state) {
      final message = state.failure!.toMessage(context.t);
      ScaffoldMessengerHelper.showError(
        context: context,
        title: message.title,
        subtitle: message.description,
      );
    },
    buildWhen: (previous, current) =>
        previous.loaded != current.loaded ||
        previous.entry != current.entry ||
        previous.dirty != current.dirty ||
        previous.saving != current.saving ||
        previous.canRestore != current.canRestore ||
        previous.canSave != current.canSave ||
        previous.failure != current.failure,
    builder: (context, state) {
      final t = context.t;
      final editorT = t.library.metadataEditor;
      final commonT = t.common;
      final owner = context.read<MetadataEditorCubit>();
      final available = state.entry != null;
      return PopScope(
        canPop: _allowPop || (!state.dirty && !state.saving),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_exit());
        },
        child: Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: SaText(editorT.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            leading: SaBackButton(onPressed: state.saving ? null : _exit),
            actionsPadding: const EdgeInsets.only(right: AppSpacing.s8),
            actions: [
              MenuAnchor(
                builder: (_, controller, _) => SaIconButton.standard(
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  icon: AppIcons.more,
                  onPressed: !available || !state.canRestore || state.saving
                      ? null
                      : () => controller.isOpen ? controller.close() : controller.open(),
                ),
                menuChildren: [
                  MenuItemButton(
                    onPressed: owner.restore,
                    leadingIcon: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                    ),
                    child: SaText(editorT.resetAll),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: !state.loaded
                ? const Center(child: SaLoadingIndicator())
                : !available
                ? Center(
                    child: state.failure != null
                        ? SaStateMessage.error(title: editorT.failed)
                        : SaStateMessage.empty(title: editorT.missing),
                  )
                : Column(
                    children: [
                      const Expanded(child: _Form()),
                      if (state.dirty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s16,
                            vertical: AppSpacing.s8,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1000),
                            child: SaCard(
                              padding: const EdgeInsets.all(AppSpacing.s8),
                              color: context.colors.surfaceContainer,
                              child: Row(
                                spacing: AppSpacing.s12,
                                children: [
                                  if (context.isTabletOrLarger)
                                    Expanded(
                                      child: SaText.icon(
                                        editorT.dirty,
                                        icon: AppIcons.edit,
                                        style: AppTextStyle.bodyMedium,
                                      ),
                                    ),
                                  Expanded(
                                    child: Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: SaButtonGroup.connected(
                                        children: [
                                          SizedBox(
                                            width: double.infinity,
                                            child: SaButton.tonal(
                                              onPressed: state.saving ? null : _exit,
                                              label: SaText(commonT.cancel),
                                            ),
                                          ),
                                          SizedBox(
                                            width: double.infinity,
                                            child: SaButton.filled(
                                              isLoading: state.saving,
                                              onPressed: state.canSave ? _save : null,
                                              label: SaText(commonT.save),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      );
    },
  );
}

class _Form extends StatelessWidget {
  const _Form();

  @override
  Widget build(BuildContext context) {
    final editorT = context.t.library.metadataEditor;
    final wide = context.isDesktop;
    return SingleChildScrollView(
      padding: EdgeInsets.all(wide ? AppSpacing.s24 : AppSpacing.s16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const posterWidth = 216.0;
              final width = constraints.maxWidth;
              return Wrap(
                spacing: AppSpacing.s24,
                runSpacing: AppSpacing.s20,
                children: [
                  SizedBox(
                    width: wide ? posterWidth : width,
                    child: MetadataEditorCover(wide: wide),
                  ),
                  SizedBox(
                    width: wide ? width - posterWidth - AppSpacing.s24 : width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.s24,
                      children: [
                        _Group(
                          title: editorT.main,
                          fields: [
                            MetadataEditorField(MetadataField.title, editorT.name),
                            MetadataEditorField(MetadataField.alternativeTitles, editorT.aliases),
                            MetadataEditorField(MetadataField.description, editorT.description),
                          ],
                        ),
                        _Group(
                          title: editorT.publication,
                          paired: true,
                          fields: [
                            MetadataEditorField(MetadataField.type, editorT.type),
                            MetadataEditorField(MetadataField.publicationStatus, editorT.status),
                            MetadataEditorField(MetadataField.publicationStart, editorT.start),
                            MetadataEditorField(MetadataField.publicationEnd, editorT.end),
                            MetadataEditorField(MetadataField.chapterCount, editorT.chapters),
                            MetadataEditorField(MetadataField.volumeCount, editorT.volumes),
                          ],
                        ),
                        _Group(
                          title: editorT.classification,
                          fields: [
                            MetadataEditorField(MetadataField.genres, editorT.genres),
                            MetadataEditorField(MetadataField.categories, editorT.categories),
                            MetadataEditorField(MetadataField.authors, editorT.authors),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.fields, this.paired = false});

  final String title;
  final List<MetadataEditorField> fields;
  final bool paired;

  @override
  Widget build(BuildContext context) => SaSection(
    title: SaText(title),
    child: SaCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final pair = paired && width >= MediaQuery.textScalerOf(context).scale(440);
          return Wrap(
            spacing: AppSpacing.s16,
            runSpacing: AppSpacing.s12,
            children: [
              for (final field in fields)
                SizedBox(width: pair ? (width - AppSpacing.s16) / 2 : width, child: field),
            ],
          );
        },
      ),
    ),
  );
}
