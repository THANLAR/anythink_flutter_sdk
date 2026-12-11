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

  final String id;
  final Uri origin;

  /// Canonical project root, suitable for comparing session scopes.
  Uri get baseUri => origin.replace(pathSegments: ['org', id]);
}

enum AnythinkAuthMode { anonymous, signedIn }

enum AnythinkMethod { get, post, put, patch, delete }

/// The provider that issued the native credential presented to Anythink.
enum AnythinkIdentityProvider { apple, google }

/// A snapshot of the local session. The server decides request authorization.
final class AnythinkSession {
  const AnythinkSession({required this.expiresAt});

  final DateTime expiresAt;
}

/// The current project's user, as returned by the profile endpoint.
final class AnythinkUser {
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

  final int id;

  /// The user's globally unique ID, when returned by the server.
  final String? gid;
  final String? email;
  final String? firstName;
  final String? lastName;
  final int? roleId;
  final String? roleName;
  final bool? isActive;

  /// Whether the user's role enables the project entity API, when reported.
  ///
  /// Entity permissions, field permissions, and row access still apply.
  final bool? canAccessApi;

  final String? authProvider;

  /// Role information for UI purposes. The server enforces permissions.
  final List<AnythinkPermission>? permissions;
}

final class AnythinkPermission {
  AnythinkPermission.fromJson(Map<String, Object?> json)
    : name = json['name'] as String,
      description = json['description'] as String?,
      isActive = json['is_active'] as bool?;

  final String name;
  final String? description;
  final bool? isActive;
}

enum AnythinkErrorKind {
  http,
  network,
  timeout,
  protocol,
  responseTooLarge,
  uploadInput,
  storage,
  signedOut,
  sessionChanged,
  refreshUncertain,
  authBusy,
  connectionNotOwned,
  accountMismatch,
  closed,
}

/// An SDK failure with diagnostics that omit URLs, bodies and credentials.
final class AnythinkException implements Exception {
  const AnythinkException(
    this.kind, {
    this.statusCode,
    this.traceId,
    this.retryAfter,
  });

  final AnythinkErrorKind kind;

  /// The backend status, if the SDK received an HTTP response.
  final int? statusCode;

  /// A bounded request identifier, when supplied by the backend.
  final String? traceId;

  /// The server's suggested delay before another attempt, if available.
  final Duration? retryAfter;

  @override
  String toString() {
    final status = statusCode;
    return 'AnythinkException(${kind.name}${status == null ? '' : ', HTTP $status'})';
  }
}
