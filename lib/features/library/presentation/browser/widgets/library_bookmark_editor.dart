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
    required this.order,
    this.bookmark,
    super.key,
  });

  /// Existing dictionary projection, or null for creation.
  final LibraryBookmark? bookmark;

  /// Initial ordering of a newly created bookmark.
  final int order;

  @override
  State<LibraryBookmarkEditor> createState() => _LibraryBookmarkEditorState();
}

class _LibraryBookmarkEditorState extends State<LibraryBookmarkEditor> {
  late final _name = TextEditingController(text: widget.bookmark?.nameOverride ?? '');
  late Color _color = Color(widget.bookmark?.argb ?? BuiltinBookmark.reading.initialArgb);
  late BookmarkIcon _icon = widget.bookmark?.iconKey ?? BookmarkIcon.book;
  late bool _builtinName =
      widget.bookmark?.builtinKey != null && widget.bookmark?.nameOverride == null;
  final _session = Object();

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
        order: widget.order,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      final mutation = state.mutation;
      if (!identical(mutation.session, _session)) return;
      if (mutation is BookmarkMutation$Success) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      } else if (mutation is BookmarkMutation$Failure) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: Translations.of(context).library.errors.saveBookmark,
        );
      }
    },
    builder: (context, state) {
      final saving = state.mutation is BookmarkMutation$Pending;
      final t = Translations.of(context);
      return SaAdaptiveSurface(
        title: widget.bookmark == null ? t.library.editor.create : t.library.editor.edit,
        closeLabel: t.common.close,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.m,
          children: [
            SaTextField(
              controller: _name,
              labelText: t.library.editor.name,
              hintText: _builtinName ? widget.bookmark?.i18n(t) : null,
              enabled: !saving,
              onChanged: (_) => setState(() => _builtinName = false),
            ),
            if (widget.bookmark?.builtinKey != null)
              SaTextButton(
                onPressed: saving
                    ? null
                    : () => setState(() {
                        _builtinName = true;
                        _name.clear();
                      }),
                child: SaText(t.library.editor.resetName),
              ),
            SaListTile(
              leading: SizedBox.square(
                dimension: 32,
                child: Center(
                  child: SaIcon(
                    icon: _icon.icon,
                    color: _color,
                  ),
                ),
              ),
              title: SaText(t.library.editor.changeIcon),
              tileColor: Colors.transparent,
              enabled: !saving,
              onTap: _pickIcon,
            ),
            SaListTile(
              leading: DecoratedBox(
                decoration: BoxDecoration(
                  color: _color,
                  borderRadius: BorderRadius.circular(AppRadius.s),
                ),
                child: const SizedBox.square(dimension: 32),
              ),
              title: SaText(t.library.editor.changeColor),
              tileColor: Colors.transparent,
              enabled: !saving,
              onTap: _pickColor,
            ),
          ],
        ),
        actions: [
          SaTextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: SaText(t.common.cancel),
          ),
          SaTextButton(
            onPressed: saving || (!_builtinName && _name.text.trim().isEmpty) ? null : _save,
            child: SaText(t.common.save),
          ),
        ],
      );
    },
  );
}
