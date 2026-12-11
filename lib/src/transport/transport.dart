import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show parseHttpDate;

import 'browser_origin_stub.dart'
    if (dart.library.js_interop) 'browser_origin_web.dart';
import '../models.dart';

final class ProjectTransport {
  ProjectTransport(
    this.project,
    http.Client? client, {
    required this.timeout,
    required this.maxResponseBytes,
    required this.clock,
  }) : _client = client ?? _defaultClient(project.origin),
       _ownsClient = client == null;

  static http.Client _defaultClient(Uri origin) {
    // BrowserClient sends same-origin ambient cookies even when
    // withCredentials is false. Keep all project requests token-scoped.
    if (sharesBrowserOrigin(origin)) {
      throw ArgumentError(
        'Same-origin browser deployments require a credential-free HTTP client.',
      );
    }
    return http.Client();
  }

  final AnythinkProject project;
  final Duration timeout;
  final int maxResponseBytes;
  final DateTime Function() clock;
  final http.Client _client;
  final bool _ownsClient;
  final _pending = <void Function(AnythinkErrorKind)>{};
  bool _closed = false;

  Future<ProjectResponse> send(
    AnythinkMethod method,
    List<String> path, {
    Map<String, String>? query,
    String? accessToken,
    String? jsonBody,
  }) async =>
      prepareJson(method, path, query: query, jsonBody: jsonBody)(accessToken);

  Future<ProjectResponse> Function(String?) prepareJson(
    AnythinkMethod method,
    List<String> path, {
    Map<String, String>? query,
    String? jsonBody,
  }) {
    final endpoint = _uri(path, query);
    return (accessToken) =>
        _send(method, endpoint, accessToken, (verb, uri, abort) {
          final request = http.AbortableRequest(verb, uri, abortTrigger: abort);
          if (jsonBody != null) {
            request.bodyBytes = utf8.encode(jsonBody);
            request.headers['content-type'] = 'application/json; charset=utf-8';
          }
          return request;
        });
  }

  Future<ProjectResponse> upload(
    List<String> path, {
    required Map<String, String> query,
    required http.MultipartFile Function(Future<void>) buildFile,
    required String accessToken,
  }) async => _send(
    AnythinkMethod.post,
    _uri(path, query),
    accessToken,
    (method, uri, abort) =>
        http.AbortableMultipartRequest(method, uri, abortTrigger: abort)
          ..files.add(buildFile(abort)),
  );

  Future<ProjectResponse> _send(
    AnythinkMethod method,
    Uri uri,
    String? accessToken,
    http.BaseRequest Function(String, Uri, Future<void>) build,
  ) async {
    if (_closed) throw const AnythinkException(AnythinkErrorKind.closed);
    final abort = Completer<void>();
    final stopped = Completer<ProjectResponse>();
    void stop(AnythinkErrorKind reason) {
      if (stopped.isCompleted) return;
      stopped.completeError(AnythinkException(reason));
      if (!abort.isCompleted) abort.complete();
    }

    final request = build(method.name.toUpperCase(), uri, abort.future)
      ..followRedirects = false;
    request.headers['accept'] = 'application/json';
    if (accessToken != null) {
      request.headers['authorization'] = 'Bearer $accessToken';
    }

    _pending.add(stop);
    final timer = Timer(timeout, () => stop(AnythinkErrorKind.timeout));
    try {
      // The deadline covers headers and body even for a borrowed client that
      // ignores the abort signal.
      return await Future.any([stopped.future, _exchange(request, abort)]);
    } catch (_) {
      // A request-body failure can leave the native connection open.
      if (!abort.isCompleted) abort.complete();
      rethrow;
    } finally {
      timer.cancel();
      _pending.remove(stop);
    }
  }

  Uri _uri(List<String> path, Map<String, String>? query) {
    if (path.isEmpty ||
        path.any(
          (segment) =>
              segment.isEmpty ||
              segment == '.' ||
              segment == '..' ||
              segment.contains(RegExp(r'[/\\%\x00-\x1f\x7f]')),
        )) {
      throw ArgumentError('Supply individual project-relative path segments.');
    }
    return project.origin.replace(
      pathSegments: ['org', project.id, ...path],
      queryParameters: query,
    );
  }

  Future<ProjectResponse> _exchange(
    http.BaseRequest request,
    Completer<void> abort,
  ) async {
    try {
      final response = await _client.send(request);
      if (abort.isCompleted) {
        // A borrowed transport can deliver headers after our deadline. A
        // response stream must be subscribed to before it can be canceled.
        await response.stream.listen(null).cancel();
        throw const AnythinkException(AnythinkErrorKind.network);
      }
      final failed = response.statusCode < 200 || response.statusCode >= 300;
      final limit = failed && maxResponseBytes > 16384
          ? 16384
          : maxResponseBytes;
      final body = BytesBuilder();
      final reader = StreamIterator(response.stream);
      StreamIterator<List<int>>? activeReader = reader;
      abort.future.then((_) => activeReader?.cancel()).ignore();
      try {
        while (!abort.isCompleted && await reader.moveNext()) {
          final chunk = reader.current;
          if (chunk.length > limit - body.length) {
            if (!abort.isCompleted) abort.complete();
            if (failed) {
              throw ProjectResponse(
                response.statusCode,
                response.headers,
                [],
              ).httpError(clock());
            }
            throw AnythinkException(
              AnythinkErrorKind.responseTooLarge,
              statusCode: response.statusCode,
            );
          }
          body.add(chunk);
        }
      } finally {
        activeReader = null;
        await reader.cancel();
      }
      if (abort.isCompleted) {
        throw const AnythinkException(AnythinkErrorKind.network);
      }
      final result = ProjectResponse(
        response.statusCode,
        response.headers,
        body.takeBytes(),
      );
      if (failed) throw result.httpError(clock());
      return result;
    } on AnythinkException {
      rethrow;
    } on Exception {
      // Some http.Client implementations include the full URI in exceptions.
      throw const AnythinkException(AnythinkErrorKind.network);
    }
  }

  void close() {
    _closed = true;
    for (final stop in _pending.toList()) {
      stop(AnythinkErrorKind.closed);
    }
    if (_ownsClient) _client.close();
  }
}

final class ProjectResponse {
  ProjectResponse(this.status, this._headers, this._bytes);

  final int status;
  final Map<String, String> _headers;
  final List<int> _bytes;

  Object? json() {
    if (_bytes.isEmpty) return null;
    try {
      final text = utf8.decode(_bytes);
      return text.trim().isEmpty ? null : jsonDecode(text);
    } on FormatException {
      throw AnythinkException(AnythinkErrorKind.protocol, statusCode: status);
    }
  }

  Map<String, Object?> jsonObject() {
    final value = json();
    if (value is Map<String, Object?>) return value;
    throw AnythinkException(AnythinkErrorKind.protocol, statusCode: status);
  }

  AnythinkException httpError(DateTime now) {
    Object? detail;
    try {
      detail = json();
    } on AnythinkException {
      // Error responses can also be text, empty, or non-UTF-8.
    }
    final fields = detail is Map<String, Object?> ? detail : null;
    return AnythinkException(
      AnythinkErrorKind.http,
      statusCode: status,
      traceId:
          _traceId(fields?['traceId']) ?? _traceId(_headers['x-request-id']),
      retryAfter:
          _retryAfter(_headers['retry-after'], now) ??
          _seconds(fields?['retry_after']) ??
          _rateLimitReset(now),
    );
  }

  static final _traceIdPattern = RegExp(r'^[a-zA-Z0-9:._-]{1,128}$');

  String? _traceId(Object? value) =>
      value is String && _traceIdPattern.hasMatch(value) ? value : null;

  Duration? _rateLimitReset(DateTime now) {
    if (status != 429) return null;
    final reset = int.tryParse(_headers['x-ratelimit-reset']?.trim() ?? '');
    if (reset == null) return null;
    // Match the CLI: small values are delay seconds, larger ones are Unix time.
    if (reset <= 1000000000) return _seconds(reset);
    final delay = reset - now.millisecondsSinceEpoch / 1000;
    return delay.isNegative ? Duration.zero : _seconds(delay);
  }

  Duration? _retryAfter(String? header, DateTime now) {
    if (header == null) return null;
    final value = header.trim();
    final seconds = int.tryParse(value);
    if (seconds != null) return _seconds(seconds);
    try {
      final delay = parseHttpDate(value).difference(now);
      return delay.isNegative ? Duration.zero : delay;
    } on FormatException {
      return null;
    }
  }

  Duration? _seconds(Object? value) =>
      value is num && value.isFinite && value >= 0 && value <= 2147483647
      ? Duration(milliseconds: (value * 1000).ceil())
      : null;
}
