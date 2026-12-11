import 'dart:convert';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _project = AnythinkProject.cloud(id: '42');

AnythinkClient _client(http.Response Function(http.Request) handle) {
  final transport = MockClient((request) async {
    if (request.url.path == '/org/42/auth/v1/token') {
      return _json({
        'access_token': 'app-test-token',
        'refresh_token': 'app-test-refresh',
        'expires_in': 3600,
      });
    }
    return handle(request);
  });
  final client = AnythinkClient(project: _project, httpClient: transport);
  addTearDown(transport.close);
  addTearDown(client.close);
  return client;
}

Future<AnythinkSession> _signIn(AnythinkClient client) => client.auth
    .signInWithPassword(email: 'tester@example.test', password: 'fixture');

http.Response _json(Object value, {int statusCode = 200}) =>
    http.Response(jsonEncode(value), statusCode);

void main() {
  test('VAPID key is anonymous before and after sign-in', () async {
    final client = _client((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/org/42/push/vapid-public-key');
      expect(request.headers, isNot(contains('authorization')));
      return _json({'public_key': 'fixture-vapid-key'});
    });

    expect(await client.push.getVapidPublicKey(), 'fixture-vapid-key');
    await _signIn(client);
    expect(await client.push.getVapidPublicKey(), 'fixture-vapid-key');
  });

  test(
    'VAPID key preserves HTTP failure and rejects bad success data',
    () async {
      var response = _json({
        'message': 'provider unavailable',
      }, statusCode: 503);
      final client = _client((_) => response);

      await expectLater(
        client.push.getVapidPublicKey(),
        throwsA(
          isA<AnythinkException>()
              .having((error) => error.kind, 'kind', AnythinkErrorKind.http)
              .having((error) => error.statusCode, 'status', 503),
        ),
      );

      for (final value in [null, 42, '  ']) {
        response = _json({'public_key': value});
        await expectLater(
          client.push.getVapidPublicKey(),
          throwsA(
            isA<AnythinkException>()
                .having(
                  (error) => error.kind,
                  'kind',
                  AnythinkErrorKind.protocol,
                )
                .having((error) => error.statusCode, 'status', 200),
          ),
        );
      }
    },
  );

  test('offer redemption scopes the request only when asked', () async {
    const subscriptionId = '3fd075d0-244e-4dbd-9e93-e039ac9f6410';
    final requestedSubscriptions = <String?>[];
    final client = _client((request) {
      expect(request.method, 'POST');
      expect(
        request.url.path,
        '/org/42/integrations/anythinkpay/offers/me/redeem/WELCOME',
      );
      expect(request.headers['authorization'], 'Bearer app-test-token');
      expect(request.body, isEmpty);
      requestedSubscriptions.add(
        request.url.queryParameters['subscription_id'],
      );
      return _json({'success': false, 'rejection_reason': 'Already redeemed'});
    });
    await _signIn(client);

    final scoped = await client.payments.redeemOffer(
      'WELCOME',
      subscriptionId: subscriptionId,
    );
    expect(scoped.success, isFalse);
    expect(scoped.rejectionReason, 'Already redeemed');
    await client.payments.redeemOffer('WELCOME');
    await expectLater(
      client.payments.redeemOffer('WELCOME', subscriptionId: '  '),
      throwsArgumentError,
    );
    expect(requestedSubscriptions, [subscriptionId, null]);
  });
}
