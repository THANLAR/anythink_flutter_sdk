part of '../client.dart';

/// Project-user authentication and single-owner session coordination.
final class AnythinkAuth {
  AnythinkAuth._(this._transport, this._store, this._clock, this._refreshSkew)
    : _storeKey = 'anythink.session.v1:${_transport.project.baseUri}';

  final ProjectTransport _transport;
  final AnythinkSessionStore _store;
  final DateTime Function() _clock;
  final Duration _refreshSkew;
  final String _storeKey;
  final _changes = StreamController<AnythinkSession?>.broadcast();

  Future<void>? _storageTail;
  Future<AnythinkSession?>? _restoring;
  Future<void>? _signingOut;
  Future<_SessionTokens>? _refreshing;
  Future<_SessionTokens>? _tokenExchange;
  _SessionTokens? _rotatingFrom;
  int? _writingGeneration;
  _SessionTokens? _tokens;
  ({DateTime until, AnythinkException error})? _throttle;
  AnythinkSession? _session;
  bool _restored = false;
  bool _signingIn = false;
  bool _closed = false;
  int _generation = 0;

  /// Latest local session snapshot, without credential material.
  AnythinkSession? get session => _session;

  /// Emits the current snapshot when listened to, followed by later changes.
  Stream<AnythinkSession?> get sessionChanges => Stream<AnythinkSession?>.multi(
    (sink) {
      sink.add(_session);
      final subscription = _changes.stream.listen(sink.add, onDone: sink.close);
      sink.onCancel = subscription.cancel;
    },
    isBroadcast: true,
  );

  /// Loads a session once from the configured store and refreshes it if needed.
  Future<AnythinkSession?> restore() async {
    _ensureOpen();
    if (_signingIn || _signingOut != null) {
      throw const AnythinkException(AnythinkErrorKind.authBusy);
    }
    if (_restored) return _session;
    return _restoring ??= _restore(_generation);
  }

  Future<AnythinkSession?> _restore(int generation) async {
    try {
      final value = await _inStore(_read);
      _checkGeneration(generation);
      if (value == null) {
        _restored = true;
        return null;
      }
      final _SessionTokens tokens;
      try {
        tokens = _SessionTokens.fromStorage(value);
      } on FormatException {
        await _invalidate();
        throw const AnythinkException(AnythinkErrorKind.storage);
      }
      _tokens = tokens;
      if (_shouldRefresh(tokens)) {
        await _refresh(generation);
      } else {
        _publish(tokens);
      }
      _checkGeneration(generation);
      return _session;
    } finally {
      if (generation == _generation) _restoring = null;
    }
  }

  /// Creates a session for this project's user using their email and password.
  /// Clear an existing session with [signOut] before switching accounts.
  Future<AnythinkSession> signInWithPassword({
    required String email,
    required String password,
  }) => _signIn('token', {'email': email, 'password': password});

  /// Exchanges a credential acquired by the app's Apple or Google adapter.
  Future<AnythinkSession> signInWithNativeCredential({
    required AnythinkIdentityProvider provider,
    required String identityToken,
    required String userIdentifier,
    String? givenName,
    String? familyName,
  }) => _signIn('native/${provider.name}', {
    'identity_token': identityToken,
    'user_identifier': userIdentifier,
    'given_name': ?givenName,
    'family_name': ?familyName,
  });

  Future<AnythinkSession> _signIn(
    String action,
    Map<String, Object?> body,
  ) async {
    _ensureOpen();
    if (_signingIn ||
        _signingOut != null ||
        _restoring != null ||
        _tokens != null) {
      throw const AnythinkException(AnythinkErrorKind.authBusy);
    }
    final generation = ++_generation;
    _signingIn = true;
    final exchange = _exchange(action, body);
    try {
      final tokens = await exchange;
      await _commit(generation, tokens);
      _checkGeneration(generation);
      return _session!;
    } finally {
      _clearExchange(exchange);
      if (generation == _generation) _signingIn = false;
    }
  }

  /// Returns the current user from the project API.
  Future<AnythinkUser> getCurrentUser() async {
    final response = await _requestCurrentUser(AnythinkMethod.get, const []);
    return _decode(response, (json) => AnythinkUser.fromJson(_object(json)));
  }

  /// Updates the signed-in user's first and last names.
  Future<void> updateProfile({
    required String firstName,
    required String lastName,
  }) async {
    final response = await _requestCurrentUser(
      AnythinkMethod.put,
      const [],
      body: {'first_name': firstName, 'last_name': lastName},
    );
    _expectStatus(response, 204);
  }

  /// Lists the permissions attached to the signed-in user's role.
  ///
  /// Use these for UI hints. The API checks permissions and record visibility
  /// when processing each data request.
  Future<List<AnythinkPermission>> listPermissions() async {
    final response = await _requestCurrentUser(AnythinkMethod.get, [
      'permissions',
    ]);
    return _decode(
      response,
      (json) => _objects(json, AnythinkPermission.fromJson),
    );
  }

  /// Checks the signed-in user's named project permission.
  ///
  /// Entity access also depends on [AnythinkUser.canAccessApi], field access,
  /// and row-level security.
  Future<bool> hasPermission(String permissionName) async {
    _nonBlank(permissionName, 'permissionName');
    return _currentUserFlag('has-permission', {
      'permissionName': permissionName,
    });
  }

  /// Checks whether the signed-in user has the named project role.
  Future<bool> hasRole(String roleName) async {
    _nonBlank(roleName, 'roleName');
    return _currentUserFlag('has-role', {'roleName': roleName});
  }

  /// Checks the signed-in user's project administrator status.
  Future<bool> isAdministrator() => _currentUserFlag('is-admin');

  Future<bool> _currentUserFlag(
    String route, [
    Map<String, String>? query,
  ]) async {
    final response = await _requestCurrentUser(AnythinkMethod.get, [
      route,
    ], query: query);
    return _decode(response, (json) => json as bool);
  }

  Future<ProjectResponse> _requestCurrentUser(
    AnythinkMethod method,
    List<String> suffix, {
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) => _authorized(
    (token) => _transport.send(
      method,
      ['users', 'me', ...suffix],
      accessToken: token,
      query: query,
      jsonBody: _encodeBody(body),
    ),
    retryUnauthorized: method == AnythinkMethod.get,
  );

  /// Explicitly rotates the active session. Concurrent refresh callers join it.
  Future<AnythinkSession> refreshSession() async {
    _ensureOpen();
    final generation = _generation;
    await _refresh(generation);
    _checkGeneration(generation);
    return _session!;
  }

  /// Clears local credentials and revokes the newest known refresh token.
  ///
  /// A remote failure is surfaced after local sign-out.
  Future<void> signOut() async {
    _ensureOpen();
    return _signingOut ??= _signOut();
  }

  Future<void> _signOut() async {
    final pending = _tokenExchange;
    final previous = _tokens;
    final readStored = !_restored && previous == null;
    final clearing = _invalidate(readStored: readStored);
    try {
      _SessionTokens? stored;
      AnythinkException? storeError;
      try {
        stored = await clearing;
      } on AnythinkException catch (error) {
        storeError = error;
      }
      _SessionTokens? latest;
      if (pending != null) {
        try {
          latest = await pending;
        } on AnythinkException {
          // The previous token is the only known revocation candidate.
        }
      }
      final revoke = latest ?? previous ?? stored;
      try {
        if (revoke != null) {
          await _post('logout', body: {'token': revoke.refreshToken});
        }
      } on AnythinkException {
        if (storeError == null) rethrow;
      }
      if (storeError != null) throw storeError;
    } finally {
      _signingOut = null;
    }
  }

  /// Creates a project user. The project may require email confirmation.
  Future<void> register({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    String? referralCode,
  }) async {
    await _post(
      'register',
      body: {
        'email': email,
        'password': password,
        'first_name': firstName,
        'last_name': lastName,
        'referral_code': ?referralCode,
      },
    );
  }

  /// Confirms a project's email address with its verification token.
  Future<void> confirmEmail({
    required String email,
    required String token,
  }) async {
    await _post('confirm-email', body: {'email': email, 'token': token});
  }

  /// Requests another verification message for a project user's email.
  Future<void> resendConfirmationEmail({required String email}) async {
    await _post('resend-confirm-email', query: {'email': email});
  }

  /// Requests a password reset message for the supplied project email.
  Future<void> sendPasswordReset({required String email}) async {
    await _post('send-password-reset', query: {'email': email});
  }

  /// Changes a password using the recovery token sent to the user's email.
  Future<void> confirmPasswordReset({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    await _post(
      'confirm-password-reset',
      body: {'email': email, 'token': token, 'password': newPassword},
    );
  }

  /// Changes the active user's password using the public REST contract.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _requestCurrentUser(
      AnythinkMethod.put,
      const ['password'],
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
  }

  Future<ProjectResponse> _post(
    String action, {
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) => _transport.send(
    AnythinkMethod.post,
    ['auth', 'v1', ...action.split('/')],
    jsonBody: _encodeBody(body),
    query: query,
  );

  Future<ProjectResponse> _authorized(
    Future<ProjectResponse> Function(String) send, {
    bool retryUnauthorized = false,
  }) async {
    _ensureOpen();
    final generation = _generation;
    var tokens = _requireTokens();
    if (_refreshing != null || _shouldRefresh(tokens)) {
      tokens = await _refresh(generation);
      _checkGeneration(generation);
    }

    Future<ProjectResponse> checkedSend(_SessionTokens current) async {
      try {
        final result = await send(current.accessToken);
        _checkGeneration(generation);
        return result;
      } on AnythinkException {
        _checkGeneration(generation);
        rethrow;
      }
    }

    try {
      return await checkedSend(tokens);
    } on AnythinkException catch (error) {
      if (!retryUnauthorized || error.statusCode != 401) rethrow;
      _checkGeneration(generation);
      final current = _requireTokens();
      final replacement = identical(current, tokens) || _refreshing != null
          ? await _refresh(generation)
          : current;
      _checkGeneration(generation);
      return checkedSend(replacement);
    }
  }

  Future<_SessionTokens> _refresh(int generation) async {
    _checkGeneration(generation);
    final tokens = _requireTokens();
    final throttle = _throttle;
    if (throttle != null && _clock().isBefore(throttle.until)) {
      throw throttle.error;
    }
    return _refreshing ??= _rotate(generation, tokens);
  }

  Future<_SessionTokens> _rotate(
    int generation,
    _SessionTokens previous,
  ) async {
    _rotatingFrom = previous;
    final exchange = _exchange('refresh', {'token': previous.refreshToken});
    try {
      final _SessionTokens replacement;
      try {
        replacement = await exchange;
        if (replacement.refreshToken == previous.refreshToken) {
          throw const AnythinkException(AnythinkErrorKind.protocol);
        }
      } on AnythinkException catch (error) {
        _checkGeneration(generation);
        if (error.statusCode == 429) {
          _throttle = (
            until: _clock().add(error.retryAfter ?? Duration.zero),
            error: error,
          );
          rethrow;
        }
        // A lost/malformed success can consume a single-use refresh token.
        // Leave no locally restorable copy of a token with unknown validity.
        await _invalidate();
        if (error.statusCode == 401) {
          throw const AnythinkException(
            AnythinkErrorKind.signedOut,
            statusCode: 401,
          );
        }
        throw AnythinkException(
          AnythinkErrorKind.refreshUncertain,
          statusCode: error.statusCode,
          traceId: error.traceId,
        );
      }
      await _commit(generation, replacement);
      return replacement;
    } finally {
      _clearExchange(exchange);
      if (generation == _generation) {
        _refreshing = null;
        _rotatingFrom = null;
      }
    }
  }

  Future<_SessionTokens> _exchange(String action, Map<String, Object?> body) {
    final requestStarted = _clock().toUtc();
    final pending = _post(
      action,
      body: body,
    ).then((response) => _SessionTokens.fromResponse(response, requestStarted));
    _tokenExchange = pending;
    return pending;
  }

  void _clearExchange(Future<_SessionTokens> pending) {
    if (identical(_tokenExchange, pending)) _tokenExchange = null;
  }

  Future<void> _commit(int generation, _SessionTokens tokens) async {
    try {
      await _inStore(() async {
        _checkGeneration(generation);
        _writingGeneration = generation;
        await _write(tokens.encode());
      });
      _checkGeneration(generation);
      _publish(tokens);
    } on AnythinkException catch (error) {
      if (error.kind == AnythinkErrorKind.storage &&
          generation == _generation &&
          !_closed) {
        try {
          await _invalidate();
        } finally {
          // The server already issued this pair. Revoke it even if cleanup
          // in the local store also failed.
          if (_signingOut == null) {
            try {
              await _post('logout', body: {'token': tokens.refreshToken});
            } on AnythinkException {
              // The original storage error remains the caller's failure.
            }
          }
        }
      }
      rethrow;
    } finally {
      if (_writingGeneration == generation) _writingGeneration = null;
    }
  }

  void _publish(_SessionTokens tokens) {
    _restored = true;
    _tokens = tokens;
    _throttle = null;
    final snapshot = AnythinkSession(expiresAt: tokens.expiresAt);
    _session = snapshot;
    _changes.add(snapshot);
  }

  Future<_SessionTokens?> _invalidate({bool readStored = false}) {
    _generation++;
    _signingIn = false;
    _refreshing = null;
    _rotatingFrom = null;
    _restoring = null;
    _restored = true;
    _tokens = null;
    _throttle = null;
    if (_session != null) _changes.add(null);
    _session = null;
    return _inStore(() async {
      try {
        final value = readStored ? await _read() : null;
        return value == null ? null : _SessionTokens.fromStorage(value);
      } on FormatException {
        return null;
      } finally {
        await _write(null);
      }
    });
  }

  Future<String?> _read() async {
    try {
      return await _store.read(_storeKey);
    } catch (_) {
      throw const AnythinkException(AnythinkErrorKind.storage);
    }
  }

  Future<void> _write(String? value) async {
    try {
      await _store.write(_storeKey, value);
    } catch (_) {
      throw const AnythinkException(AnythinkErrorKind.storage);
    }
  }

  Future<T> _inStore<T>(Future<T> Function() work) {
    final previous = _storageTail;
    final result = previous == null
        ? Future<T>.microtask(work)
        : previous.then((_) => work());
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _storageTail = tail;
    unawaited(
      tail.then((_) {
        if (identical(_storageTail, tail)) _storageTail = null;
      }),
    );
    return result;
  }

  bool _shouldRefresh(_SessionTokens tokens) =>
      !_clock().toUtc().add(_refreshSkew).isBefore(tokens.expiresAt);

  _SessionTokens _requireTokens() =>
      _tokens ?? (throw const AnythinkException(AnythinkErrorKind.signedOut));

  void _ensureOpen() {
    if (_closed) throw const AnythinkException(AnythinkErrorKind.closed);
  }

  void _checkGeneration(int generation) {
    _ensureOpen();
    if (generation != _generation) {
      throw const AnythinkException(AnythinkErrorKind.sessionChanged);
    }
  }

  Future<void> _close() {
    final unfinishedRotation =
        _rotatingFrom != null && identical(_tokens, _rotatingFrom);
    final unfinishedSignIn =
        _writingGeneration == _generation && _tokens == null;
    _closed = true;
    _tokens = null;
    _session = null;
    unawaited(_changes.close());
    if (unfinishedRotation || unfinishedSignIn) {
      // Do not restore a potentially spent refresh token or an unpublished
      // sign-in that was interrupted while the store was being updated.
      return _inStore(() => _write(null));
    }
    return _storageTail ?? Future.value();
  }
}
