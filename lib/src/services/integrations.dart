part of '../client.dart';

/// Safe metadata for a connection owned by the signed-in user.
final class AnythinkConnection {
  AnythinkConnection._(AnythinkJson json)
    : id = json['id'] as String,
      userId = json['user_id'] as int,
      name = json['name'] as String,
      provider = json['provider'] as String?,
      definitionId = json['integration_definition_id'] as String,
      isEnabled = json['is_enabled'] as bool,
      connectedAt = _timestamp(json['connected_at']);

  /// The project identifier used to update or disconnect this connection.
  final String id;

  /// The ID of the project user who owns the connection.
  final int userId;

  /// The display name chosen for the connection.
  final String name;

  /// The provider identifier reported by the server, if present.
  final String? provider;

  /// The integration definition ID associated with the connection.
  final String definitionId;

  /// Whether the connection is enabled.
  final bool isEnabled;

  /// The UTC time the connection was established, if reported.
  final DateTime? connectedAt;
}

/// Reads and modifies connections owned by the signed-in user.
///
/// Project-wide connections and provider configurations live in operator tools.
final class AnythinkIntegrations {
  AnythinkIntegrations._(this._client);
  final AnythinkClient _client;

  /// Lists only connections that belong to the active user.
  ///
  /// Set [provider] to filter by an integration definition such as
  /// `google-calendar`. Project-wide connections are omitted from the result.
  Future<List<AnythinkConnection>> listMyConnections({String? provider}) async {
    final auth = _client.auth;
    final generation = auth._generation;
    final user = await auth.getCurrentUser();
    auth._checkGeneration(generation);
    final response = await _client._request(AnythinkMethod.get, [
      'integrations',
      if (provider != null) ...['definitions', provider],
      'connections',
    ]);
    auth._checkGeneration(generation);
    return _decode(response, (json) {
      final connections = _objects(
        json,
        _raw,
      ).where((item) => item['user_id'] == user.id);
      return List.unmodifiable(connections.map(AnythinkConnection._));
    });
  }

  /// Renames or pauses a connection owned by the current user.
  ///
  /// Supply [name], [enabled], or both. The server also requires permission to
  /// update the connection.
  Future<void> updateMyConnection(
    String id, {
    String? name,
    bool? enabled,
  }) async {
    if (name == null && enabled == null) {
      throw ArgumentError('Supply a connection name or enabled state.');
    }
    if (name != null) _nonBlank(name, 'name');
    final generation = _client.auth._generation;
    await _requireOwned(id);
    _client.auth._checkGeneration(generation);
    await _client._request(
      AnythinkMethod.put,
      ['integrations', 'connections', id],
      body: {'name': ?name, 'is_enabled': ?enabled},
    );
  }

  /// Removes a connection the current user owns and may delete.
  Future<void> disconnectMyConnection(String id) async {
    final generation = _client.auth._generation;
    await _requireOwned(id);
    _client.auth._checkGeneration(generation);
    await _client._request(AnythinkMethod.delete, [
      'integrations',
      'connections',
      id,
    ]);
  }

  Future<void> _requireOwned(String id) async {
    final owned = await listMyConnections();
    if (!owned.any((connection) => connection.id == id)) {
      throw const AnythinkException(AnythinkErrorKind.connectionNotOwned);
    }
  }
}
