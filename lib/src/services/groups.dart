part of '../client.dart';

int _groupWireId(Object? value) {
  if (value is int && value > 0) return value;
  throw const FormatException('Expected a positive group identifier.');
}

/// A project-user listing. Email may be omitted by group permissions.
final class AnythinkGroupUser {
  AnythinkGroupUser._(AnythinkJson json)
    : id = _groupWireId(json['id']),
      firstName = json['first_name'] as String?,
      lastName = json['last_name'] as String?,
      email = json['email'] as String?;

  /// Numeric project user ID.
  final int id;

  /// Given name, when visible.
  final String? firstName;

  /// Family name, when visible.
  final String? lastName;

  /// Email address, when the server permits the caller to see it.
  final String? email;
}

/// A group and the active user's membership role, as returned by the server.
final class AnythinkGroupMembership {
  AnythinkGroupMembership._(AnythinkJson json)
    : groupId = _groupWireId(json['group_id']),
      groupName = json['group_name'] as String,
      roleId = _groupWireId(json['role_id']),
      role = json['role'] as String,
      canReadGroupData = (json['can_read_group_data'] as bool?) ?? false,
      canManageGroup = (json['can_manage_group'] as bool?) ?? false;

  /// Numeric group ID.
  final int groupId;

  /// Display name of the group.
  final String groupName;

  /// Numeric role assigned within this group.
  final int roleId;

  /// Display name of the membership role.
  final String role;

  /// Whether the role can read group-scoped data; absent means false.
  final bool canReadGroupData;

  /// Whether the role can manage members or invitations; absent means false.
  ///
  /// This is a UI hint, not a substitute for server authorization.
  final bool canManageGroup;
}

/// One group member and the role assigned within that group.
final class AnythinkGroupMember {
  AnythinkGroupMember._(AnythinkJson json)
    : id = _groupWireId(json['id']),
      groupId = _groupWireId(json['group_id']),
      userId = _groupWireId(json['user_id']),
      roleId = _groupWireId(json['role_id']),
      role = json['role'] as String,
      canReadGroupData = (json['can_read_group_data'] as bool?) ?? false,
      canManageGroup = (json['can_manage_group'] as bool?) ?? false,
      user = json['user'] == null
          ? null
          : AnythinkGroupUser._(_object(json['user']));

  /// Membership ID, distinct from the project user ID.
  final int id;

  /// ID of the group containing the membership.
  final int groupId;

  /// Project user ID of the member.
  final int userId;

  /// Numeric membership role ID.
  final int roleId;

  /// Display name of the membership role.
  final String role;

  /// Whether this member's role may read group-scoped data.
  final bool canReadGroupData;

  /// Whether this member's role may manage the group.
  final bool canManageGroup;

  /// User metadata visible to the caller, if present.
  final AnythinkGroupUser? user;
}

/// An email invite, join code, or request to join a group.
///
/// Invite email addresses and codes can be sensitive. Do not log or persist
/// them unnecessarily. The server determines validity and permissions.
final class AnythinkGroupInvite {
  AnythinkGroupInvite._(AnythinkJson json)
    : id = _groupWireId(json['id']),
      groupId = _groupWireId(json['group_id']),
      groupName = json['group_name'] as String,
      kind = json['kind'] as String,
      status = json['status'] as String,
      roleId = _groupWireId(json['role_id']),
      role = json['role'] as String,
      email = json['email'] as String?,
      code = json['code'] as String?,
      user = json['user'] == null
          ? null
          : AnythinkGroupUser._(_object(json['user'])),
      expiresAt = _timestamp(json['expires_at']);

  /// Identifier of this invitation, code, or request.
  final int id;

  /// Numeric group ID.
  final int groupId;

  /// Display name of the group.
  final String groupName;

  /// Server kind, such as invite, code, or request; unknown values preserved.
  final String kind;

  /// Server status, such as pending; unknown values preserved.
  final String status;

  /// Numeric role assigned or proposed for the membership.
  final int roleId;

  /// Display name of the assigned or proposed role.
  final String role;

  /// Recipient email, if visible.
  final String? email;

  /// Join code, if returned. Treat as a credential.
  final String? code;

  /// Requesting user metadata, if returned.
  final AnythinkGroupUser? user;

  /// UTC expiry time, if returned.
  final DateTime? expiresAt;
}

/// Anonymous preview of an emailed group invitation, not a membership.
final class AnythinkGroupInvitePreview {
  AnythinkGroupInvitePreview._(AnythinkJson json)
    : groupId = _groupWireId(json['group_id']),
      groupName = json['group_name'] as String,
      role = json['role'] as String,
      email = json['email'] as String?,
      invitedBy = json['invited_by'] as String?,
      expiresAt = _timestamp(json['expires_at']);

  /// Numeric group ID.
  final int groupId;

  /// Display name of the invited group.
  final String groupName;

  /// Display name of the invited role.
  final String role;

  /// Recipient email, when returned.
  final String? email;

  /// Name of the inviter, if returned.
  final String? invitedBy;

  /// UTC expiry time, if returned.
  final DateTime? expiresAt;
}

/// Result of joining a group by code.
final class AnythinkGroupJoinResult {
  AnythinkGroupJoinResult._(AnythinkJson json)
    : status = json['status'] as String,
      member = json['member'] == null
          ? null
          : AnythinkGroupMember._(_object(json['member'])),
      request = json['request'] == null
          ? null
          : AnythinkGroupInvite._(_object(json['request'])) {
    if (status == 'joined' && (member == null || request != null) ||
        status == 'requested' && (request == null || member != null)) {
      throw const FormatException('Inconsistent join response.');
    }
  }

  /// Server status, normally joined or requested; unknown values preserved.
  final String status;

  /// Membership returned if the server joined the caller immediately.
  final AnythinkGroupMember? member;

  /// Request returned if approval is required.
  final AnythinkGroupInvite? request;

  /// True only for an explicit joined response with a membership.
  bool get isJoined => status == 'joined' && member != null;

  /// True only for an explicit requested response with a join request.
  bool get isPendingApproval => status == 'requested' && request != null;
}

/// Team self-service and delegated group management under a project-user token.
///
/// All actions are subject to server authorization. Project-wide group
/// administration and direct member insertion are deliberately left to trusted
/// operator tools. Invites send email, codes replace previous codes, and
/// membership changes affect access, so invoke these only after user intent.
final class AnythinkGroups {
  AnythinkGroups._(this._client);

  final AnythinkClient _client;

  /// Lists the signed-in user's group memberships and roles.
  Future<List<AnythinkGroupMembership>> listMine() =>
      _list(['groups', 'mine'], AnythinkGroupMembership._);

  /// Lists open invitations and pending join requests for the current user.
  Future<List<AnythinkGroupInvite>> listMyInvites() =>
      _list(['groups', 'invites', 'mine'], AnythinkGroupInvite._);

  /// Previews an emailed invitation token anonymously, before acceptance.
  /// A token is sensitive; do not log it. Invalid tokens may return HTTP 404.
  Future<AnythinkGroupInvitePreview?> previewInvite(String token) async {
    _nonBlank(token, 'token');
    final response = await _client._request(AnythinkMethod.get, [
      'group-invites',
      token,
    ], authMode: AnythinkAuthMode.anonymous);
    return _decode(
      response,
      (json) =>
          json == null ? null : AnythinkGroupInvitePreview._(_object(json)),
    );
  }

  /// Joins using a team's code, or requests approval when required.
  Future<AnythinkGroupJoinResult> join(String code) {
    _nonBlank(code, 'code');
    return _objectRequest(
      AnythinkMethod.post,
      ['groups', 'join'],
      AnythinkGroupJoinResult._,
      body: {'code': code},
    );
  }

  /// Accepts an emailed invitation token as the signed-in user.
  Future<AnythinkGroupMember> acceptInviteToken(String token) {
    _nonBlank(token, 'token');
    return _objectRequest(AnythinkMethod.post, [
      'group-invites',
      token,
      'accept',
    ], AnythinkGroupMember._);
  }

  /// Accepts an invitation matched to the signed-in user's confirmed email.
  Future<AnythinkGroupMember> acceptMyInvite(int inviteId) => _objectRequest(
    AnythinkMethod.post,
    [..._myInvitePath(inviteId), 'accept'],
    AnythinkGroupMember._,
  );

  /// Declines an open invitation for the signed-in user.
  Future<AnythinkGroupInvite> declineMyInvite(int inviteId) => _objectRequest(
    AnythinkMethod.post,
    [..._myInvitePath(inviteId), 'decline'],
    AnythinkGroupInvite._,
  );

  /// Withdraws the signed-in user's pending join request.
  /// A successful response may omit the updated invitation object.
  Future<AnythinkGroupInvite?> withdrawMyRequest(int inviteId) =>
      _nullableRequest(
        AnythinkMethod.delete,
        _myInvitePath(inviteId),
        AnythinkGroupInvite._,
      );

  /// Lists members visible to the signed-in user.
  /// The server may redact email addresses for ordinary members.
  Future<List<AnythinkGroupMember>> listMembers(int groupId) =>
      _list([..._groupPath(groupId), 'members'], AnythinkGroupMember._);

  /// Updates a member's group role, when the caller is allowed to manage it.
  /// A successful response may omit the updated member object.
  Future<AnythinkGroupMember?> updateMemberRole(
    int groupId,
    int memberId, {
    required int roleId,
  }) => _nullableRequest(
    AnythinkMethod.put,
    [..._groupPath(groupId), 'members', '${_positive(memberId, 'memberId')}'],
    AnythinkGroupMember._,
    body: {'role_id': _positive(roleId, 'roleId')},
  );

  /// Removes a member (or oneself) if the server authorizes the action.
  Future<void> removeMember(int groupId, int memberId) async {
    await _client._request(AnythinkMethod.delete, [
      ..._groupPath(groupId),
      'members',
      '${_positive(memberId, 'memberId')}',
    ]);
  }

  /// Sends an email invitation with the specified team role.
  /// Re-inviting an address may invalidate its previous invitation.
  Future<AnythinkGroupInvite> inviteByEmail(
    int groupId, {
    required String email,
    required int roleId,
  }) {
    _nonBlank(email, 'email');
    return _objectRequest(
      AnythinkMethod.post,
      [..._groupPath(groupId), 'invites'],
      AnythinkGroupInvite._,
      body: {
        'kind': 'invite',
        'role_id': _positive(roleId, 'roleId'),
        'email': email,
      },
    );
  }

  /// Generates a join code and may revoke the group's previous code.
  Future<AnythinkGroupInvite> createJoinCode(
    int groupId, {
    required int roleId,
  }) => _objectRequest(
    AnythinkMethod.post,
    [..._groupPath(groupId), 'invites'],
    AnythinkGroupInvite._,
    body: {'kind': 'code', 'role_id': _positive(roleId, 'roleId')},
  );

  /// Lists invites, join codes and requests visible to a group manager.
  /// Optional [status] filters by a server status such as pending.
  Future<List<AnythinkGroupInvite>> listInvites(int groupId, {String? status}) {
    if (status != null) _nonBlank(status, 'status');
    return _list(
      [..._groupPath(groupId), 'invites'],
      AnythinkGroupInvite._,
      query: {'status': ?status},
    );
  }

  /// Revokes an open invite, code or join request.
  /// A successful response may omit the updated invitation object.
  Future<AnythinkGroupInvite?> revokeInvite(int groupId, int inviteId) =>
      _nullableRequest(
        AnythinkMethod.delete,
        _groupInvitePath(groupId, inviteId),
        AnythinkGroupInvite._,
      );

  /// Approves a join request with its proposed role or an explicit [roleId].
  /// The server determines whether the caller may grant that role.
  Future<AnythinkGroupMember> approveRequest(
    int groupId,
    int inviteId, {
    int? roleId,
  }) => _objectRequest(
    AnythinkMethod.post,
    [..._groupInvitePath(groupId, inviteId), 'approve'],
    AnythinkGroupMember._,
    body: {if (roleId != null) 'role_id': _positive(roleId, 'roleId')},
  );

  /// Declines a request to join a group without granting membership.
  Future<AnythinkGroupInvite> declineRequest(int groupId, int inviteId) =>
      _objectRequest(AnythinkMethod.post, [
        ..._groupInvitePath(groupId, inviteId),
        'decline',
      ], AnythinkGroupInvite._);

  Future<List<T>> _list<T>(
    List<String> path,
    T Function(AnythinkJson) decode, {
    Map<String, String>? query,
  }) async {
    final response = await _client._request(
      AnythinkMethod.get,
      path,
      query: query,
    );
    return _decode(
      response,
      (json) =>
          json == null ? List<T>.unmodifiable([]) : _objects(json, decode),
    );
  }

  Future<T> _objectRequest<T>(
    AnythinkMethod method,
    List<String> path,
    T Function(AnythinkJson) decode, {
    AnythinkJson? body,
  }) async {
    final response = await _client._request(method, path, body: body);
    return _decode(response, (json) => decode(_object(json)));
  }

  Future<T?> _nullableRequest<T>(
    AnythinkMethod method,
    List<String> path,
    T Function(AnythinkJson) decode, {
    AnythinkJson? body,
  }) async {
    final response = await _client._request(method, path, body: body);
    return _decode(
      response,
      (json) => json == null ? null : decode(_object(json)),
    );
  }

  List<String> _groupPath(int id) => ['groups', '${_positive(id, 'groupId')}'];

  List<String> _myInvitePath(int id) => [
    'groups',
    'invites',
    '${_positive(id, 'inviteId')}',
  ];

  List<String> _groupInvitePath(int groupId, int inviteId) => [
    ..._groupPath(groupId),
    'invites',
    '${_positive(inviteId, 'inviteId')}',
  ];
}
