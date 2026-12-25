import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import 'models.dart';
import 'session_store.dart';
import 'transport/transport.dart';

part 'auth/auth.dart';
part 'auth/session_tokens.dart';
part 'pagination.dart';
part 'services/files.dart';
part 'services/groups.dart';
part 'services/integrations.dart';
part 'services/payments.dart';
part 'services/push.dart';
part 'services/records.dart';
part 'services/search.dart';
part 'services/workflows.dart';

/// A client bound to one project and one local user session.
///
/// A supplied HTTP client is borrowed. It must honor the redirect policy,
/// send requests once, and omit ambient cookies or other credentials.
/// The default session store keeps credentials in memory.
///
/// Set up one client for the lifetime of your application session, then call
/// [close] when its owner is disposed. Use [AnythinkAuth.signOut] to revoke a
/// refresh token and clear persisted credentials.
final class AnythinkClient {
  /// Creates an independent project client. The default store is in memory.
  ///
  /// [requestTimeout] and [maxResponseBytes] bound each HTTP exchange. [refreshSkew]
  /// controls how early a token is refreshed. [clock] is useful in tests.
  /// A caller-supplied [httpClient] stays owned by the caller.
  factory AnythinkClient({
    required AnythinkProject project,
    http.Client? httpClient,
    AnythinkSessionStore? sessionStore,
    Duration requestTimeout = const Duration(seconds: 30),
    Duration refreshSkew = const Duration(seconds: 30),
    int maxResponseBytes = 4 * 1024 * 1024,
    DateTime Function()? clock,
  }) {
    if (requestTimeout <= Duration.zero ||
        refreshSkew.isNegative ||
        maxResponseBytes <= 0) {
      throw ArgumentError('Invalid timeout, refresh skew, or response limit.');
    }
    final now = clock ?? DateTime.now;
    final transport = ProjectTransport(
      project,
      httpClient,
      timeout: requestTimeout,
      maxResponseBytes: maxResponseBytes,
      clock: now,
    );
    final auth = AnythinkAuth._(
      transport,
      sessionStore ?? MemorySessionStore(),
      now,
      refreshSkew,
    );
    return AnythinkClient._(project, transport, auth);
  }

  AnythinkClient._(this.project, this._transport, this.auth);

  /// The project and API origin to which this client confines requests.
  final AnythinkProject project;
  final ProjectTransport _transport;

  /// Project-user sign-in and session lifecycle.
  final AnythinkAuth auth;

  /// Typed and dynamic access to project-defined entities.
  late final records = AnythinkRecords._(this);

  /// Project-user team memberships, invitations, and delegated management.
  late final groups = AnythinkGroups._(this);

  /// File metadata, multipart uploads, and signed download links.
  late final files = AnythinkFiles._(this);

  /// Full-text search and similar-record queries.
  late final search = AnythinkSearch._(this);

  /// Invocation of configured API-triggered workflows.
  late final workflows = AnythinkWorkflows._(this);

  /// Metadata and lifecycle operations for user-owned connections.
  late final integrations = AnythinkIntegrations._(this);

  /// Subscriber-facing plans, entitlement checks, and Apple verification.
  late final payments = AnythinkPayments._(this);

  /// Device registration and signed notification action reports.
  late final push = AnythinkPush._(this);
  Future<void>? _closing;

  /// Calls a JSON endpoint using individual project-relative path segments.
  ///
  /// A successful empty body returns null. Authenticated GET requests may be
  /// replayed once after a 401. Set [retryUnauthorized] to false for a GET
  /// with side effects. Writes are sent once by the SDK.
  Future<Object?> requestJson(
    AnythinkMethod method,
    List<String> path, {
    required AnythinkAuthMode authMode,
    Map<String, String>? query,
    Object? body,
    bool retryUnauthorized = true,
  }) async => (await _request(
    method,
    path,
    authMode: authMode,
    retryUnauthorized: retryUnauthorized,
    query: query,
    body: body,
  )).json();

  Future<ProjectResponse> _request(
    AnythinkMethod method,
    List<String> path, {
    AnythinkAuthMode authMode = AnythinkAuthMode.signedIn,
    bool retryUnauthorized = true,
    Map<String, String>? query,
    Object? body,
  }) async {
    if (method == AnythinkMethod.get && body != null) {
      throw ArgumentError('GET requests cannot have a body.');
    }
    // Resolve the route and snapshot caller-owned inputs before any refresh.
    final send = _transport.prepareJson(
      method,
      path,
      query: query,
      jsonBody: _encodeBody(body),
    );
    return authMode == AnythinkAuthMode.anonymous
        ? await send(null)
        : await auth._authorized(
            send,
            retryUnauthorized:
                retryUnauthorized && method == AnythinkMethod.get,
          );
  }

  /// Ends this client's work and keeps persisted credentials for restoration.
  ///
  /// Closing during an unfinished token rotation discards the previous pair,
  /// since the server may have consumed its refresh token. Closing during an
  /// unfinished sign-in store write discards the unpublished pair.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    final pendingStorage = auth._close();
    _transport.close();
    await pendingStorage;
  }
}

String? _encodeBody(Object? body) {
  try {
    return body == null ? null : jsonEncode(body);
  } on JsonUnsupportedObjectError {
    throw ArgumentError('Request body must be JSON-encodable.');
  }
}

T _decode<T>(ProjectResponse response, T Function(Object?) decode) {
  try {
    return decode(response.json());
  } on TypeError {
    throw AnythinkException(
      AnythinkErrorKind.protocol,
      statusCode: response.status,
    );
  } on FormatException {
    throw AnythinkException(
      AnythinkErrorKind.protocol,
      statusCode: response.status,
    );
  }
}

AnythinkJson _object(Object? value) => value as AnythinkJson;

AnythinkJson _raw(AnythinkJson json) => Map.unmodifiable(json);

List<T> _objects<T>(Object? value, T Function(AnythinkJson) decode) =>
    List.unmodifiable(
      (value as List<Object?>).map((item) => decode(_object(item))),
    );

void _expectStatus(ProjectResponse response, int status) {
  if (response.status != status) {
    throw AnythinkException(
      AnythinkErrorKind.protocol,
      statusCode: response.status,
    );
  }
}

int _positive(int value, String name) =>
    value > 0 ? value : throw ArgumentError('$name must be positive.');

void _nonBlank(String value, String name) {
  if (value.trim().isEmpty) throw ArgumentError('$name must not be blank.');
}

DateTime? _timestamp(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();

Uri _httpsUrl(Object? value) {
  final uri = Uri.parse(value as String);
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.authority.contains('@')) {
    throw const FormatException('Expected an HTTPS URL.');
  }
  return uri;
}
