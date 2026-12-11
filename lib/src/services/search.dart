part of '../client.dart';

/// Search-specific filters, facets, and pagination.
final class AnythinkSearchQuery {
  /// Builds a query and copies the entity, sort, and facet inputs.
  AnythinkSearchQuery(
    this.text, {
    Iterable<String> entities = const [],
    this.filterExpression,
    Iterable<String> sort = const [],
    Iterable<String> facets = const [],
    this.highlight = false,
    this.page = 1,
    this.pageSize,
  }) : entities = List.unmodifiable(entities),
       sort = List.unmodifiable(sort),
       facets = List.unmodifiable(facets);

  /// Searches for text or a field-specific expression such as `title:espresso`.
  /// Use `*` to match everything.
  final String text;

  /// Entity API names to search. An empty list leaves the scope to the server.
  final List<String> entities;

  /// An Anythink search expression, using the search engine's filter grammar.
  final String? filterExpression;

  /// Search expressions such as `created_at:desc`.
  final List<String> sort;

  /// Fields whose matching values the server should count.
  final List<String> facets;

  /// Requests formatted matches in each result's raw data.
  final bool highlight;

  /// One-based results page.
  final int page;

  /// Results per page, from 1 to 100. Omit it to use the server's default.
  final int? pageSize;

  Map<String, String> _query() => {
    ..._pageQuery(page, pageSize, max: 100),
    'q': text,
    if (entities.isNotEmpty) 'e': entities.join(','),
    'fl': ?filterExpression,
    if (sort.isNotEmpty) 's': sort.join(','),
    if (facets.isNotEmpty) 'f': facets.join(','),
    if (highlight) 'hl': 'true',
  };
}

/// An indexed record with search metadata and project-specific fields.
final class AnythinkSearchHit {
  AnythinkSearchHit._(AnythinkJson json)
    : id = switch (json['id']) {
        final String id => id,
        final int id => '$id',
        _ => throw const FormatException('Invalid search hit ID.'),
      },
      entity = json['__entity'] as String,
      name = json['__name'] as String?,
      data = _raw(json);

  /// The index's record identifier, normalized to a string.
  final String id;

  /// API name of the entity that owns the hit.
  final String entity;

  /// Record name, when the server includes it.
  final String? name;

  /// Raw search-specific fields, including any highlighted text. Treat
  /// highlighted text as untrusted display data.
  final AnythinkJson data;
}

/// A page of search hits with optional facet counts grouped by field and value.
final class AnythinkSearchResult {
  AnythinkSearchResult._(AnythinkJson json, int page)
    : hits = AnythinkPage._parse(json, AnythinkSearchHit._, page),
      facets = _facets(json['facet_distribution']);

  /// Search hits and pagination metadata from this request.
  final AnythinkPage<AnythinkSearchHit> hits;

  /// Counts by field and value when the server provides facets.
  final Map<String, Map<String, int>>? facets;

  static Map<String, Map<String, int>>? _facets(Object? value) {
    if (value == null) return null;
    return Map.unmodifiable(
      _object(value).map(
        (field, counts) => MapEntry(
          field,
          Map<String, int>.unmodifiable(
            _object(
              counts,
            ).map((label, count) => MapEntry(label, count as int)),
          ),
        ),
      ),
    );
  }
}

/// Search across indexed entities as a project user or anonymous reader.
final class AnythinkSearch {
  AnythinkSearch._(this._client);
  final AnythinkClient _client;

  /// Runs [query] as the current user by default.
  ///
  /// With [isPublic], the SDK sends no bearer and searches the project's
  /// publicly searchable fields. Signed-in results can contain fewer items
  /// than the requested page size when row-level security removes matches.
  Future<AnythinkSearchResult> query(
    AnythinkSearchQuery query, {
    bool isPublic = false,
  }) async {
    final response = await _client._request(
      AnythinkMethod.get,
      ['search', if (isPublic) 'public'],
      authMode: isPublic
          ? AnythinkAuthMode.anonymous
          : AnythinkAuthMode.signedIn,
      query: query._query(),
    );
    return _decode(
      response,
      (json) => AnythinkSearchResult._(_object(json), query.page),
    );
  }

  /// Looks up indexed records similar to the selected source record.
  ///
  /// Set [isPublic] to use the anonymous similarity endpoint.
  Future<List<AnythinkSearchHit>> similar(
    String entity,
    int recordId, {
    int limit = 10,
    bool isPublic = false,
  }) async {
    _nonBlank(entity, 'entity');
    final response = await _client._request(
      AnythinkMethod.get,
      ['search', if (isPublic) 'public', 'similar'],
      authMode: isPublic
          ? AnythinkAuthMode.anonymous
          : AnythinkAuthMode.signedIn,
      query: {
        'e': entity,
        'id': '${_positive(recordId, 'recordId')}',
        'limit': '${_positive(limit, 'limit')}',
      },
    );
    return _decode(response, (json) => _objects(json, AnythinkSearchHit._));
  }
}
