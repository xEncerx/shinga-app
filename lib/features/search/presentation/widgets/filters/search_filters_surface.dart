import 'package:material_ui/material_ui.dart';
import 'package:shinga/domain/failures/app_failure.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/search_filters.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Opens immediately and owns schema loading, retry and the isolated draft.
class SearchFiltersSurface extends StatefulWidget {
  /// Keeps a loading state visible while the application acquires declarations.
  const SearchFiltersSurface({
    required this.loadSchema,
    required this.applied,
    required this.initialDefaults,
    required this.onReady,
    super.key,
  });

  /// Acquires cached declarations or requests them on a cache miss.
  final Future<SourceResult<CatalogSearchSchema>> Function() loadSchema;

  /// Input snapshot captured when the modal was opened.
  final CatalogSearchInput applied;

  /// Whether defaults may initialize this first successful draft.
  final bool initialDefaults;

  /// Marks successful form initialization without treating a failure as an edit.
  final VoidCallback onReady;

  @override
  State<SearchFiltersSurface> createState() => _SearchFiltersSurfaceState();
}

class _SearchFiltersSurfaceState extends State<SearchFiltersSurface> {
  late Future<SourceResult<CatalogSearchSchema>> _request = _load();

  Future<SourceResult<CatalogSearchSchema>> _load() async {
    final result = await widget.loadSchema();
    if (mounted && result is SourceSuccess<CatalogSearchSchema>) widget.onReady();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return FutureBuilder<SourceResult<CatalogSearchSchema>>(
      future: _request,
      builder: (_, snapshot) {
        final result = snapshot.data;
        if (snapshot.connectionState == ConnectionState.done &&
            result is SourceSuccess<CatalogSearchSchema>) {
          return SearchFilters(
            schema: result.value,
            applied: widget.applied,
            initialDefaults: widget.initialDefaults,
          );
        }
        final failure = switch (snapshot.data) {
          SourceFailure<CatalogSearchSchema>(:final reason) => reason,
          _ =>
            snapshot.hasError
                ? snapshot.error is AppFailure
                      ? snapshot.error! as AppFailure
                      : const UnknownFailure()
                : const SearchSchemaUnsupported(),
        };
        return SaAdaptiveSurface(
          title: t.search.filters.title,
          closeLabel: t.common.close,
          content: snapshot.connectionState != ConnectionState.done
              ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
              : SaStateMessage.error(
                  title: t.search.filters.unavailable,
                  description: failure.toMessage().description,
                  buttonText: t.common.retry,
                  onPressed: () => setState(() => _request = _load()),
                  compact: true,
                ),
        );
      },
    );
  }
}
