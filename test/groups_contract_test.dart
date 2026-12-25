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

http.Response _json(Object? value, {int statusCode = 200}) =>
    http.Response(jsonEncode(value), statusCode);

const _membership = {
  'group_id': 7,
  'group_name': 'Team',
  'role_id': 3,
  'role': 'Member',
  'can_read_group_data': true,
};
const _member = {
  'id': 11,
  'group_id': 7,
  'user_id': 8,
  'role_id': 3,
  'role': 'Member',
  'user': {'id': 8, 'first_name': 'Fixture'},
};
const _invite = {
  'id': 12,
  'group_id': 7,
  'group_name': 'Team',
  'role_id': 3,
  'role': 'Member',
  'kind': 'request',
  'status': 'pending',
  'expires_at': '2027-01-01T00:00:00Z',
};

void main() {
  test(
    'all group routes use the expected credentials and wire bodies',
    () async {
      final calls = <String>[];
      final client = _client((request) {
        final route = '${request.method} ${request.url.path.substring(7)}';
        calls.add(route);
        final Object? body = request.body.isEmpty
            ? null
            : jsonDecode(request.body);
        if (route == 'GET /group-invites/fixture-token') {
          expect(request.headers, isNot(contains('authorization')));
          return _json({
            'group_id': 7,
            'group_name': 'Team',
            'role': 'Member',
            'invited_by': 'Fixture admin',
          });
        }
        expect(request.headers['authorization'], 'Bearer app-test-token');
        switch (route) {
          case 'GET /groups/mine':
            return _json([_membership]);
          case 'GET /groups/invites/mine':
            return _json([_invite]);
          case 'POST /groups/join':
            expect(body, {'code': 'fixture-code'});
            return _json({'status': 'requested', 'request': _invite});
          case 'POST /group-invites/fixture-token/accept':
          case 'POST /groups/invites/12/accept':
            expect(body, isNull);
            return _json(_member);
          case 'POST /groups/invites/12/decline':
          case 'POST /groups/7/invites/12/decline':
            expect(body, isNull);
            return _json(_invite);
          case 'GET /groups/7/members':
            return _json([_member]);
          case 'PUT /groups/7/members/11':
            expect(body, {'role_id': 3});
            return http.Response('', 204);
          case 'DELETE /groups/7/members/11':
          case 'DELETE /groups/invites/12':
          case 'DELETE /groups/7/invites/12':
            expect(body, isNull);
            return http.Response('', 204);
          case 'POST /groups/7/invites':
            if (calls
                    .where((route) => route == 'POST /groups/7/invites')
                    .length ==
                1) {
              expect(body, {
                'kind': 'invite',
                'role_id': 3,
                'email': 'fixture@example.test',
              });
            } else {
              expect(body, {'kind': 'code', 'role_id': 3});
            }
            return _json(_invite);
          case 'GET /groups/7/invites':
            expect(request.url.queryParameters, {'status': 'pending'});
            return _json([_invite]);
          case 'POST /groups/7/invites/12/approve':
            expect(
              body,
              calls
                          .where(
                            (route) =>
                                route == 'POST /groups/7/invites/12/approve',
                          )
                          .length ==
                      1
                  ? <String, Object?>{}
                  : {'role_id': 3},
            );
            return _json(_member);
          default:
            fail('Unexpected group route: $route');
        }
      });
      await _signIn(client);
      final groups = client.groups;
      expect(
        (await groups.previewInvite('fixture-token'))?.invitedBy,
        'Fixture admin',
      );
      final memberships = await groups.listMine();
      expect(memberships.single.groupId, 7);
      expect(memberships.single.canReadGroupData, isTrue);
      expect(memberships.single.canManageGroup, isFalse);
      expect(() => memberships.clear(), throwsUnsupportedError);
      expect(
        (await groups.listMyInvites()).single.expiresAt,
        DateTime.utc(2027),
      );
      final result = await groups.join('fixture-code');
      expect(result.isPendingApproval, isTrue);
      expect(result.isJoined, isFalse);
      expect(result.request?.id, 12);
      expect((await groups.acceptInviteToken('fixture-token')).id, 11);
      expect((await groups.acceptMyInvite(12)).id, 11);
      expect((await groups.declineMyInvite(12)).id, 12);
      expect(await groups.withdrawMyRequest(12), isNull);
      final member = (await groups.listMembers(7)).single;
      expect(member.user?.email, isNull);
      expect(member.user?.firstName, 'Fixture');
      expect(await groups.updateMemberRole(7, 11, roleId: 3), isNull);
      await groups.removeMember(7, 11);
      await groups.inviteByEmail(7, email: 'fixture@example.test', roleId: 3);
      await groups.createJoinCode(7, roleId: 3);
      expect((await groups.listInvites(7, status: 'pending')).single.id, 12);
      expect(await groups.revokeInvite(7, 12), isNull);
      await groups.approveRequest(7, 12);
      await groups.approveRequest(7, 12, roleId: 3);
      await groups.declineRequest(7, 12);
      expect(calls, hasLength(18));
    },
  );

  test(
    'join responses distinguish actual membership and pending approval',
    () async {
      Object? response = {'status': 'joined', 'member': _member};
      final client = _client((_) => _json(response));
      await _signIn(client);
      expect((await client.groups.join('fixture')).isJoined, isTrue);
      response = {'status': 'future-status', 'member': _member};
      final unknown = await client.groups.join('fixture');
      expect(unknown.isJoined, isFalse);
      expect(unknown.isPendingApproval, isFalse);
      for (final malformed in [
        {'status': 'joined'},
        {'status': 'requested', 'member': _member},
        {
          'status': 'joined',
          'member': {..._member, 'id': 0},
        },
      ]) {
        response = malformed;
        await expectLater(
          client.groups.join('fixture'),
          throwsA(
            isA<AnythinkException>().having(
              (error) => error.kind,
              'kind',
              AnythinkErrorKind.protocol,
            ),
          ),
        );
      }
    },
  );

  test(
    'null lists and anonymous previews are safe; failures are not replayed',
    () async {
      var requests = 0;
      final client = _client((request) {
        requests++;
        if (request.method == 'GET') return _json(null);
        return _json({'message': 'permission denied'}, statusCode: 403);
      });
      expect(await client.groups.previewInvite('fixture'), isNull);
      await _signIn(client);
      expect(await client.groups.listMine(), isEmpty);
      expect(await client.groups.listMyInvites(), isEmpty);
      await expectLater(
        client.groups.approveRequest(7, 12),
        throwsA(
          isA<AnythinkException>().having(
            (error) => error.statusCode,
            'status',
            403,
          ),
        ),
      );
      expect(requests, 4);
      expect(() => client.groups.listMembers(0), throwsArgumentError);
      expect(
        () => client.groups.inviteByEmail(7, email: ' ', roleId: 3),
        throwsArgumentError,
      );
      await expectLater(
        client.groups.previewInvite('../private'),
        throwsArgumentError,
      );
      await expectLater(
        client.groups.acceptInviteToken('path%2Fsegment'),
        throwsArgumentError,
      );
      expect(requests, 4);
    },
  );
}
