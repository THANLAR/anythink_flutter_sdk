part of '../client.dart';

final class _SessionTokens {
  _SessionTokens(this.accessToken, this.refreshToken, this.expiresAt) {
    if (!_bearer.hasMatch(accessToken) || refreshToken.trim().isEmpty) {
      throw const FormatException('Invalid session credential.');
    }
  }

  factory _SessionTokens.fromResponse(
    ProjectResponse response,
    DateTime start,
  ) {
    final json = response.jsonObject();
    final expiry = json['expires_in'];
    final access = json['access_token'];
    final refresh = json['refresh_token'];
    if (expiry is int &&
        expiry > 0 &&
        expiry <= 2147483647 &&
        access is String &&
        refresh is String) {
      try {
        return _SessionTokens(
          access,
          refresh,
          start.add(Duration(seconds: expiry)),
        );
      } on FormatException {
        // Report a sanitized protocol error below.
      }
    }
    throw AnythinkException(
      AnythinkErrorKind.protocol,
      statusCode: response.status,
    );
  }

  factory _SessionTokens.fromStorage(String value) {
    final json = jsonDecode(value);
    if (json is Map<String, Object?> &&
        json['access_token'] is String &&
        json['refresh_token'] is String &&
        json['expires_at'] is String) {
      return _SessionTokens(
        json['access_token'] as String,
        json['refresh_token'] as String,
        DateTime.parse(json['expires_at'] as String).toUtc(),
      );
    }
    throw const FormatException('Invalid stored session.');
  }

  static final _bearer = RegExp(r'^[A-Za-z0-9._~+/=-]+$');

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  String encode() => jsonEncode({
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.toIso8601String(),
  });
}
