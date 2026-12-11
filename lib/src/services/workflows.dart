part of '../client.dart';

/// Queues application-facing Anythink workflows.
final class AnythinkWorkflows {
  AnythinkWorkflows._(this._client);
  final AnythinkClient _client;

  /// Queues the API-triggered workflow named by the single [route] segment.
  ///
  /// The signed-in user needs `anythink_workflows:trigger`. A successful call
  /// confirms that the server queued the job. Workflow code must validate the
  /// caller's access before acting on inputs or record IDs.
  Future<void> trigger(
    String route, {
    AnythinkJson? data,
    int? recordId,
    String? entity,
  }) async {
    _nonBlank(route, 'route');
    if (entity != null) _nonBlank(entity, 'entity');
    final response = await _client._request(
      AnythinkMethod.post,
      ['workflows', 'api', route],
      query: {
        if (recordId != null) 'id': '${_positive(recordId, 'recordId')}',
        'entity_name': ?entity,
      },
      body: data,
    );
    _expectStatus(response, 204);
  }
}
