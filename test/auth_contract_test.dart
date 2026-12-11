import 'dart:async';
import 'dart:convert';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _tokenRoute = 'auth/v1/token';
const _firstBearer = 'Bearer access-fixture';
const _rotatedBearer = 'Bearer access-rotated';

AnythinkClient _client(FutureOr<http.Response> Function(http.Request) handler) {
  final transport = MockClient((request) async {
    expect(request.url.host, 'api.my.anythink.cloud');
    expect(request.url.pathSegments.take(2), ['org', '42']);
    expect(request.followRedirects, isFalse);
    expect(request.headers, isNot(contains('x-api-key')));
    if (_route(request) == _tokenRoute) {
      return _session('fixture');
    }
    return handler(request);
  });
  final client = AnythinkClient(
    project: AnythinkProject.cloud(id: '42'),
    httpClient: transport,
  );
  addTearDown(transport.close);
  addTearDown(client.close);
  return client;
}

String _route(http.Request request) =>
    request.url.pathSegments.skip(2).join('/');

http.Response _json(Object? value) => http.Response(jsonEncode(value), 200);

http.Response _session(String suffix) => _json({
  'access_token': 'access-$suffix',
  'refresh_token': 'refresh-$suffix',
  'expires_in': 1800,
});

Future<AnythinkSession> _signIn(AnythinkClient client) => client.auth
    .signInWithPassword(email: 'test@example.test', password: 'fixture');

Matcher _failure(AnythinkErrorKind kind, {int? statusCode}) {
  final matcher = isA<AnythinkException>().having(
    (error) => error.kind,
    'kind',
    kind,
  );
  return statusCode == null
      ? matcher
      : matcher.having((error) => error.statusCode, 'status', statusCode);
}

void main() {
  test(
    'updates only the active project user profile with the documented body',
    () async {
      final client = _client((request) {
        expect(_route(request), 'users/me');
        expect(request.method, 'PUT');
        expect(request.headers['authorization'], _firstBearer);
        expect(jsonDecode(request.body), {
          'first_name': 'Ada',
          'last_name': 'Lovelace',
        });
        return http.Response('', 204);
      });
      await _signIn(client);
      await client.auth.updateProfile(firstName: 'Ada', lastName: 'Lovelace');
      expect(client.auth.session, isNotNull);
    },
  );

  test('returns role and permission hints as documented', () async {
    final client = _client((request) {
      expect(request.method, 'GET');
      expect(request.headers['authorization'], _firstBearer);
      switch (_route(request)) {
        case 'users/me':
          return _json({
            'id': 12,
            'role_name': 'Retail & Customer',
            'can_access_any_api': false,
          });
        case 'users/me/permissions':
          return _json([
            {
              'name': 'orders:read',
              'description': 'Read order',
              'is_active': true,
            },
          ]);
        case 'users/me/has-permission':
          expect(request.url.queryParameters, {
            'permissionName': 'orders:read',
          });
          return _json(true);
        case 'users/me/has-role':
          expect(request.url.queryParameters, {
            'roleName': 'Retail & Customer',
          });
          return _json(true);
        case 'users/me/is-admin':
          return _json(false);
      }
      fail('Unexpected request');
    });
    await _signIn(client);
    expect((await client.auth.getCurrentUser()).canAccessApi, isFalse);
    final permissions = await client.auth.listPermissions();
    expect(permissions.single.name, 'orders:read');
    expect(permissions.single.description, 'Read order');
    expect(permissions.single.isActive, isTrue);
    expect(() => permissions.clear(), throwsUnsupportedError);
    expect(await client.auth.hasPermission('orders:read'), isTrue);
    expect(await client.auth.hasRole('Retail & Customer'), isTrue);
    expect(await client.auth.isAdministrator(), isFalse);
  });

  test(
    'rejects malformed account responses without treating them as false',
    () async {
      final client = _client((request) {
        if (request.method == 'PUT') return _json({'ok': true});
        return _json(switch (_route(request)) {
          'users/me' => {'id': 1, 'can_access_any_api': 'yes'},
          'users/me/permissions' => [
            {'name': 12},
          ],
          'users/me/is-admin' => {'is_admin': false},
          _ => fail('Unexpected route'),
        });
      });
      await _signIn(client);
      final protocol = _failure(AnythinkErrorKind.protocol, statusCode: 200);
      await expectLater(client.auth.getCurrentUser(), throwsA(protocol));
      await expectLater(client.auth.listPermissions(), throwsA(protocol));
      await expectLater(client.auth.isAdministrator(), throwsA(protocol));
      await expectLater(
        client.auth.updateProfile(firstName: 'Ada', lastName: 'Lovelace'),
        throwsA(protocol),
      );
    },
  );

  test(
    'replays denied account reads with rotated credentials only once',
    () async {
      final calls = <String>[];
      final client = _client((request) {
        calls.add(_route(request));
        if (_route(request) == 'auth/v1/refresh') {
          expect(request.headers, isNot(contains('authorization')));
          expect(jsonDecode(request.body), {'token': 'refresh-fixture'});
          return _session('rotated');
        }
        expect(_route(request), 'users/me/has-permission');
        expect(request.url.queryParameters, {'permissionName': 'orders:read'});
        if (request.headers['authorization'] == _firstBearer) {
          return http.Response('', 401);
        }
        expect(request.headers['authorization'], _rotatedBearer);
        return _json(true);
      });
      await _signIn(client);
      expect(await client.auth.hasPermission('orders:read'), isTrue);
      expect(calls, [
        'users/me/has-permission',
        'auth/v1/refresh',
        'users/me/has-permission',
      ]);
    },
  );

  test(
    'rejects signed-out account access and never replays a profile update',
    () async {
      var profileWrites = 0;
      final client = _client((request) {
        expect(_route(request), 'users/me');
        profileWrites++;
        return http.Response('', 401);
      });
      final denied = throwsA(_failure(AnythinkErrorKind.signedOut));
      await expectLater(client.auth.listPermissions(), denied);
      await expectLater(
        client.auth.updateProfile(firstName: 'Ada', lastName: 'Lovelace'),
        denied,
      );
      await expectLater(client.auth.hasPermission(' '), throwsArgumentError);
      await expectLater(client.auth.hasRole(' '), throwsArgumentError);
      expect(profileWrites, 0);

      await _signIn(client);
      await expectLater(
        client.auth.updateProfile(firstName: 'Ada', lastName: 'Lovelace'),
        throwsA(_failure(AnythinkErrorKind.http, statusCode: 401)),
      );
      expect(profileWrites, 1);
    },
  );
}
