import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_editor_cover.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_editor_field.dart';
import 'package:shinga/features/library/presentation/presentation.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits a saved library entry by its durable identity.
@RoutePage()
class MetadataEditorPage extends StatelessWidget {
  /// Opens an editor for a saved entry UUID.
  const MetadataEditorPage({
    @PathParam('id') required this.id,
    this.opened,
    super.key,
  });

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
      LocaleTag.tryParse(Translations.of(context).$meta.locale.languageTag)!,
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
  final _controllers = <MetadataField<Object>, TextEditingController>{};
  bool _initialized = false;
  bool _allowPop = false;
  bool _confirming = false;

  String _format(Object? value) => switch (value) {
    null => '',
    List<String>() => value.join('\n'),
    DateTime() => value.toIso8601String().substring(0, 10),
    _ => value.toString(),
  };

  void _initialize(LibraryEntry entry, LocaleTag locale) {
    if (_initialized) return;
    _initialized = true;
    for (final field in MetadataField.values.where((f) => f != MetadataField.cover)) {
      _controllers[field] = TextEditingController(
        text: _format(entry.metadata.value(field, locale.value)),
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _exit() async {
    final state = context.read<MetadataEditorCubit>().state;
    if (state.saving || _confirming) return;
    if (state.dirty) {
      _confirming = true;
      final t = Translations.of(context);
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => SaAppDialog(
          title: SaText(t.library.metadataEditor.discardDialog.title),
          content: SaText(t.library.metadataEditor.discardDialog.description),
          actions: [
            SaTextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: SaText(t.common.cancel),
            ),
            SaTextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: SaText(t.library.metadataEditor.discardDialog.confirm),
            ),
          ],
        ),
      );
      _confirming = false;
      if (!mounted || discard != true) return;
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _save() async {
    final route = ModalRoute.of(context);
    if (await context.read<MetadataEditorCubit>().save() && mounted && route?.isCurrent == true) {
      setState(() => _allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route?.isCurrent == true) Navigator.of(context).pop();
      });
    }
  }

  Future<void> _editCover() async {
    final cubit = context.read<MetadataEditorCubit>();
    final assets = context.deps.library.assets;
    final choice = await showDialog<MetadataCoverChoice>(
      context: context,
      builder: (_) => MetadataCoverDialog(assets: assets),
    );
    if (choice == null || !mounted) return;
    await cubit.setCover(
      prepared: choice.prepared,
      edit: choice.url == null ? null : MetadataField.cover.replace(choice.url!),
    );
  }

  Future<void> _resetField(MetadataField<Object> field) async {
    final cubit = context.read<MetadataEditorCubit>();
    final entry = cubit.state.entry;
    if (entry == null || cubit.state.saving) return;
    final t = Translations.of(context);
    final source = _format(field.sourceValue(entry.snapshot, cubit.locale.value));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => SaAppDialog(
        title: SaText(t.library.metadataEditor.resetDialog.title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SaText(t.library.metadataEditor.resetDialog.currentValue),
            SelectionArea(child: SaText(_controllers[field]!.text)),
            const SaDivider(),
            SaText(t.library.metadataEditor.resetDialog.sourceValue),
            SelectionArea(child: SaText(source)),
          ],
        ),
        actions: [
          SaTextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: SaText(t.common.cancel),
          ),
          SaTextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: SaText(t.library.metadataEditor.resetDialog.apply),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || cubit.state.saving) return;
    final latest = cubit.state.entry;
    if (latest == null) return;
    _controllers[field]!.text = _format(field.sourceValue(latest.snapshot, cubit.locale.value));
    cubit.reset(field);
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<MetadataEditorCubit, MetadataEditorState>(
    buildWhen: (previous, current) =>
        previous.entry != current.entry ||
        previous.loaded != current.loaded ||
        previous.dirty != current.dirty ||
        previous.cover != current.cover ||
        previous.coverEdit != current.coverEdit ||
        previous.saving != current.saving ||
        previous.invalid != current.invalid ||
        previous.failure != current.failure ||
        previous.unexpectedFailure != current.unexpectedFailure,
    builder: (context, state) {
      final t = Translations.of(context);
      final cubit = context.read<MetadataEditorCubit>();
      final entry = state.entry;
      if (entry != null) _initialize(entry, cubit.locale);
      final cover = entry == null
          ? null
          : state.coverEdit == null || state.coverEdit!.isInherited
          ? (state.coverEdit?.isInherited == true
                ? MetadataField.cover.sourceValue(entry.snapshot, cubit.locale.value)
                : entry.metadata.value(MetadataField.cover, cubit.locale.value))
          : state.coverEdit!.value;
      return PopScope(
        canPop: _allowPop || (!state.dirty && !state.saving),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_exit());
        },
        child: Scaffold(
          appBar: AppBar(
            title: SaText(t.library.metadataEditor.title),
            leading: SaBackButton(
              onPressed: state.saving ? null : _exit,
            ),
            actions: [
              SaIconButton(
                icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.save)),
                onPressed: state.saving || entry == null ? null : _save,
                tooltip: t.common.save,
              ),
            ],
            actionsPadding: const EdgeInsets.only(right: AppSpacing.s),
          ),
          body: SafeArea(
            child: !state.loaded
                ? const Center(child: CircularProgressIndicator())
                : entry == null
                ? Center(
                    child: state.failure != null || state.unexpectedFailure
                        ? SaStateMessage.error(title: t.library.metadataEditor.failed)
                        : SaStateMessage.empty(title: t.library.metadataEditor.missing),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.m),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpacing.m,
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.m),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final coverWidget = MetadataEditorCover(
                                      cover: cover,
                                      entryId: entry.id,
                                      prepared: state.cover,
                                      editLabel: t.library.metadataEditor.editCover,
                                      deleteLabel: t.library.metadataEditor.deleteCover,
                                      resetLabel: t.library.metadataEditor.reset,
                                      onEdit: state.saving ? null : _editCover,
                                      onDelete: state.saving
                                          ? null
                                          : () => cubit.setCover(edit: MetadataField.cover.clear()),
                                      onReset: state.saving
                                          ? null
                                          : () => cubit.setCover(
                                              edit: MetadataField.cover.inherit(),
                                            ),
                                    );
                                    final names = Column(
                                      spacing: AppSpacing.m,
                                      children: [
                                        MetadataEditorField(
                                          label: t.library.metadataEditor.name,
                                          resetTooltip: t.library.metadataEditor.reset,
                                          controller: _controllers[MetadataField.title]!,
                                          enabled: !state.saving,
                                          onChanged: (value) =>
                                              cubit.change(MetadataField.title, value),
                                          onReset: () => _resetField(MetadataField.title),
                                        ),
                                        MetadataEditorField(
                                          label: t.library.metadataEditor.aliases,
                                          resetTooltip: t.library.metadataEditor.reset,
                                          controller:
                                              _controllers[MetadataField.alternativeTitles]!,
                                          enabled: !state.saving,
                                          list: true,
                                          hint: t.library.metadataEditor.listHint,
                                          onChanged: (value) =>
                                              cubit.change(MetadataField.alternativeTitles, value),
                                          onReset: () =>
                                              _resetField(MetadataField.alternativeTitles),
                                        ),
                                      ],
                                    );
                                    return constraints.maxWidth >= AppBreakpoints.desktop
                                        ? Row(
                                            spacing: AppSpacing.m,
                                            children: [
                                              coverWidget,
                                              Expanded(child: names),
                                            ],
                                          )
                                        : Column(
                                            spacing: AppSpacing.m,
                                            children: [
                                              Center(child: coverWidget),
                                              names,
                                            ],
                                          );
                                  },
                                ),
                              ),
                            ),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.m),
                                child: MetadataEditorField(
                                  label: t.library.metadataEditor.description,
                                  resetTooltip: t.library.metadataEditor.reset,
                                  controller: _controllers[MetadataField.description]!,
                                  enabled: !state.saving,
                                  multiline: true,
                                  clearWhenEmpty: true,
                                  onChanged: (value) =>
                                      cubit.change(MetadataField.description, value),
                                  onReset: () => _resetField(MetadataField.description),
                                ),
                              ),
                            ),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.m),
                                child: LayoutBuilder(
                                  builder: (context, constraints) => Wrap(
                                    spacing: AppSpacing.m,
                                    runSpacing: AppSpacing.m,
                                    children: [
                                      for (final (field, label) in [
                                        (MetadataField.type, t.library.metadataEditor.type),
                                        (
                                          MetadataField.publicationStatus,
                                          t.library.metadataEditor.status,
                                        ),
                                        (
                                          MetadataField.publicationStart,
                                          t.library.metadataEditor.start,
                                        ),
                                        (
                                          MetadataField.publicationEnd,
                                          t.library.metadataEditor.end,
                                        ),
                                        (
                                          MetadataField.chapterCount,
                                          t.library.metadataEditor.chapters,
                                        ),
                                        (
                                          MetadataField.volumeCount,
                                          t.library.metadataEditor.volumes,
                                        ),
                                        (MetadataField.authors, t.library.metadataEditor.authors),
                                      ])
                                        SizedBox(
                                          width: constraints.maxWidth >= AppBreakpoints.desktop
                                              ? (constraints.maxWidth - AppSpacing.m) / 2
                                              : constraints.maxWidth,
                                          child: MetadataEditorField(
                                            label: label,
                                            resetTooltip: t.library.metadataEditor.reset,
                                            controller: _controllers[field]!,
                                            enabled: !state.saving,
                                            list: field == MetadataField.authors,
                                            clearWhenEmpty:
                                                field.canClear && field != MetadataField.authors,
                                            hint: field == MetadataField.authors
                                                ? t.library.metadataEditor.listHint
                                                : null,
                                            onChanged: (value) => cubit.change(field, value),
                                            onReset: () => _resetField(field),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.m),
                                child: Column(
                                  spacing: AppSpacing.m,
                                  children: [
                                    for (final (field, label) in [
                                      (MetadataField.genres, t.library.metadataEditor.genres),
                                      (
                                        MetadataField.categories,
                                        t.library.metadataEditor.categories,
                                      ),
                                    ])
                                      MetadataEditorField(
                                        label: label,
                                        resetTooltip: t.library.metadataEditor.reset,
                                        controller: _controllers[field]!,
                                        enabled: !state.saving,
                                        list: true,
                                        hint: t.library.metadataEditor.listHint,
                                        onChanged: (value) => cubit.change(field, value),
                                        onReset: () => _resetField(field),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (state.invalid) SaText(t.library.metadataEditor.invalid),
                            if (state.failure != null || state.unexpectedFailure)
                              SaText(
                                state.failure?.toMessage(t).description ??
                                    t.library.metadataEditor.failed,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      );
    },
  );
}
