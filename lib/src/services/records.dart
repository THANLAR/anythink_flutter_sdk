part of '../client.dart';

/// A reusable binding between a project entity name and an app's model.
///
/// Keep these alongside the models that decode the entity's projections.
final class AnythinkRecordSchema<T> {
  /// Binds an entity's API name to the application's record decoder.
  const AnythinkRecordSchema(this.entity, {required this.decode});

  /// The entity's API name.
  final String entity;

  /// Decodes one record. Handle omitted fields if your app uses projections.
  final T Function(AnythinkJson) decode;
}

/// A reusable field name with the application's expected filter value type.
///
/// Use [name] for projection and sorting. Declare a wire scalar type such as
/// `String`, `bool`, `int` or `num`. Date filters use ISO date strings.
final class AnythinkField<T extends Object> {
  /// Refers to a field using the API name and expected Dart value type.
  const AnythinkField(this.name);

  /// The API field name or dotted field path.
  final String name;

  /// Matches records with the supplied value.
  AnythinkFilter equalTo(T value) =>
      AnythinkFilter(name, AnythinkFilterOperator.equal, value);

  /// Matches records with a different value.
  AnythinkFilter notEqualTo(T value) =>
      AnythinkFilter(name, AnythinkFilterOperator.notEqual, value);

  /// Matches records with one of the supplied values.
  AnythinkFilter oneOf(Iterable<T> values) =>
      AnythinkFilter(name, AnythinkFilterOperator.oneOf, values);
}

/// Ordered filters for numeric fields.
extension AnythinkNumericFilters<T extends num> on AnythinkField<T> {
  /// Matches values greater than or equal to [value].
  AnythinkFilter atLeast(T value) =>
      AnythinkFilter(name, AnythinkFilterOperator.atLeast, value);

  /// Matches values less than or equal to [value].
  AnythinkFilter atMost(T value) =>
      AnythinkFilter(name, AnythinkFilterOperator.atMost, value);
}

/// Text filters for string fields.
extension AnythinkTextFilters on AnythinkField<String> {
  /// Matches text containing [value] according to the server's field rules.
  AnythinkFilter contains(String value) =>
      AnythinkFilter(name, AnythinkFilterOperator.contains, value);
}

/// Sort direction for record and file lists.
enum AnythinkSortDirection { asc, desc }

/// Operators in the record API's query grammar.
enum AnythinkFilterOperator {
  equal(''),
  notEqual('!'),
  greaterThan('GT:'),
  atLeast('GTE:'),
  lessThan('LT:'),
  atMost('LTE:'),
  contains('C:'),
  notContains('NC:'),
  startsWith('SW:'),
  endsWith('EW:'),
  oneOf('IN:');

  const AnythinkFilterOperator(this._prefix);
  final String _prefix;
}

/// A documented record filter. For calendar dates pass an ISO date string.
final class AnythinkFilter {
  /// Builds a condition for a field name or dotted relationship path.
  ///
  /// Use scalar strings, booleans, or finite numbers. [AnythinkFilterOperator.oneOf]
  /// takes a nonempty iterable of these scalars. String literals must be
  /// nonempty and cannot contain commas.
  AnythinkFilter(this.field, AnythinkFilterOperator operator, Object value)
    : _operator = operator,
      _value = _encode(operator, value) {
    _fieldName(field);
    if (_reserved.contains(field.toLowerCase())) {
      throw ArgumentError('Filter field conflicts with a paging or query key.');
    }
  }

  /// API field name or dotted relationship path.
  final String field;
  final AnythinkFilterOperator _operator;
  final String _value;

  static const _reserved = {
    'page',
    'pagesize',
    'sortby',
    'sortdirection',
    'fields',
    'group_scope',
  };

  static String _encode(AnythinkFilterOperator operator, Object value) {
    if (operator == AnythinkFilterOperator.oneOf) {
      if (value is! Iterable<Object> || value.isEmpty) {
        throw ArgumentError('A oneOf filter requires a nonempty iterable.');
      }
      return 'IN:${value.map(_scalar).join(',')}';
    }
    final encoded = _scalar(value);
    if (operator == AnythinkFilterOperator.equal &&
        AnythinkFilterOperator.values
            .skip(1)
            .any((op) => encoded.toUpperCase().startsWith(op._prefix))) {
      throw ArgumentError('The equality value starts with a filter operator.');
    }
    return '${operator._prefix}$encoded';
  }

  static String _scalar(Object value) {
    final encoded = switch (value) {
      String() => value,
      bool() => value.toString(),
      num() when value.isFinite => value.toString(),
      _ => throw ArgumentError('Use a string, boolean, or finite number.'),
    };
    if (encoded.isEmpty || encoded.contains(',')) {
      throw ArgumentError('Filter literals must be nonempty and comma-free.');
    }
    return encoded;
  }
}

void _fieldName(String value) {
  if (!RegExp(
    r'^[a-zA-Z_][a-zA-Z0-9_]*(\.[a-zA-Z_][a-zA-Z0-9_]*)*$',
  ).hasMatch(value)) {
    throw ArgumentError('Expected a field name or dotted field path.');
  }
}

/// Projection, filters, sort order, group scope, and one-based pagination.
///
/// An omitted page size uses the server's default. Group scope requires an
/// authenticated reader and the appropriate group permissions.
final class AnythinkRecordQuery {
  /// Captures the options and copies the supplied fields and filters.
  AnythinkRecordQuery({
    this.page = 1,
    this.pageSize,
    Iterable<String> fields = const [],
    Iterable<AnythinkFilter> filters = const [],
    this.sortBy,
    this.sortDirection,
    this.groupId,
  }) : fields = List.unmodifiable(fields),
       filters = List.unmodifiable(filters);

  /// One-based page to fetch or begin streaming from.
  final int page;

  /// The page size, from 1 to 1000. Omit it to use the project's default.
  final int? pageSize;

  /// Fields to request. An empty list uses the server's default projection.
  final List<String> fields;

  /// Conditions to apply before paginating.
  final List<AnythinkFilter> filters;

  /// Optional field name to sort on.
  final String? sortBy;

  /// Optional ordering for the sort field.
  final AnythinkSortDirection? sortDirection;

  /// Optional group scope for signed-in queries.
  final int? groupId;

  Map<String, String> _query(int page, bool isPublic) {
    final query = _pageQuery(page, pageSize);
    if (sortBy case final field?) _fieldName(field);
    final operations = <String, List<AnythinkFilter>>{};
    for (final filter in filters) {
      operations.putIfAbsent(filter.field, () => []).add(filter);
    }
    for (final entry in operations.entries) {
      if (entry.value.length > 1 &&
          entry.value.any(
            (filter) =>
                filter._operator == AnythinkFilterOperator.oneOf ||
                filter._operator == AnythinkFilterOperator.equal,
          )) {
        throw ArgumentError(
          'Combine equality and oneOf with filters on other fields.',
        );
      }
      query[entry.key] = entry.value.map((filter) => filter._value).join(',');
    }
    return {
      ...query,
      ..._selection(fields, groupId, isPublic),
      'sortBy': ?sortBy,
      'sortDirection': ?sortDirection?.name,
    };
  }
}

Map<String, String> _selection(
  List<String> fields,
  int? groupId,
  bool isPublic,
) {
  if (groupId != null && isPublic) {
    throw ArgumentError('Group-scoped reads require a signed-in user.');
  }
  if (fields.length != 1 || fields.single != '*') {
    fields.forEach(_fieldName);
  }
  return {
    if (fields.isNotEmpty) 'fields': fields.join(','),
    if (groupId != null) 'group_scope': '${_positive(groupId, 'groupId')}',
  };
}

/// Opens signed-in or public entity readers for a project.
final class AnythinkRecords {
  AnythinkRecords._(this._client);
  final AnythinkClient _client;

  /// Opens a signed-in entity and returns records as JSON objects.
  AnythinkEntity<AnythinkJson> jsonEntity(String name) =>
      entity(name, decode: _raw);

  /// Opens a signed-in entity using a reusable model binding.
  AnythinkEntity<T> fromSchema<T>(AnythinkRecordSchema<T> schema) =>
      entity(schema.entity, decode: schema.decode);

  /// Opens a public, read-only entity using a reusable model binding.
  AnythinkRecordReader<T> publicFromSchema<T>(AnythinkRecordSchema<T> schema) =>
      publicEntity(schema.entity, decode: schema.decode);

  /// Opens a signed-in entity whose records are converted by [decode].
  AnythinkEntity<T> entity<T>(
    String name, {
    required T Function(AnythinkJson) decode,
  }) => AnythinkEntity._(_client, name, decode);

  /// Opens an anonymous, read-only entity and returns JSON objects.
  AnythinkRecordReader<AnythinkJson> publicJsonEntity(String name) =>
      publicEntity(name, decode: _raw);

  /// Opens an anonymous reader whose records are converted by [decode].
  AnythinkRecordReader<T> publicEntity<T>(
    String name, {
    required T Function(AnythinkJson) decode,
  }) => AnythinkRecordReader._(_client, name, decode, true);
}

/// Read access to a single entity. The sign-in mode is fixed at construction.
base class AnythinkRecordReader<T> {
  AnythinkRecordReader._(
    this._client,
    this.name,
    this._decodeRecord,
    this._public,
  );

  final AnythinkClient _client;

  /// The entity's API name.
  final String name;
  final T Function(AnythinkJson) _decodeRecord;
  final bool _public;

  List<String> get _path => ['entities', name, if (_public) 'public', 'items'];
  AnythinkAuthMode get _authMode =>
      _public ? AnythinkAuthMode.anonymous : AnythinkAuthMode.signedIn;

  /// Reads one record, with optional field projection and group scope.
  ///
  /// The server can return HTTP 404 for a missing or invisible record.
  Future<T> get(int id, {List<String> fields = const [], int? groupId}) async {
    final result = await _client._request(
      AnythinkMethod.get,
      [..._path, '${_positive(id, 'id')}'],
      authMode: _authMode,
      query: _selection(fields, groupId, _public),
    );
    return _decodeRecord(result.jsonObject());
  }

  /// Fetches one page using the server's entity permissions and filters.
  Future<AnythinkPage<T>> list({AnythinkRecordQuery? query}) {
    final options = query ?? AnythinkRecordQuery();
    return _list(options, options.page);
  }

  Future<AnythinkPage<T>> _list(AnythinkRecordQuery query, int page) async {
    final result = await _client._request(
      AnythinkMethod.get,
      _path,
      authMode: _authMode,
      query: query._query(page, _public),
    );
    return _decode(
      result,
      (json) => AnythinkPage._parse(_object(json), _raw, page),
    )._map(_decodeRecord);
  }

  /// Pulls pages in order, stopping at the server's end or [maxPages].
  ///
  /// Each page is a separate request. Changes to records between requests can
  /// shift offsets. Signed-in streams stop if the user session changes.
  Stream<AnythinkPage<T>> pages({
    AnythinkRecordQuery? query,
    int maxPages = 100,
  }) async* {
    _positive(maxPages, 'maxPages');
    final options = query ?? AnythinkRecordQuery();
    final generation = _client.auth._generation;
    for (var index = 0; index < maxPages; index++) {
      if (!_public) _client.auth._checkGeneration(generation);
      final requested = options.page + index;
      final page = await _list(options, requested);
      if (!_public) _client.auth._checkGeneration(generation);
      if (page.page != requested) {
        throw const AnythinkException(AnythinkErrorKind.protocol);
      }
      yield page;
      if (!page.hasNextPage) return;
    }
  }
}

/// Reads and writes one entity as the signed-in user.
final class AnythinkEntity<T> extends AnythinkRecordReader<T> {
  AnythinkEntity._(
    AnythinkClient client,
    String name,
    T Function(AnythinkJson) decode,
  ) : super._(client, name, decode, false);

  /// Permission hints for UI controls. The server authorizes each mutation.
  Future<AnythinkRecordPermissions> getPermissions(int id) async => _decode(
    await _client._request(AnythinkMethod.get, [
      ..._path,
      '${_positive(id, 'id')}',
      'permissions',
    ]),
    (json) => AnythinkRecordPermissions._(_object(json)),
  );

  /// Creates a record and decodes the returned representation.
  Future<T> create(AnythinkJson values) async {
    final result = await _client._request(
      AnythinkMethod.post,
      _path,
      body: values,
    );
    return _decodeRecord(result.jsonObject());
  }

  /// Each supplied key is updated. An omitted key is kept by the server.
  Future<void> update(int id, AnythinkJson values) async {
    await _client._request(AnythinkMethod.put, [
      ..._path,
      '${_positive(id, 'id')}',
    ], body: values);
  }

  /// Deletes the record under the current user's permissions.
  Future<void> delete(int id) async {
    await _client._request(AnythinkMethod.delete, [
      ..._path,
      '${_positive(id, 'id')}',
    ]);
  }

  /// Sends a nonempty batch in one request and decodes the returned records.
  Future<List<T>> createMany(List<AnythinkJson> values) async {
    if (values.isEmpty) throw ArgumentError('Supply at least one record.');
    final result = await _client._request(AnythinkMethod.post, [
      ..._path,
      'bulk',
    ], body: values);
    return List.unmodifiable(
      _decode(result, (json) => _objects(json, _raw)).map(_decodeRecord),
    );
  }
}

/// The action permissions reported for the requested record.
final class AnythinkRecordPermissions {
  AnythinkRecordPermissions._(AnythinkJson json)
    : canRead = json['read'] as bool,
      canCreate = json['create'] as bool,
      canUpdate = json['update'] as bool,
      canDelete = json['delete'] as bool;

  final bool canRead;
  final bool canCreate;
  final bool canUpdate;
  final bool canDelete;
}
