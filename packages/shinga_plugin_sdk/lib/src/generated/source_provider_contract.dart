// Generated from SourceProviderBase by tool/generate_sdk_source.dart.

/// Structural value categories used by the source method codecs.
enum SourceProviderValueKind {
  /// The `none` contract value.
  none,

  /// The `searchSchema` contract value.
  searchSchema,

  /// The `searchRequest` contract value.
  searchRequest,

  /// The `searchResult` contract value.
  searchResult,

  /// The `titleId` contract value.
  titleId,

  /// The `titleDetails` contract value.
  titleDetails,

  /// The `home` contract value.
  home,

  /// The `uri` contract value.
  uri,
}

/// Parent-derived source method identities and signature descriptors.
enum SourceProviderMethod {
  /// The `getSearchSchema` declaration in SourceProviderBase.
  getSearchSchema(
    'getSearchSchema',
    true,
    SourceProviderValueKind.none,
    SourceProviderValueKind.searchSchema,
    'Future<SourceSearchSchema>',
    [],
  ),

  /// The `search` declaration in SourceProviderBase.
  search(
    'search',
    true,
    SourceProviderValueKind.searchRequest,
    SourceProviderValueKind.searchResult,
    'Future<SourceSearchResult>',
    ['SourceSearchRequest'],
  ),

  /// The `getTitle` declaration in SourceProviderBase.
  getTitle(
    'getTitle',
    true,
    SourceProviderValueKind.titleId,
    SourceProviderValueKind.titleDetails,
    'Future<SourceTitleDetails>',
    ['SourceTitleId'],
  ),

  /// The `getHome` declaration in SourceProviderBase.
  getHome(
    'getHome',
    false,
    SourceProviderValueKind.none,
    SourceProviderValueKind.home,
    'Future<SourceHome>',
    [],
  ),

  /// The `getInitialReadUrl` declaration in SourceProviderBase.
  getInitialReadUrl(
    'getInitialReadUrl',
    false,
    SourceProviderValueKind.titleId,
    SourceProviderValueKind.uri,
    'Future<Uri>',
    ['SourceTitleId'],
  );

  const SourceProviderMethod(
    this.id,
    this.isRequired,
    this.parameterKind,
    this.resultKind,
    this.returnType,
    this.parameterTypes,
  );

  /// The exact parent method identity.
  final String id;

  /// Whether the parent declaration requires an author implementation.
  final bool isRequired;

  /// The structural input selected by the parent signature.
  final SourceProviderValueKind parameterKind;

  /// The structural output selected by the parent signature.
  final SourceProviderValueKind resultKind;

  /// The canonical parent return type.
  final String returnType;

  /// The immutable canonical parent parameter types.
  final List<String> parameterTypes;

  /// Resolves an exact parent method identity.
  static SourceProviderMethod? fromId(String id) {
    for (final method in values) {
      if (method.id == id) return method;
    }
    return null;
  }
}
