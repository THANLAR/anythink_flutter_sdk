/// A wire JSON object for project-defined data and workflow inputs.
typedef AnythinkJson = Map<String, Object?>;

/// Identifies an Anythink project on a specific HTTPS deployment.
final class AnythinkProject {
  /// Connects to a specific HTTPS API origin using the numeric project Org ID.
  factory AnythinkProject({required String id, required Uri origin}) {
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) {
      throw ArgumentError('Project ID must contain only ASCII digits.');
    }
    if (origin.scheme != 'https' ||
        !origin.hasAuthority ||
        origin.host.isEmpty ||
        origin.port < 1 ||
        origin.port > 65535 ||
        origin.authority.contains('@') ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/')) {
      throw ArgumentError('Project origin must be an HTTPS origin.');
    }
    return AnythinkProject._(
      id,
      Uri(scheme: 'https', host: origin.host, port: origin.port),
    );
  }

  /// Connects to the hosted Anythink API using the numeric project Org ID.
  factory AnythinkProject.cloud({required String id}) =>
      AnythinkProject(id: id, origin: Uri.https('api.my.anythink.cloud'));

  const AnythinkProject._(this.id, this.origin);

  /// The numeric Org ID, preserved as text for use in project URLs.
  final String id;

  /// The normalized HTTPS scheme, host and port of the project API.
  final Uri origin;

  /// Canonical project root, suitable for comparing session scopes.
  Uri get baseUri => origin.replace(pathSegments: ['org', id]);
}

/// Selects the authority for a project-relative JSON request.
enum AnythinkAuthMode {
  /// Sends the request without a session or bearer token.
  anonymous,

  /// Requires an active project-user session.
  signedIn,
}

/// HTTP methods accepted by the generic project JSON API.
enum AnythinkMethod {
  /// Reads a resource. A body is disallowed.
  get,

  /// Creates a resource or invokes an action.
  post,

  /// Updates a resource according to the route's contract.
  put,

  /// Sends a partial update to an endpoint that supports PATCH.
  patch,

  /// Deletes a resource according to the route's contract.
  delete,
}

/// The provider that issued the native credential presented to Anythink.
enum AnythinkIdentityProvider {
  /// Sign in with Apple.
  apple,

  /// Google Sign-In.
  google,
}

/// A snapshot of the local session. The server decides request authorization.
final class AnythinkSession {
  /// Creates a snapshot for the supplied access-token expiry.
  const AnythinkSession({required this.expiresAt});

  /// When the current access token expires. The SDK can refresh it earlier.
  final DateTime expiresAt;
}

/// The current project's user, as returned by the profile endpoint.
final class AnythinkUser {
  /// Decodes a current-user REST object. Its numeric user ID is required.
  AnythinkUser.fromJson(Map<String, Object?> json)
    : id = json['id'] as int,
      gid = json['gid'] as String?,
      email = json['email'] as String?,
      firstName = json['first_name'] as String?,
      lastName = json['last_name'] as String?,
      roleId = json['role_id'] as int?,
      roleName = json['role_name'] as String?,
      isActive = json['is_active'] as bool?,
      canAccessApi = json['can_access_any_api'] as bool?,
      authProvider = json['auth_provider'] as String?,
      permissions = switch (json['permissions']) {
        null => null,
        final List<Object?> entries => List.unmodifiable(
          entries.map(
            (entry) =>
                AnythinkPermission.fromJson(entry as Map<String, Object?>),
          ),
        ),
        _ => throw const FormatException('Invalid user permissions.'),
      };

  /// The numeric user ID inside the project.
  final int id;

  /// The user's globally unique ID, when returned by the server.
  final String? gid;

  /// The email address returned by the project, if present.
  final String? email;

  /// The user's given name, if present.
  final String? firstName;

  /// The user's family name, if present.
  final String? lastName;

  /// The ID of the assigned project role, if reported.
  final int? roleId;

  /// The assigned project role's display name, if reported.
  final String? roleName;

  /// Whether the account is active, if reported.
  final bool? isActive;

  /// Whether the user's role enables the project entity API, when reported.
  ///
  /// Entity permissions, field permissions, and row access still apply.
  final bool? canAccessApi;

  /// The provider identifier reported for the account, if present.
  final String? authProvider;

  /// Role information for UI purposes. The server enforces permissions.
  final List<AnythinkPermission>? permissions;
}

/// A project role permission returned by the current-user API.
final class AnythinkPermission {
  /// Decodes a permission object from the project API.
  AnythinkPermission.fromJson(Map<String, Object?> json)
    : name = json['name'] as String,
      description = json['description'] as String?,
      isActive = json['is_active'] as bool?;

  /// The exact permission key used by the project, such as `orders:read`.
  final String name;

  /// The server's display description, if present.
  final String? description;

  /// Whether the server marks this permission active, if reported.
  final bool? isActive;
}

/// Failure categories exposed by the SDK.
enum AnythinkErrorKind {
  /// The project returned an unsuccessful HTTP status.
  http,

  /// The transport failed before a complete response could be read.
  network,

  /// A request exceeded the client's deadline.
  timeout,

  /// The response did not match the route's expected shape or status.
  protocol,

  /// A successful response exceeded the configured memory budget.
  responseTooLarge,

  /// An upload source failed or supplied invalid bytes or length.
  uploadInput,

  /// The session store failed or contained an invalid record.
  storage,

  /// An operation needs a valid project-user session.
  signedOut,

  /// The active session changed while an operation was pending.
  sessionChanged,

  /// The server might have consumed a refresh token without returning a usable pair.
  refreshUncertain,

  /// Another authentication operation prevents this one from proceeding.
  authBusy,

  /// The current user does not own the requested integration connection.
  connectionNotOwned,

  /// The active user differs from the user expected by the operation.
  accountMismatch,

  /// The client was closed.
  closed,
}

/// An SDK failure with diagnostics that omit URLs, bodies and credentials.
final class AnythinkException implements Exception {
  /// Creates an SDK error containing only safe diagnostic fields.
  const AnythinkException(
    this.kind, {
    this.statusCode,
    this.traceId,
    this.retryAfter,
  });

  /// The class of failure the application can handle.
  final AnythinkErrorKind kind;

  /// The backend status, if the SDK received an HTTP response.
  final int? statusCode;

  /// A bounded request identifier, when supplied by the backend.
  final String? traceId;

  /// The server's suggested delay before another attempt, if available.
  final Duration? retryAfter;

  /// Renders the error kind and HTTP status, with sensitive values omitted.
  @override
  String toString() {
    final status = statusCode;
    return 'AnythinkException(${kind.name}${status == null ? '' : ', HTTP $status'})';
  }
}
