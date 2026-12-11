part of 'client.dart';

// Keep Duration conversion exact on JavaScript as well as the Dart VM.
const _maxSafeMicroseconds = 9007199254740991;

Map<String, String> _pageQuery(int page, int? pageSize, {int max = 1000}) {
  _positive(page, 'page');
  if (pageSize != null && (pageSize < 1 || pageSize > max)) {
    throw ArgumentError('pageSize must be between 1 and $max.');
  }
  return {'page': '$page', if (pageSize != null) 'pageSize': '$pageSize'};
}

/// One page of data. Nullable metadata is absent on some project responses.
final class AnythinkPage<T> {
  AnythinkPage._(
    this.items,
    this.page,
    this.pageSize,
    this.totalItems,
    this.totalPages,
    this.hasNextPage,
    this.hasPreviousPage,
    this.retrievalTime,
  );

  factory AnythinkPage._parse(
    AnythinkJson json,
    T Function(AnythinkJson) decode,
    int requestedPage,
  ) {
    final page = (json['page'] as int?) ?? requestedPage;
    final pageSize = json['page_size'] as int?;
    final totalItems = json['total_items'] as int?;
    final totalPages = json['total_pages'] as int?;
    final elapsed = (json['retrieval_time'] as num?)?.toDouble();
    final microseconds = elapsed == null ? null : elapsed * 1000;
    if (page < 1 ||
        (pageSize != null && pageSize < 0) ||
        (totalItems != null && totalItems < 0) ||
        (totalPages != null && totalPages < 0) ||
        (microseconds != null &&
            (!microseconds.isFinite ||
                microseconds < 0 ||
                microseconds > _maxSafeMicroseconds))) {
      throw const FormatException('Invalid page metadata.');
    }
    return AnythinkPage._(
      _objects(json['items'], decode),
      page,
      pageSize,
      totalItems,
      totalPages,
      (json['has_next_page'] as bool?) ??
          (totalPages != null && page < totalPages),
      json['has_previous_page'] as bool?,
      microseconds == null
          ? null
          : Duration(microseconds: microseconds.round()),
    );
  }

  /// The immutable list returned for this page.
  final List<T> items;

  /// The one-based page number.
  final int page;

  /// The page size when supplied by the server.
  final int? pageSize;

  /// Total matching records reported by the server.
  final int? totalItems;

  /// Total results pages reported by the server.
  final int? totalPages;

  /// Whether the server reports another page after this one.
  final bool hasNextPage;

  /// Whether the server reports an earlier page, when known.
  final bool? hasPreviousPage;

  /// Backend-reported query time when present.
  final Duration? retrievalTime;

  AnythinkPage<R> _map<R>(R Function(T) decode) => AnythinkPage._(
    List.unmodifiable(items.map(decode)),
    page,
    pageSize,
    totalItems,
    totalPages,
    hasNextPage,
    hasPreviousPage,
    retrievalTime,
  );
}
