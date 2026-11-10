import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/state/search_schema_controller.dart';
import 'package:shinga/features/search/presentation/widgets/search_filters.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Opens immediately with an independently owned schema-loading process.
class SearchFiltersSurface extends StatelessWidget {
  /// Opens the current applied selections with optional first-draft defaults.
  const SearchFiltersSurface({
    required this.loadSchema,
    required this.applied,
    required this.initialDefaults,
    required this.onReady,
    super.key,
  });

  /// Acquires declarations from the page's borrowed source capability.
  final Future<SourceResult<CatalogSearchSchema>> Function() loadSchema;

  /// Snapshot of explicitly applied selections.
  final CatalogSearchInput applied;

  /// Whether the first draft may use schema defaults.
  final bool initialDefaults;

  /// Called once the declarations are available.
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => SearchSchemaController(loadSchema)..reload(),
    child: BlocConsumer<SearchSchemaController, SearchSchemaState>(
      listenWhen: (_, state) => state.result is SourceSuccess<CatalogSearchSchema>,
      listener: (_, _) => onReady(),
      builder: (context, state) {
        final t = Translations.of(context);
        final result = state.result;
        if (result is SourceSuccess<CatalogSearchSchema>) {
          return SearchFilters(
            schema: result.value,
            applied: applied,
            initialDefaults: initialDefaults,
          );
        }
        final failure = switch (result) {
          SourceFailure<CatalogSearchSchema>(:final reason) => reason,
          _ => state.unexpected ? const UnknownFailure() : const SearchSchemaUnsupported(),
        };
        return SaAdaptiveSurface(
          title: t.search.filters.title,
          closeLabel: t.common.close,
          content: state.loading
              ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
              : SaStateMessage.error(
                  title: t.search.filters.unavailable,
                  description: failure.toMessage(t).description,
                  buttonText: t.common.retry,
                  onPressed: context.read<SearchSchemaController>().reload,
                  compact: true,
                ),
        );
      },
    ),
  );
}
