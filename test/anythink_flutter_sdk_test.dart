import 'dart:async';
import 'dart:convert';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _email = 'dev+fixture@example.test';
const _password = 'fixture-password';
final _epoch = DateTime.utc(2026, 12, 10);

TypeMatcher<AnythinkException> _error(AnythinkErrorKind kind, [int? status]) {
  final matcher = isA<AnythinkException>().having((e) => e.kind, 'kind', kind);
  return status == null
      ? matcher
      : matcher.having((e) => e.statusCode, 'status', status);
}

http.Response _json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status);

http.Response _session(String version, {int expires = 1800}) => _json({
  'access_token': 'access-$version',
  'refresh_token': 'refresh-$version',
  'expires_in': expires,
});

String _route(http.BaseRequest request) =>
    request.url.pathSegments.skip(2).join('/');

AnythinkClient _client(
  FutureOr<http.Response> Function(http.Request) handler, {
  AnythinkSessionStore? store,
  DateTime Function()? clock,
  AnythinkProject? project,
}) {
  final httpClient = MockClient((request) async => handler(request));
  final client = AnythinkClient(
    project: project ?? AnythinkProject.cloud(id: '42'),
    httpClient: httpClient,
    sessionStore: store,
    clock: clock ?? () => _epoch,
  );
  addTearDown(httpClient.close);
  addTearDown(client.close);
  return client;
}

Future<AnythinkSession> _signIn(AnythinkClient client) =>
    client.auth.signInWithPassword(email: _email, password: _password);

Future<Object?> _records(AnythinkClient client) => client.requestJson(
  AnythinkMethod.get,
  ['entities', 'orders', 'items'],
  authMode: AnythinkAuthMode.signedIn,
);

void main() {
  test('normalizes the origin and rejects non-project configuration', () {
    final project = AnythinkProject(
      id: '42',
      origin: Uri.parse('HTTPS://EXAMPLE.test:443/'),
    );
    expect(project.baseUri.toString(), 'https://example.test/org/42');
    for (final origin in [
      'http://example.test',
      'https://example.test/path',
      'https://example.test/?',
      'https://example.test/#',
      'https://name@example.test',
    ]) {
      expect(
        () => AnythinkProject(id: '42', origin: Uri.parse(origin)),
        throwsArgumentError,
        reason: origin,
      );
    }
    expect(() => AnythinkProject.cloud(id: '42\n'), throwsArgumentError);
  });

  test('matches sign-in, users/me and logout wire contracts', () async {
    final seen = <String>[];
    final client = _client((request) {
      seen.add(_route(request));
      expect(request.url.host, 'api.my.anythink.cloud');
      expect(request.url.pathSegments.take(2), ['org', '42']);
      expect(request.followRedirects, isFalse);
      switch (_route(request)) {
        case 'auth/v1/token':
          expect(request.method, 'POST');
          expect(request.headers, isNot(contains('authorization')));
          expect(jsonDecode(request.body), {
            'email': _email,
            'password': _password,
          });
          return _session('one');
        case 'users/me':
          expect(request.method, 'GET');
          expect(request.headers['authorization'], 'Bearer access-one');
          return _json({
            'id': 5,
            'gid': 'gid-fixture',
            'email': _email,
            'permissions': [
              {'name': 'orders:read', 'is_active': true},
            ],
            'future_field': 21,
          });
        case 'auth/v1/logout':
          expect(request.method, 'POST');
          expect(request.headers, isNot(contains('authorization')));
          expect(jsonDecode(request.body), {'token': 'refresh-one'});
          return http.Response('', 200);
        default:
          fail('Unexpected request');
      }
    });
    final events = client.auth.sessionChanges.take(3).toList();
    final signedIn = await _signIn(client);
    expect(signedIn.expiresAt, _epoch.add(const Duration(minutes: 30)));
    final user = await client.auth.getCurrentUser();
    expect(user.id, 5);
    expect(user.permissions!.single.name, 'orders:read');
    await client.auth.signOut();
    expect(await events, [null, signedIn, null]);
    expect(seen, ['auth/v1/token', 'users/me', 'auth/v1/logout']);
    expect(client.auth.session, isNull);
  });

  for (final provider in AnythinkIdentityProvider.values) {
    test('exchanges ${provider.name} native credentials', () async {
      final client = _client((request) {
        expect(_route(request), 'auth/v1/native/${provider.name}');
        expect(request.method, 'POST');
        expect(request.headers, isNot(contains('authorization')));
        expect(jsonDecode(request.body), {
          'identity_token': 'fixture-identity',
          'user_identifier': 'fixture-subject',
          'given_name': 'Ada',
        });
        return _session('native');
      });
      await client.auth.signInWithNativeCredential(
        provider: provider,
        identityToken: 'fixture-identity',
        userIdentifier: 'fixture-subject',
        givenName: 'Ada',
      );
      expect(client.auth.session, isNotNull);
    });
  }

  test('uses documented account lifecycle methods and body shapes', () async {
    final captured = <http.Request>[];
    final client = _client((request) {
      captured.add(request);
      return switch (_route(request)) {
        'auth/v1/token' => _session('one'),
        'auth/v1/register' => http.Response('Registration successful', 200),
        'auth/v1/confirm-email' => http.Response(
          'Confirmation successful',
          200,
        ),
        _ => http.Response('', 204),
      };
    });
    await client.auth.register(
      email: _email,
      password: _password,
      firstName: 'Ada',
      lastName: 'Lovelace',
    );
    await client.auth.confirmEmail(email: _email, token: 'confirmation-code');
    await client.auth.resendConfirmationEmail(email: _email);
    await client.auth.sendPasswordReset(email: _email);
    await client.auth.confirmPasswordReset(
      email: _email,
      token: 'reset-code',
      newPassword: 'fixture-replacement',
    );
    expect(client.auth.session, isNull);
    await _signIn(client);
    await client.auth.changePassword(
      currentPassword: _password,
      newPassword: 'fixture-replacement',
    );
    expect(captured.map((r) => '${r.method} ${_route(r)}'), [
      'POST auth/v1/register',
      'POST auth/v1/confirm-email',
      'POST auth/v1/resend-confirm-email',
      'POST auth/v1/send-password-reset',
      'POST auth/v1/confirm-password-reset',
      'POST auth/v1/token',
      'PUT users/me/password',
    ]);
    expect(jsonDecode(captured[0].body), {
      'email': _email,
      'password': _password,
      'first_name': 'Ada',
      'last_name': 'Lovelace',
    });
    expect(jsonDecode(captured[1].body), {
      'email': _email,
      'token': 'confirmation-code',
    });
    for (final request in captured.getRange(2, 4)) {
      expect(request.url.queryParameters, {'email': _email});
      expect(request.body, isEmpty);
    }
    expect(jsonDecode(captured[4].body), {
      'email': _email,
      'token': 'reset-code',
      'password': 'fixture-replacement',
    });
    expect(jsonDecode(captured.last.body), {
      'current_password': _password,
      'new_password': 'fixture-replacement',
    });
    expect(captured.last.headers['authorization'], 'Bearer access-one');
  });

  test('persists the rotated pair and isolates origin and project', () async {
    final store = MemorySessionStore();
    var now = _epoch;
    final first = _client((request) => _session('one'), store: store);
    await _signIn(first);
    await first.close();
    now = now.add(const Duration(minutes: 31));
    final other = _client(
      (_) => fail('Different projects must not exchange saved credentials.'),
      store: store,
      project: AnythinkProject.cloud(id: '43'),
    );
    final otherOrigin = _client(
      (_) => fail('Different origins must not share saved credentials.'),
      store: store,
      project: AnythinkProject(id: '42', origin: Uri.https('api.example.test')),
    );
    expect(await other.auth.restore(), isNull);
    expect(await otherOrigin.auth.restore(), isNull);

    var rotations = 0;
    final reopened = _client(
      (request) {
        expect(_route(request), 'auth/v1/refresh');
        expect(request.headers, isNot(contains('authorization')));
        expect(jsonDecode(request.body), {'token': 'refresh-one'});
        rotations++;
        return _session('two');
      },
      store: store,
      clock: () => now,
    );
    final sessions = await Future.wait([
      reopened.auth.restore(),
      reopened.auth.restore(),
    ]);
    expect(rotations, 1);
    expect(sessions[0], same(sessions[1]));
    await reopened.close();

    final restored = _client(
      (request) {
        expect(_route(request), 'auth/v1/logout');
        expect(jsonDecode(request.body), {'token': 'refresh-two'});
        return http.Response('', 200);
      },
      store: store,
      clock: () => now,
    );
    expect(await restored.auth.restore(), isNotNull);
    await restored.auth.signOut();
    final signedOut = _client((_) => fail('Expected signed out'), store: store);
    expect(await signedOut.auth.restore(), isNull);
  });

  test(
    'coalesces overlapping 401s and reuses the new token for late 401s',
    () async {
      final allStarted = Completer<void>();
      final late401 = Completer<http.Response>();
      final rotation = Completer<http.Response>();
      final refreshStarted = Completer<void>();
      var oldRequests = 0;
      var refreshRequests = 0;
      var replays = 0;
      final client = _client((request) async {
        if (_route(request) == 'auth/v1/token') return _session('one');
        if (_route(request) == 'auth/v1/refresh') {
          refreshRequests++;
          refreshStarted.complete();
          return rotation.future;
        }
        if (request.headers['authorization'] == 'Bearer access-two') {
          replays++;
          return _json({'items': <Object?>[]});
        }
        final ordinal = ++oldRequests;
        if (oldRequests == 3) allStarted.complete();
        await allStarted.future;
        return ordinal == 3 ? late401.future : http.Response('', 401);
      });
      await _signIn(client);
      final first = _records(client);
      final second = _records(client);
      final third = _records(client);
      await refreshStarted.future;
      rotation.complete(_session('two'));
      await Future.wait([first, second]);
      late401.complete(http.Response('', 401));
      await third;
      expect(refreshRequests, 1);
      expect(replays, 3);
    },
  );

  test('never replays a write, a second 401, or a forbidden read', () async {
    var refreshes = 0;
    var gets = 0;
    var writes = 0;
    final client = _client((request) {
      switch (_route(request)) {
        case 'auth/v1/token':
          return _session('one');
        case 'auth/v1/refresh':
          refreshes++;
          return _session('two');
        case 'forbidden':
          return http.Response('', 403);
      }
      if (request.method == 'GET') {
        gets++;
      } else {
        writes++;
      }
      return http.Response('', 401);
    });
    await _signIn(client);
    await expectLater(
      client.requestJson(
        AnythinkMethod.post,
        ['records'],
        authMode: AnythinkAuthMode.signedIn,
        body: {},
      ),
      throwsA(_error(AnythinkErrorKind.http, 401)),
    );
    await expectLater(
      client.requestJson(AnythinkMethod.get, [
        'forbidden',
      ], authMode: AnythinkAuthMode.signedIn),
      throwsA(_error(AnythinkErrorKind.http, 403)),
    );
    expect(refreshes, 0);
    await expectLater(
      _records(client),
      throwsA(_error(AnythinkErrorKind.http, 401)),
    );
    expect([refreshes, gets, writes], [1, 2, 1]);
  });

  for (final status in [401, 503, 200]) {
    test('clears local credentials after refresh failure ($status)', () async {
      final store = MemorySessionStore();
      final client = _client(
        (request) => _route(request) == 'auth/v1/token'
            ? _session('one')
            : http.Response('missing token pair', status),
        store: store,
      );
      await _signIn(client);
      await expectLater(
        client.auth.refreshSession(),
        throwsA(
          _error(
            status == 401
                ? AnythinkErrorKind.signedOut
                : AnythinkErrorKind.refreshUncertain,
            status,
          ),
        ),
      );
      expect(client.auth.session, isNull);
      final reopened = _client(
        (_) => fail('Stored pair was not cleared'),
        store: store,
      );
      expect(await reopened.auth.restore(), isNull);
    });
  }

  test(
    '429 preserves the session and suppresses refresh until retry time',
    () async {
      var now = _epoch;
      var refreshes = 0;
      final client = _client((request) {
        if (_route(request) == 'auth/v1/token') return _session('one');
        if (++refreshes == 1) return _json({'retry_after': 5}, 429);
        return _session('two');
      }, clock: () => now);
      final signedIn = await _signIn(client);
      await expectLater(
        client.auth.refreshSession(),
        throwsA(_error(AnythinkErrorKind.http, 429)),
      );
      await expectLater(
        client.auth.refreshSession(),
        throwsA(_error(AnythinkErrorKind.http, 429)),
      );
      expect(client.auth.session, same(signedIn));
      expect(refreshes, 1);
      now = now.add(const Duration(seconds: 5));
      await client.auth.refreshSession();
      expect(refreshes, 2);
    },
  );

  test(
    'sign-out revokes a rotation already waiting on persistent storage',
    () async {
      final store = _GatedStore();
      final client = _client((request) {
        switch (_route(request)) {
          case 'auth/v1/token':
            return _session('one');
          case 'auth/v1/refresh':
            return _session('two');
          case 'auth/v1/logout':
            expect(jsonDecode(request.body), {'token': 'refresh-two'});
            return http.Response('', 200);
        }
        fail('Unexpected request after logout');
      }, store: store);
      await _signIn(client);
      final rotation = expectLater(
        client.auth.refreshSession(),
        throwsA(_error(AnythinkErrorKind.sessionChanged)),
      );
      await store.rotatedWriteStarted.future;
      final signedOut = client.auth.signOut();
      expect(client.auth.session, isNull);
      store.allowRotatedWrite.complete();
      await Future.wait([rotation, signedOut]);
      expect(store.value, isNull);
    },
  );

  test(
    'late signed-in data cannot reach the app after an account switch',
    () async {
      final response = Completer<http.Response>();
      final started = Completer<void>();
      var signIns = 0;
      final client = _client((request) {
        switch (_route(request)) {
          case 'auth/v1/token':
            return _session('${++signIns}');
          case 'auth/v1/logout':
            return http.Response('', 200);
          default:
            expect(request.headers['authorization'], 'Bearer access-1');
            started.complete();
            return response.future;
        }
      });
      await _signIn(client);
      final read = expectLater(
        _records(client),
        throwsA(_error(AnythinkErrorKind.sessionChanged)),
      );
      await started.future;
      await client.auth.signOut();
      await _signIn(client);
      response.complete(http.Response('', 401));
      await read;
    },
  );

  test('sign-in is not published before durable storage succeeds', () async {
    final store = _GatedStore()..failWrite = true;
    var revocations = 0;
    final client = _client((request) {
      if (_route(request) == 'auth/v1/token') return _session('one');
      expect(_route(request), 'auth/v1/logout');
      expect(jsonDecode(request.body), {'token': 'refresh-one'});
      revocations++;
      return http.Response('', 200);
    }, store: store);
    await expectLater(
      _signIn(client),
      throwsA(_error(AnythinkErrorKind.storage)),
    );
    expect(client.auth.session, isNull);
    expect(store.value, isNull);
    expect(revocations, 1);
  });

  test('close clears the durable pair during an unfinished refresh', () async {
    final store = _GatedStore();
    final started = Completer<void>();
    final reply = Completer<http.Response>();
    final client = _client((request) {
      if (_route(request) == 'auth/v1/token') return _session('one');
      expect(_route(request), 'auth/v1/refresh');
      started.complete();
      return reply.future;
    }, store: store);
    await _signIn(client);
    final rotating = expectLater(
      client.auth.refreshSession(),
      throwsA(_error(AnythinkErrorKind.closed)),
    );
    await started.future;
    await client.close();
    reply.complete(_session('two'));
    await rotating;
    final reopened = _client(
      (_) => fail('Unexpected HTTP request'),
      store: store,
    );
    expect(await reopened.auth.restore(), isNull);
  });

  test('close cannot leave an unpublished sign-in in the store', () async {
    final store = _GatedStore();
    final client = _client((_) => _session('two'), store: store);
    final signIn = expectLater(
      _signIn(client),
      throwsA(_error(AnythinkErrorKind.closed)),
    );
    await store.rotatedWriteStarted.future;
    final closing = client.close();
    store.allowRotatedWrite.complete();
    await closing;
    await signIn;
    expect(store.value, isNull);
  });

  test('keeps local logout even if remote revocation fails', () async {
    final client = _client(
      (request) => _route(request) == 'auth/v1/token'
          ? _session('one')
          : http.Response('', 503),
    );
    await _signIn(client);
    await expectLater(
      client.auth.signOut(),
      throwsA(_error(AnythinkErrorKind.http, 503)),
    );
    expect(client.auth.session, isNull);
    await expectLater(
      _records(client),
      throwsA(_error(AnythinkErrorKind.signedOut)),
    );
  });

  test('a rejected password exchange never triggers refresh', () async {
    var calls = 0;
    final client = _client((request) {
      calls++;
      expect(_route(request), 'auth/v1/token');
      return http.Response('Invalid email or password', 401);
    });
    await expectLater(
      _signIn(client),
      throwsA(_error(AnythinkErrorKind.http, 401)),
    );
    expect(calls, 1);
    expect(client.auth.session, isNull);
  });

  test('deletes a corrupt stored pair and reports a storage error', () async {
    final store = _GatedStore()..value = '{"access_token":"incomplete"}';
    final client = _client(
      (_) => fail('A corrupt session reached HTTP'),
      store: store,
    );
    await expectLater(
      client.auth.restore(),
      throwsA(_error(AnythinkErrorKind.storage)),
    );
    expect(store.value, isNull);
    expect(await client.auth.restore(), isNull);
  });

  test('logout before provider response revokes the late credential', () async {
    final provider = Completer<http.Response>();
    final requestStarted = Completer<void>();
    final client = _client((request) {
      switch (_route(request)) {
        case 'auth/v1/token':
          requestStarted.complete();
          return provider.future;
        case 'auth/v1/logout':
          expect(jsonDecode(request.body), {'token': 'refresh-late'});
          return http.Response('', 200);
        default:
          fail('Unexpected request');
      }
    });
    final signIn = expectLater(
      _signIn(client),
      throwsA(_error(AnythinkErrorKind.sessionChanged)),
    );
    await requestStarted.future;
    final logout = client.auth.signOut();
    provider.complete(_session('late'));
    await Future.wait([signIn, logout]);
    expect(client.auth.session, isNull);
  });

  test(
    'interprets an HTTP-date Retry-After using the injected clock',
    () async {
      final client = _client(
        (_) => http.Response(
          '',
          429,
          headers: {'retry-after': 'Thu, 10 Dec 2026 00:00:05 GMT'},
        ),
      );
      await expectLater(
        client.requestJson(AnythinkMethod.get, [
          'search',
        ], authMode: AnythinkAuthMode.anonymous),
        throwsA(
          _error(AnythinkErrorKind.http, 429).having(
            (e) => e.retryAfter,
            'retry delay',
            const Duration(seconds: 5),
          ),
        ),
      );
    },
  );

  test(
    'provides trace and retry hints without leaking errors or URLs',
    () async {
      final client = _client(
        (request) => http.Response(
          jsonEncode({
            'traceId': 'trace-fixture',
            'message': 'secret-diagnostic',
            'retry_after': 15,
          }),
          429,
          headers: {'retry-after': '7'},
        ),
      );
      await expectLater(
        client.requestJson(
          AnythinkMethod.get,
          ['search'],
          authMode: AnythinkAuthMode.anonymous,
          query: {'q': 'private-query'},
        ),
        throwsA(
          _error(AnythinkErrorKind.http, 429)
              .having((e) => e.traceId, 'trace ID', 'trace-fixture')
              .having(
                (e) => e.retryAfter,
                'retry wait',
                const Duration(seconds: 7),
              )
              .having(
                (e) => e.toString(),
                'rendered error',
                isNot(contains(RegExp('secret|private-query'))),
              ),
        ),
      );
    },
  );

  test(
    'confines paths and omits bearer credentials from anonymous calls',
    () async {
      var calls = 0;
      final client = _client((request) {
        calls++;
        if (_route(request) == 'auth/v1/token') return _session('one');
        expect(request.url.pathSegments, ['org', '42', 'records', 'a?b#c']);
        expect(request.url.queryParameters, {'q': 'a+b & x'});
        expect(request.headers, isNot(contains('authorization')));
        return http.Response(
          '',
          302,
          headers: {'location': 'https://other.example'},
        );
      });
      await _signIn(client);
      for (final segment in [
        '..',
        '/',
        r'a\b',
        '%2e%2e',
        'https://other.example',
      ]) {
        await expectLater(
          client.requestJson(AnythinkMethod.get, [
            segment,
          ], authMode: AnythinkAuthMode.anonymous),
          throwsArgumentError,
        );
      }
      await expectLater(
        client.requestJson(
          AnythinkMethod.get,
          ['records', 'a?b#c'],
          authMode: AnythinkAuthMode.anonymous,
          query: {'q': 'a+b & x'},
        ),
        throwsA(_error(AnythinkErrorKind.http, 302)),
      );
      expect(calls, 2);
    },
  );

  test('limits streaming responses and times out a body read', () async {
    final stream = StreamController<List<int>>();
    addTearDown(() => unawaited(stream.close()));
    final transport = MockClient.streaming((request, _) async {
      final bytes = _route(request) == 'large'
          ? Stream.value(List.filled(9, 0))
          : stream.stream;
      return http.StreamedResponse(bytes, 200);
    });
    final client = AnythinkClient(
      project: AnythinkProject.cloud(id: '42'),
      httpClient: transport,
      maxResponseBytes: 8,
      requestTimeout: const Duration(milliseconds: 150),
    );
    addTearDown(client.close);
    await expectLater(
      client.requestJson(AnythinkMethod.get, [
        'large',
      ], authMode: AnythinkAuthMode.anonymous),
      throwsA(_error(AnythinkErrorKind.responseTooLarge, 200)),
    );
    await expectLater(
      client.requestJson(AnythinkMethod.get, [
        'slow',
      ], authMode: AnythinkAuthMode.anonymous),
      throwsA(_error(AnythinkErrorKind.timeout)),
    );
  });

  test(
    'cancels a response that an injected transport delivers after close',
    () async {
      final started = Completer<void>();
      final response = Completer<http.StreamedResponse>();
      final canceled = Completer<void>();
      final stream = StreamController<List<int>>(onCancel: canceled.complete);
      final transport = MockClient.streaming((_, _) {
        started.complete();
        return response.future;
      });
      addTearDown(transport.close);
      final client = AnythinkClient(
        project: AnythinkProject.cloud(id: '42'),
        httpClient: transport,
      );
      final request = expectLater(
        client.requestJson(AnythinkMethod.get, [
          'late',
        ], authMode: AnythinkAuthMode.anonymous),
        throwsA(_error(AnythinkErrorKind.closed)),
      );
      await started.future;
      await client.close();
      response.complete(http.StreamedResponse(stream.stream, 200));
      await request;
      await canceled.future.timeout(const Duration(seconds: 1));
      await stream.close();
    },
  );

  test('an opt-out preserves the 401 on a signed-in legacy GET', () async {
    var reads = 0;
    final client = _client((request) {
      if (_route(request) == 'auth/v1/token') return _session('one');
      expect(_route(request), 'legacy-action');
      reads++;
      return http.Response('', 401);
    });
    await _signIn(client);
    await expectLater(
      client.requestJson(
        AnythinkMethod.get,
        ['legacy-action'],
        authMode: AnythinkAuthMode.signedIn,
        retryUnauthorized: false,
      ),
      throwsA(_error(AnythinkErrorKind.http, 401)),
    );
    expect(reads, 1);
  });

  test('request inputs are captured before an asynchronous refresh', () async {
    final refreshStarted = Completer<void>();
    final refreshReply = Completer<http.Response>();
    final client = _client((request) {
      switch (_route(request)) {
        case 'auth/v1/token':
          return _session('one', expires: 1);
        case 'auth/v1/refresh':
          refreshStarted.complete();
          return refreshReply.future;
        case 'custom/submit':
          expect(request.headers['authorization'], 'Bearer access-two');
          expect(request.url.queryParameters, {'target': 'original'});
          expect(jsonDecode(request.body), {
            'values': ['original'],
          });
          return http.Response('', 204);
        default:
          fail('Unexpected route');
      }
    });
    await _signIn(client);
    final path = ['custom', 'submit'];
    final query = {'target': 'original'};
    final values = ['original'];
    final saved = client.requestJson(
      AnythinkMethod.post,
      path,
      authMode: AnythinkAuthMode.signedIn,
      query: query,
      body: {'values': values},
    );
    await refreshStarted.future;
    path[1] = 'changed';
    query['target'] = 'changed';
    values[0] = 'changed';
    refreshReply.complete(_session('two'));
    expect(await saved, isNull);
  });

  test(
    'invalid project paths are rejected before refreshing a session',
    () async {
      var requests = 0;
      final client = _client((request) {
        requests++;
        expect(_route(request), 'auth/v1/token');
        return _session('one', expires: 1);
      });
      await _signIn(client);
      await expectLater(
        client.requestJson(AnythinkMethod.get, [
          'entities',
          '..',
        ], authMode: AnythinkAuthMode.signedIn),
        throwsArgumentError,
      );
      expect(requests, 1);
    },
  );

  test('fractional rate-limit waits round up to a millisecond', () async {
    final client = _client((_) => _json({'retry_after': 0.2341}, 429));
    await expectLater(
      client.requestJson(AnythinkMethod.get, [
        'search',
      ], authMode: AnythinkAuthMode.anonymous),
      throwsA(
        _error(AnythinkErrorKind.http, 429).having(
          (error) => error.retryAfter,
          'retry wait',
          const Duration(milliseconds: 235),
        ),
      ),
    );
  });

  test(
    'honors the CLI rate-limit reset hint and validates trace fallbacks',
    () async {
      final unixSeconds = _epoch.millisecondsSinceEpoch ~/ 1000;
      final hints = [
        (429, '12', '{}', const Duration(seconds: 12)),
        (
          429,
          '${unixSeconds + 5}',
          '{"traceId":"bad trace"}',
          const Duration(seconds: 5),
        ),
        (429, '${unixSeconds - 5}', '{}', Duration.zero),
        (429, '12', '{"retry_after":2}', const Duration(seconds: 2)),
        (429, 'no timestamp', '{}', null),
        (503, '12', '{}', null),
      ];
      for (final (code, header, body, wait) in hints) {
        final client = _client(
          (_) => http.Response(
            body,
            code,
            headers: {
              'x-ratelimit-reset': header,
              'x-request-id': 'request-fixture',
            },
          ),
        );
        await expectLater(
          client.requestJson(AnythinkMethod.get, [
            'search',
          ], authMode: AnythinkAuthMode.anonymous),
          throwsA(
            _error(AnythinkErrorKind.http, code)
                .having((e) => e.retryAfter, 'retry hint', wait)
                .having((e) => e.traceId, 'trace ID', 'request-fixture'),
          ),
        );
      }
    },
  );

  test('whitespace-only success is an empty generic JSON response', () async {
    final client = _client((_) => http.Response(' \r\n\t ', 200));
    final result = await client.requestJson(AnythinkMethod.get, [
      'public-route',
    ], authMode: AnythinkAuthMode.anonymous);
    expect(result, isNull);
  });

  test(
    'close unblocks a request and retains ownership of an injected client',
    () async {
      final borrowed = _BorrowedClient();
      final client = AnythinkClient(
        project: AnythinkProject.cloud(id: '42'),
        httpClient: borrowed,
      );
      final request = expectLater(
        client.requestJson(AnythinkMethod.get, [
          'records',
        ], authMode: AnythinkAuthMode.anonymous),
        throwsA(_error(AnythinkErrorKind.closed)),
      );
      await borrowed.started.future;
      final closing = client.close();
      expect(client.close(), same(closing));
      await closing;
      await request;
      expect(borrowed.closed, isFalse);
      expect(await client.auth.sessionChanges.toList(), [null]);
    },
  );
}

final class _GatedStore implements AnythinkSessionStore {
  final rotatedWriteStarted = Completer<void>();
  final allowRotatedWrite = Completer<void>();
  String? value;
  bool failWrite = false;

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String? value) async {
    if (value != null && failWrite) throw StateError('unavailable store');
    if (value != null && value.contains('refresh-two')) {
      rotatedWriteStarted.complete();
      await allowRotatedWrite.future;
    }
    this.value = value;
  }
}

final class _BorrowedClient extends http.BaseClient {
  final started = Completer<void>();
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    started.complete();
    await (request as http.AbortableRequest).abortTrigger;
    throw http.RequestAbortedException();
  }

  @override
  void close() => closed = true;
}
