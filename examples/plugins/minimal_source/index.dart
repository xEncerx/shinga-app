import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

/// A deterministic catalog provider demonstrating local search without HTTP.
final class SourceProvider extends SourceProviderBase {
  @override
  Future<SourceSearchSchema> getSearchSchema() async => _SearchDeclarations().schema;

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final declarations = _SearchDeclarations();
    try {
      SearchSchemaValidator.validateRequest(declarations.schema, request);
    } on SearchSelectionException {
      throw const SourceInvalidRequestException();
    }
    final parameters = <String, String>{};
    if (request.query != null) {
      parameters['q'] = request.query!;
    }
    final author = declarations.author.read(request);
    final chapters = declarations.chapters.read(request);
    final completed = declarations.completed.read(request);
    final edition = declarations.edition.read(request);
    final tags = declarations.tags.read(request);
    final allTags = declarations.allTags.read(request);
    final years = declarations.years.read(request);
    if (author != null) {
      parameters['by'] = author.value;
    }
    if (chapters != null) {
      parameters['chapters_from'] = chapters.value.toString();
    }
    if (completed != null) {
      parameters['finished'] = completed.value ? '1' : '0';
    }
    if (edition != null) {
      parameters['edition'] = _editionParameter(edition.optionId);
    }
    if (tags != null) {
      if (tags.included.isNotEmpty) {
        parameters['tags_any'] = tags.included.map(_tagParameter).join(',');
      }
      if (tags.excluded.isNotEmpty) {
        parameters['tags_not'] = tags.excluded.map(_tagParameter).join(',');
      }
    }
    if (allTags != null) {
      if (allTags.included.isNotEmpty) {
        parameters['tags_all'] = allTags.included.map(_tagParameter).join(',');
      }
      if (allTags.excluded.isNotEmpty) {
        parameters['tags_all_not'] = allTags.excluded.map(_tagParameter).join(',');
      }
    }
    if (years != null) {
      if (years.min != null) parameters['year_from'] = years.min!.toString();
      if (years.max != null) parameters['year_to'] = years.max!.toString();
    }
    if (request.sort != null) {
      parameters['order'] = request.sort!.id == 'chapters' ? 'chapter_count' : 'name';
      parameters['direction'] = request.sort!.direction == SourceSortDirection.ascending
          ? 'asc'
          : 'desc';
    }
    final siteUri = Uri.https('example.com', '/catalog', parameters).toString();
    var offset = 0;
    if (request.continuation != null) {
      final cursor = request.continuation! as Map<String, Object?>;
      if (cursor['uri'] != siteUri) {
        throw const SourceInvalidRequestException();
      }
      offset = cursor['offset']! as int;
    }
    final matches = <_CatalogTitle>[];
    for (final title in _catalog()) {
      if (request.query != null &&
          !title.name.toLowerCase().contains(request.query!.toLowerCase())) {
        continue;
      }
      if (author != null && !title.author.toLowerCase().contains(author.value.toLowerCase())) {
        continue;
      }
      if (chapters != null && title.chapters < chapters.value) {
        continue;
      }
      if (completed != null && title.completed != completed.value) {
        continue;
      }
      if (edition != null && title.edition != edition.optionId) {
        continue;
      }
      if (tags != null) {
        if (!_matchesTags(title.tags, tags)) {
          continue;
        }
      }
      if (allTags != null && !_matchesTags(title.tags, allTags)) {
        continue;
      }
      if (years != null &&
          (years.min != null && title.year < years.min! ||
              years.max != null && title.year > years.max!)) {
        continue;
      }
      matches.add(title);
    }
    if (request.sort != null) {
      matches.sort((left, right) {
        final order = request.sort!.id == 'chapters'
            ? left.chapters.compareTo(right.chapters)
            : left.name.compareTo(right.name);
        return request.sort!.direction == SourceSortDirection.ascending ? order : -order;
      });
    }
    if (offset < 0 || offset > matches.length) {
      throw const SourceInvalidRequestException();
    }
    return SourceSearchResult(
      items: offset == matches.length ? [] : [_catalogPreview(matches[offset])],
      nextContinuation: offset + 1 < matches.length ? {'offset': offset + 1, 'uri': siteUri} : null,
    );
  }

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async {
    final entry = _catalog().firstWhere(
      (title) => title.id == id.value,
      orElse: () => throw const SourceNotFoundException(),
    );
    final preview = _catalogPreview(entry);
    return SourceTitleDetails(
      id: id,
      title: preview.title,
      cover: preview.cover,
      status: preview.status,
      type: _label('Manga'),
      altNames: <LocaleTag, List<String>>{
        _english(): const ['Minimal Source Title'],
      },
      chapters: entry.chapters,
      rating: 8.5,
      releasedAt: DateTime.utc(entry.year),
      genres: [_label('Action')],
      categories: [_label('Full color')],
      authors: const ['Example Author'],
      description: LocalizedText(
        <LocaleTag, String>{_english(): 'A complete Plugin API v1 example.'},
      ),
    );
  }

  @override
  Future<SourceHome> getHome() async {
    return SourceHome([
      SourceHomeSection(
        id: 'latest',
        title: LocalizedText(<LocaleTag, String>{_english(): 'Latest'}),
        kind: SourceHomeSectionKind.latest,
        layout: SourceHomeSectionLayout.carousel,
        items: [_preview()],
      ),
    ]);
  }

  @override
  Future<Uri> getInitialReadUrl(SourceTitleId id) async {
    if (!_catalog().any((title) => title.id == id.value)) {
      throw const SourceNotFoundException();
    }
    return Uri.https('example.com', '/read/${id.value}');
  }
}

LocaleTag _english() => LocaleTag.tryParse('en')!;

SourceTitlePreview _preview() => SourceTitlePreview(
  id: SourceTitleId('minimal-title'),
  title: LocalizedText(<LocaleTag, String>{_english(): 'Minimal Title'}),
  cover: SourceCover(
    thumbnailUrl: Uri.parse('https://example.com/minimal-thumb.jpg'),
  ),
  status: _label('Ongoing'),
);

LocalizedText _label(String text) => LocalizedText({_english(): text});

final class _SearchDeclarations {
  final author = TextField(
    id: 'author',
    label: _label('Author'),
    defaultValue: const TextValue('Example Author'),
  );
  final chapters = NumberField(
    id: 'chapters',
    label: _label('Minimum chapters'),
    min: 0,
    integerOnly: true,
    defaultValue: NumberValue(0),
  );
  final completed = BooleanField(
    id: 'completed',
    label: _label('Completed'),
    defaultValue: const BooleanValue(false),
  );
  final edition = SingleChoiceField(
    id: 'edition',
    label: _label('Edition'),
    options: [
      ChoiceOption(id: 'standard', label: _label('Standard')),
      ChoiceOption(id: 'collector', label: _label('Collector')),
    ],
    defaultValue: SingleChoiceValue('standard'),
  );
  final tags = MultiChoiceField(
    id: 'tags',
    label: _label('Tags (ANY)'),
    defaultPositiveMode: PositiveMatchMode.any,
    allowExclusion: true,
    options: _tagOptions(),
    defaultValue: MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['staff']),
  );
  final allTags = MultiChoiceField(
    id: 'tagsAll',
    label: _label('Tags (ALL)'),
    defaultPositiveMode: PositiveMatchMode.all,
    allowExclusion: true,
    options: _tagOptions(),
  );
  final years = RangeField(
    id: 'years',
    label: _label('Publication years'),
    min: 1900,
    max: 2100,
    integerOnly: true,
    defaultValue: RangeValue(min: 2020, max: 2026),
  );
  late final SourceSearchSchema schema = SourceSearchSchema(
    sections: [
      SearchSection(
        id: 'content',
        label: _label('Content'),
        kind: SearchSectionKind.basic,
        fields: [author, edition, tags, allTags],
      ),
      SearchSection(
        id: 'publication',
        label: _label('Publication'),
        kind: SearchSectionKind.advanced,
        fields: [chapters, completed],
      ),
      SearchSection(
        id: 'period',
        label: _label('Period'),
        kind: SearchSectionKind.advanced,
        fields: [years],
      ),
    ],
    sorts: [
      SortDefinition(
        id: 'chapters',
        label: _label('Chapter count'),
        directions: [SourceSortDirection.ascending, SourceSortDirection.descending],
      ),
      SortDefinition(
        id: 'name',
        label: _label('Title'),
        directions: [SourceSortDirection.ascending],
      ),
    ],
  );
}

List<ChoiceOption> _tagOptions() => [
  ChoiceOption(id: 'action-local', label: _label('Action')),
  ChoiceOption(id: 'staff', label: _label('Staff pick')),
  ChoiceOption(id: 'experimental', label: _label('Experimental')),
];

bool _matchesTags(List<String> actual, MultiChoiceValue selected) {
  for (final id in selected.excluded) {
    if (actual.contains(id)) {
      return false;
    }
  }
  if (selected.included.isEmpty) {
    return true;
  }
  for (final id in selected.included) {
    final matches = actual.contains(id);
    if (selected.positiveMode == PositiveMatchMode.any && matches) {
      return true;
    }
    if (selected.positiveMode == PositiveMatchMode.all && !matches) {
      return false;
    }
  }
  return selected.positiveMode == PositiveMatchMode.all;
}

String _tagParameter(String id) => switch (id) {
  'action-local' => '17',
  'staff' => '91',
  'experimental' => '113',
  _ => throw const SourceInvalidRequestException(),
};

String _editionParameter(String id) => id == 'standard' ? 'regular' : 'deluxe';

final class _CatalogTitle {
  const _CatalogTitle(
    this.id,
    this.name,
    this.author,
    this.chapters,
    this.completed,
    this.edition,
    this.tags,
    this.year,
  );
  final String id;
  final String name;
  final String author;
  final int chapters;
  final bool completed;
  final String edition;
  final List<String> tags;
  final int year;
}

List<_CatalogTitle> _catalog() => const [
  _CatalogTitle('minimal-title', 'Minimal Title', 'Example Author', 12, false, 'standard', [
    'action-local',
    'staff',
  ], 2024),
  _CatalogTitle('second-title', 'Minimal Second Title', 'Example Author', 18, false, 'standard', [
    'action-local',
    'staff',
  ], 2023),
  _CatalogTitle(
    'experimental-title',
    'Minimal Experimental Title',
    'Example Author',
    15,
    false,
    'standard',
    ['action-local', 'staff', 'experimental'],
    2024,
  ),
  _CatalogTitle('other-author', 'Minimal Other Author', 'Other', 14, false, 'standard', [
    'action-local',
    'staff',
  ], 2024),
  _CatalogTitle('short-title', 'Minimal Short Title', 'Example Author', 5, false, 'standard', [
    'action-local',
    'staff',
  ], 2024),
  _CatalogTitle(
    'finished-title',
    'Minimal Finished Title',
    'Example Author',
    16,
    true,
    'standard',
    [
      'action-local',
      'staff',
    ],
    2024,
  ),
  _CatalogTitle(
    'collector-title',
    'Minimal Collector Title',
    'Example Author',
    17,
    false,
    'collector',
    [
      'action-local',
      'staff',
    ],
    2024,
  ),
  _CatalogTitle('old-title', 'Minimal Old Title', 'Example Author', 19, false, 'standard', [
    'action-local',
    'staff',
  ], 2010),
  _CatalogTitle(
    'untagged-title',
    'Minimal Untagged Title',
    'Example Author',
    20,
    false,
    'standard',
    [],
    2024,
  ),
];

SourceTitlePreview _catalogPreview(_CatalogTitle title) => SourceTitlePreview(
  id: SourceTitleId(title.id),
  title: _label(title.name),
  cover: SourceCover(thumbnailUrl: Uri.https('example.com', '/${title.id}-thumb.jpg')),
  status: _label(title.completed ? 'Finished' : 'Ongoing'),
);
