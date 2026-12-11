import 'dart:convert';

import 'package:http/http.dart' as http;

/// Runs the app's normal SDK calls against deterministic in-memory responses.
http.Client createDemoBackend() => _DemoBackend();

final class _DemoBackend extends http.BaseClient {
  static const _tasks = [
    {'id': 1, 'title': 'Review the first app build', 'completed': false},
    {'id': 2, 'title': 'Set up the Tasks entity', 'completed': true},
    {'id': 3, 'title': 'Check access as a project user', 'completed': false},
    {'id': 4, 'title': 'Confirm the empty-list state', 'completed': false},
    {'id': 5, 'title': 'Create two fixture accounts', 'completed': true},
  ];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = _respond(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }

  http.Response _respond(http.BaseRequest request) {
    final path = request.url.pathSegments.skip(2).join('/');
    if (request.method == 'POST' && path == 'auth/v1/token') {
      return _response({
        'access_token': 'demo-access',
        'refresh_token': 'demo-refresh',
        'expires_in': 1800,
      });
    }
    if (request.method == 'POST' && path == 'auth/v1/logout') {
      return http.Response('', 200);
    }
    if (request.headers['authorization'] != 'Bearer demo-access') {
      return http.Response('', 401);
    }
    if (request.method == 'GET' && path == 'users/me') {
      return _response({'id': 1, 'email': 'reviewer@example.test'});
    }
    if (request.method == 'GET' && path == 'entities/tasks/items') {
      final query = request.url.queryParameters;
      final completed = query['completed'];
      final matching = _tasks
          .where(
            (task) =>
                completed == null || task['completed'].toString() == completed,
          )
          .toList();
      final page = int.parse(query['page'] ?? '1');
      final pageSize = int.parse(query['pageSize'] ?? '25');
      return _response({
        'items': matching.skip((page - 1) * pageSize).take(pageSize).toList(),
        'page': page,
        'page_size': pageSize,
        'total_items': matching.length,
        'total_pages': (matching.length / pageSize).ceil(),
        'has_next_page': page * pageSize < matching.length,
        'has_previous_page': page > 1,
      });
    }
    return http.Response('', 404);
  }
}

http.Response _response(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
