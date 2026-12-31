import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/library/presentation/browser/state/state.dart';
import 'package:shinga/features/library/presentation/browser/widgets/library_bookmark_icon_dialog.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A dismissible local draft with a single atomic presentation publication.
final class LibraryBookmarkEditor extends StatefulWidget {
  /// Null edits a new custom bookmark; builtins can reset their localized name.
  const LibraryBookmarkEditor({
    this.bookmark,
    super.key,
  });

  /// Existing dictionary projection, or null for creation.
  final LibraryBookmark? bookmark;

  @override
  State<LibraryBookmarkEditor> createState() => _LibraryBookmarkEditorState();
}

class _LibraryBookmarkEditorState extends State<LibraryBookmarkEditor> {
  late final _name = TextEditingController(text: widget.bookmark?.nameOverride);
  late Color _color = Color(widget.bookmark?.argb ?? BuiltinBookmark.reading.argb);
  late BookmarkIcon _icon = widget.bookmark?.iconKey ?? BookmarkIcon.book;
  late bool _builtinName =
      widget.bookmark?.builtinKey != null && widget.bookmark?.nameOverride == null;
  final _session = Object();
  final _deleteSession = Object();
  bool _edited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final automatic = widget.bookmark?.builtinKey?.i18n(context.t);
    if (_builtinName && automatic != null && automatic != _name.text) _name.text = automatic;
  }

  Future<void> _confirmDelete() {
    final owner = context.read<BookmarkManagerCubit>();
    return showSaAdaptiveSurface<void>(
      context: context,
      barrierLabel: context.t.common.close,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: _DeleteBookmark(bookmark: widget.bookmark!, session: _deleteSession),
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickColor() async {
    if (context.read<BookmarkManagerCubit>().state.mutation is BookmarkMutation$Pending) return;
    final t = Translations.of(context);
    final color = await showSaColorPickerDialog(
      context: context,
      initialColor: _color,
      title: t.library.editor.color,
      cancelLabel: t.common.cancel,
      confirmLabel: t.common.ok,
    );
    if (!mounted || color == null) return;
    setState(() => _color = color);
  }

  Future<void> _pickIcon() async {
    if (context.read<BookmarkManagerCubit>().state.mutation is BookmarkMutation$Pending) return;
    final icon = await showDialog<BookmarkIcon>(
      context: context,
      builder: (_) => LibraryBookmarkIconDialog(selectedIcon: _icon),
    );
    if (!mounted || icon == null) return;
    setState(() => _icon = icon);
  }

  void _save() {
    if (!_builtinName && _name.text.trim().isEmpty) return;
    unawaited(
      context.read<BookmarkManagerCubit>().save(
        _session,
        bookmark: widget.bookmark,
        name: _builtinName ? null : _name.text,
        argb: _color.toARGB32(),
        icon: _icon,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      final mutation = state.mutation;
      if (mutation is BookmarkMutation$Success &&
          (identical(mutation.session, _session) || identical(mutation.session, _deleteSession))) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      }
    },
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is BookmarkMutation$Pending;
      final t = context.t;
      final editorT = t.library.editor;
      final commonT = t.common;
      final bookmark = widget.bookmark;
      final automatic = bookmark?.builtinKey?.i18n(t);
      final blank = _name.text.trim().isEmpty;
      return SaAdaptiveSurface(
        title: bookmark == null ? editorT.create : editorT.edit,
        closeLabel: commonT.close,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s12,
          children: [
            SaCard(
              child: Row(
                spacing: AppSpacing.s12,
                children: [
                  SizedBox.square(
                    dimension: 52,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        SaIconButton.tonal(
                          tooltip: editorT.changeIcon,
                          icon: _icon.icon,
                          style: ButtonStyle(
                            iconColor: WidgetStatePropertyAll(_color),
                            backgroundColor: WidgetStatePropertyAll(context.colors.surface),
                          ),
                          onPressed: saving ? null : _pickIcon,
                        ),
                        PositionedDirectional(
                          bottom: 0,
                          end: 0,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.colors.surfaceContainerHighest,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.s4),
                                child: SaIcon(
                                  icon: AppIcons.edit,
                                  size: 12,
                                  color: context.colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      label: editorT.name,
                      child: SaTextField(
                        controller: _name,
                        hintText: editorT.name,
                        enabled: !saving,
                        errorText: _edited && blank ? editorT.required : null,
                        onChanged: (value) => setState(() {
                          _edited = true;
                          _builtinName = value == automatic;
                        }),
                        suffixIcon: automatic == null || _builtinName
                            ? null
                            : SaIconButton.standard(
                                icon: const SaIconSource.huge(HugeIconsStrokeRounded.undo03),
                                tooltip: editorT.resetName,
                                onPressed: saving
                                    ? null
                                    : () => setState(() {
                                        _builtinName = true;
                                        _name.text = automatic;
                                      }),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SaText(editorT.color, style: AppTextStyle.labelLarge),
            _BookmarkPalette(
              selected: _color,
              enabled: !saving,
              onChanged: (value) => setState(() => _color = value),
              onCustom: _pickColor,
            ),
            if (bookmark != null && bookmark.builtinKey == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SaButton.text(
                  tone: SaButtonTone.destructive,
                  onPressed: saving ? null : _confirmDelete,
                  label: SaText(t.library.manager.deleteTitle),
                ),
              ),
            if (mutation is BookmarkMutation$Failure && identical(mutation.session, _session))
              Semantics(
                liveRegion: true,
                child: SaText(
                  t.library.errors.saveBookmark,
                  style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                ),
              ),
          ],
        ),
        actions: [
          SaButton.text(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            label: SaText(commonT.cancel),
          ),
          SaButton.filled(
            isLoading: saving && identical(mutation.session, _session),
            onPressed: saving || blank ? null : _save,
            label: SaText(commonT.save),
          ),
        ],
      );
    },
  );
}

class _BookmarkPalette extends StatelessWidget {
  const _BookmarkPalette({
    required this.selected,
    required this.enabled,
    required this.onChanged,
    required this.onCustom,
  });

  final Color selected;
  final bool enabled;
  final ValueChanged<Color> onChanged;
  final VoidCallback onCustom;

  static final List<Color> _presets = [
    for (final bookmark in BuiltinBookmark.values) Color(bookmark.argb),
    for (final swatch in [Colors.deepPurple, Colors.teal]) Color(swatch.toARGB32()),
  ];

  @override
  Widget build(BuildContext context) {
    final editorT = context.t.library.editor;
    return Wrap(
      spacing: AppSpacing.s4,
      runSpacing: AppSpacing.s4,
      children: [
        for (final color in [..._presets, if (!_presets.contains(selected)) selected])
          SaColorSwatch(
            color: color,
            selected: color == selected,
            label:
                '${editorT.color} #${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
            onTap: enabled ? () => onChanged(color) : null,
          ),
        SizedBox.square(
          dimension: 48,
          child: SaIconButton.outlined(
            tooltip: editorT.changeColor,
            icon: AppIcons.add,
            onPressed: enabled ? onCustom : null,
          ),
        ),
      ],
    );
  }
}

class _DeleteBookmark extends StatefulWidget {
  const _DeleteBookmark({required this.bookmark, required this.session});

  final LibraryBookmark bookmark;
  final Object session;

  @override
  State<_DeleteBookmark> createState() => _DeleteBookmarkState();
}

class _DeleteBookmarkState extends State<_DeleteBookmark> {
  late String _destination =
      context
          .read<BookmarkManagerCubit>()
          .state
          .items
          .where((item) => item.id != widget.bookmark.id)
          .firstOrNull
          ?.id ??
      '';

  void _delete() => unawaited(
    context.read<BookmarkManagerCubit>().remove(
      widget.session,
      widget.bookmark.id,
      _destination.isEmpty ? null : _destination,
    ),
  );

  @override
  Widget build(BuildContext context) => BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      final mutation = state.mutation;
      if (mutation is BookmarkMutation$Success && identical(mutation.session, widget.session)) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      }
    },
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is BookmarkMutation$Pending;
      final t = context.t;
      final managerT = t.library.manager;
      final commonT = t.common;
      final destinations = state.items.where((item) => item.id != widget.bookmark.id);
      final valid = _destination.isEmpty || destinations.any((item) => item.id == _destination);
      return SaAdaptiveSurface(
        title: managerT.deleteTitle,
        closeLabel: commonT.close,
        content: Column(
          spacing: AppSpacing.s12,
          children: [
            SaText(widget.bookmark.i18n(t), style: AppTextStyle.titleSmall),
            SaText(managerT.deleteDescription, style: AppTextStyle.bodyMedium),
            SaDropdown<String>(
              value: _destination,
              labelText: managerT.destination,
              items: [
                SaDropdownItem(value: '', label: SaText(commonT.none)),
                for (final bookmark in destinations)
                  SaDropdownItem(value: bookmark.id, label: SaText(bookmark.i18n(t))),
              ],
              onChanged: saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _destination = value);
                    },
            ),
            if (mutation is BookmarkMutation$Failure && identical(mutation.session, widget.session))
              Semantics(
                liveRegion: true,
                child: SaText(
                  t.library.errors.delete,
                  style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                ),
              ),
          ],
        ),
        actions: [
          SaButton.text(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            label: SaText(commonT.cancel),
          ),
          SaButton.text(
            tone: SaButtonTone.destructive,
            isLoading: saving,
            onPressed: saving || !valid ? null : _delete,
            label: SaText(commonT.delete),
          ),
        ],
      );
    },
  );
}
