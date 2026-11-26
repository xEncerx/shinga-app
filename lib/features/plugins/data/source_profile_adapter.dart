part of 'plugin_application.dart';

// Native SDK values are projected into application-owned catalog models here.
abstract final class _SourceProfileAdapter {
  static const Map<PluginSourceMethod, String> _methodNames = {
    PluginSourceMethod.home: 'getHome',
    PluginSourceMethod.searchSchema: 'getSearchSchema',
    PluginSourceMethod.search: 'search',
    PluginSourceMethod.title: 'getTitle',
    PluginSourceMethod.initialReadUrl: 'getInitialReadUrl',
  };

  static final Map<String, PluginSourceMethod> _domainMethods = {
    for (final entry in _methodNames.entries) entry.value: entry.key,
  };

  static String methodName(PluginSourceMethod method) => _methodNames[method]!;

  static PluginSourceMethod methodForRun(PluginRunRequest request) => switch (request) {
    PluginRunHome() => PluginSourceMethod.home,
    PluginRunSearchSchema() => PluginSourceMethod.searchSchema,
    PluginRunSearch() => PluginSourceMethod.search,
    PluginRunTitle() => PluginSourceMethod.title,
    PluginRunInitialReadUrl() => PluginSourceMethod.initialReadUrl,
  };

  static List<PluginMethodDescriptor> descriptors(PluginExecutableArtifact artifact) => [
    for (final name in artifact.profile.apiAdapter.methodNames)
      if (_domainMethods[name] case final method?)
        PluginMethodDescriptor(
          method,
          native.sourceProviderMethods[name]!.isRequired,
          native.sourceProviderMethods[name]!.returnType,
          native.sourceProviderMethods[name]!.parameterTypes,
        ),
  ];

  static Uri initialReadUrl(Object? value) => value! as Uri;

  static sdk.SearchValue encodeValue(CatalogSearchValue value) => switch (value) {
    CatalogTextValue(:final value) => sdk.TextValue(value),
    CatalogNumberValue(:final value) => sdk.NumberValue(value),
    CatalogBooleanValue(:final value) => sdk.BooleanValue(value),
    CatalogSingleChoiceValue(:final optionId) => sdk.SingleChoiceValue(optionId),
    CatalogMultiChoiceValue(:final included, :final excluded, :final positiveMode) =>
      sdk.MultiChoiceValue(
        positiveMode: sdk.PositiveMatchMode.values.byName(positiveMode.name),
        included: included,
        excluded: excluded,
      ),
    CatalogRangeValue(:final min, :final max) => sdk.RangeValue(min: min, max: max),
  };

  static CatalogSearchValue decodeValue(sdk.SearchValue value) => switch (value) {
    sdk.TextValue(:final value) => CatalogTextValue(value),
    sdk.NumberValue(:final value) => CatalogNumberValue(value),
    sdk.BooleanValue(:final value) => CatalogBooleanValue(value),
    sdk.SingleChoiceValue(:final optionId) => CatalogSingleChoiceValue(optionId),
    sdk.MultiChoiceValue(:final included, :final excluded, :final positiveMode) =>
      CatalogMultiChoiceValue(
        positiveMode: CatalogPositiveMode.values.byName(positiveMode.name),
        included: included,
        excluded: excluded,
      ),
    sdk.RangeValue(:final min, :final max) => CatalogRangeValue(min: min, max: max),
  };

  static void requireInput(CatalogSearchInput input) {
    try {
      request(input, null);
    } on Object {
      throw const SearchInputInvalid();
    }
  }

  static sdk.SourceSearchRequest request(CatalogSearchInput input, Object? continuation) =>
      sdk.SourceSearchRequest(
        query: input.query,
        values: {for (final entry in input.values.entries) entry.key: encodeValue(entry.value)},
        sort: input.sort == null
            ? null
            : sdk.SourceSortSelection(
                id: input.sort!.id,
                direction: sdk.SourceSortDirection.values.byName(input.sort!.direction.name),
              ),
        continuation: continuation,
      );

  static CatalogCover? cover(sdk.SourceCover? value) => value == null
      ? null
      : CatalogCover(originalUrl: value.originalUrl, thumbnailUrl: value.thumbnailUrl);

  static CatalogTitlePreview preview(SourceReference source, sdk.SourceTitlePreview value) =>
      CatalogTitlePreview(
        reference: SourceTitleReference(source, value.id.value),
        title: value.title,
        cover: cover(value.cover),
        status: value.status,
      );

  static CatalogTitleDetails title(SourceReference source, Object? result) {
    final value = result! as sdk.SourceTitleDetails;
    return CatalogTitleDetails(
      preview: CatalogTitlePreview(
        reference: SourceTitleReference(source, value.id.value),
        title: value.title,
        cover: cover(value.cover),
        status: value.status,
      ),
      type: value.type,
      altNames: value.altNames,
      chapters: value.chapters,
      views: value.views,
      volumes: value.volumes,
      favorites: value.favorites,
      rating: value.rating,
      scoredBy: value.scoredBy,
      releasedAt: value.releasedAt,
      endedAt: value.endedAt,
      genres: value.genres,
      categories: value.categories,
      authors: value.authors,
      description: value.description,
    );
  }

  static CatalogHome home(SourceReference source, Object? result) => CatalogHome([
    for (final value in (result! as sdk.SourceHome).sections)
      CatalogHomeSection(
        id: value.id,
        title: value.title,
        kind: CatalogHomeKind.values.byName(value.kind.name),
        layout: CatalogHomeLayout.values.byName(value.layout.name),
        items: value.items.map((item) => preview(source, item)).toList(),
      ),
  ]);

  static _Schema schema(Object? result) {
    final native = result! as sdk.SourceSearchSchema;
    return _Schema(
      native,
      CatalogSearchSchema(
        sections: [
          for (final section in native.sections)
            CatalogSearchSection(
              id: section.id,
              label: section.label,
              advanced: section.kind == sdk.SearchSectionKind.advanced,
              fields: section.fields.map(field).toList(),
            ),
        ],
        sorts: [
          for (final sort in native.sorts)
            CatalogSortDefinition(
              sort.id,
              sort.label,
              sort.directions
                  .map((direction) => CatalogSortDirection.values.byName(direction.name))
                  .toList(),
            ),
        ],
      ),
    );
  }

  static CatalogSearchField field(sdk.SearchField value) {
    final kind = switch (value) {
      sdk.TextField() => CatalogSearchFieldKind.text,
      sdk.NumberField() => CatalogSearchFieldKind.number,
      sdk.BooleanField() => CatalogSearchFieldKind.boolean,
      sdk.SingleChoiceField() => CatalogSearchFieldKind.singleChoice,
      sdk.MultiChoiceField() => CatalogSearchFieldKind.multiChoice,
      sdk.RangeField() => CatalogSearchFieldKind.range,
    };
    final options = switch (value) {
      sdk.SingleChoiceField(:final options) || sdk.MultiChoiceField(:final options) => options,
      _ => const <sdk.ChoiceOption>[],
    };
    final bounds = switch (value) {
      sdk.NumberField(:final min, :final max, :final integerOnly) ||
      sdk.RangeField(:final min, :final max, :final integerOnly) => (min, max, integerOnly),
      _ => (null, null, false),
    };
    return CatalogSearchField(
      id: value.id,
      label: value.label,
      kind: kind,
      defaultValue: value.defaultValue == null ? null : decodeValue(value.defaultValue!),
      min: bounds.$1,
      max: bounds.$2,
      integerOnly: bounds.$3,
      options: options.map((option) => CatalogChoiceOption(option.id, option.label)).toList(),
      allowExclusion: value is sdk.MultiChoiceField && value.allowExclusion,
      defaultPositiveMode: value is sdk.MultiChoiceField
          ? CatalogPositiveMode.values.byName(value.defaultPositiveMode.name)
          : null,
      positiveModes: value is sdk.MultiChoiceField
          ? value.positiveModes.map((mode) => CatalogPositiveMode.values.byName(mode.name)).toList()
          : const [],
    );
  }

  static _SearchPage page(SourceReference source, Object? result) {
    final value = result! as sdk.SourceSearchResult;
    return _SearchPage(
      value.items.map((item) => preview(source, item)).toList(),
      value.nextContinuation,
    );
  }

  static SearchSelectionFailure? validate(
    _Schema schema,
    CatalogSearchInput input,
    Object? continuation,
  ) {
    try {
      sdk.SearchSchemaValidator.validateRequest(schema.native, request(input, continuation));
      return null;
    } on sdk.SearchSelectionException catch (error) {
      return switch (error.reason) {
        sdk.SearchSelectionReason.unknownField => SearchUnknownField(error.fieldId!),
        sdk.SearchSelectionReason.wrongType => SearchWrongValueType(error.fieldId!),
        sdk.SearchSelectionReason.outOfBounds => SearchValueOutOfBounds(error.fieldId!),
        sdk.SearchSelectionReason.textTooLong => SearchTextTooLong(error.fieldId!),
        sdk.SearchSelectionReason.unknownOption => SearchUnknownOption(
          error.fieldId!,
          error.optionId!,
        ),
        sdk.SearchSelectionReason.exclusionDisabled => SearchExclusionDisabled(error.fieldId!),
        sdk.SearchSelectionReason.unsupportedPositiveMode => SearchPositiveModeUnsupported(
          error.fieldId!,
        ),
        sdk.SearchSelectionReason.unknownSort => SearchUnknownSort(error.sortId!),
        sdk.SearchSelectionReason.unsupportedDirection => SearchDirectionUnsupported(error.sortId!),
      };
    }
  }
}

final class _Schema {
  const _Schema(this.native, this.domain);
  final sdk.SourceSearchSchema native;
  final CatalogSearchSchema domain;
}

final class _SearchPage {
  _SearchPage(this.items, this.continuation);
  final List<CatalogTitlePreview> items;
  final Object? continuation;
}
