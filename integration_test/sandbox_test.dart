// Run explicitly with dart test integration_test/sandbox_test.dart.
// Every backend request in this suite uses a real HTTP client.
import 'dart:convert';
import 'dart:io';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

const _entity = 'sdk_review_items';
const _marker = 'sdk-review-sandbox-v1';
const _workflow = 'sdk-review-echo';
const _fileLabel = 'Anythink SDK sandbox fixture\n';

void main() {
  final authOnly = Platform.environment['ANYTHINK_SANDBOX_AUTH_ONLY'] == '1';
  late _Sandbox config;
  late AnythinkClient owner;
  late AnythinkClient reader;
  late _CountingClient ownerHttp;
  late AnythinkUser ownerUser;
  late AnythinkUser readerUser;

  setUpAll(() async {
    config = await _Sandbox.load(authOnly: authOnly);
    ownerHttp = _CountingClient();
    addTearDown(ownerHttp.close);
    owner = AnythinkClient(project: config.project, httpClient: ownerHttp);
    reader = AnythinkClient(project: config.project);
    addTearDown(() => _dispose(owner));
    addTearDown(() => _dispose(reader));

    ownerUser = await _fixtureStep(
      'Owner authentication',
      () => _signIn(owner, config.owner),
    );
    readerUser = await _fixtureStep(
      'Reader authentication',
      () => _signIn(reader, config.reader),
    );
    expect(
      ownerUser.id != readerUser.id,
      isTrue,
      reason: 'Use two distinct users.',
    );
    for (final client in [owner, reader]) {
      final isAdmin = await _fixtureStep(
        'Project role check',
        () => client.requestJson(AnythinkMethod.get, [
          'users',
          'me',
          'is-admin',
        ], authMode: AnythinkAuthMode.signedIn),
      );
      expect(
        isAdmin == false,
        isTrue,
        reason: 'Use standard project-user roles.',
      );
      if (authOnly) continue;
      final marker = await _fixtureStep(
        'Sandbox marker lookup',
        () => client.records.jsonEntity(_entity).get(config.markerId!),
      );
      expect(
        marker['title'] == _marker,
        isTrue,
        reason: 'Both users must see the sandbox marker before any write.',
      );
    }
  });

  test('live sign-in returns distinct users and refresh coalesces', () async {
    expect(
      ownerUser.email?.toLowerCase() == config.owner.email.toLowerCase(),
      isTrue,
    );
    expect(
      readerUser.email?.toLowerCase() == config.reader.email.toLowerCase(),
      isTrue,
    );
    final before = ownerHttp.refreshes;
    final sessions = await Future.wait(
      List.generate(4, (_) => owner.auth.refreshSession()),
    );
    expect(ownerHttp.refreshes - before, 1);
    expect(
      sessions.every((session) => identical(session, sessions.first)),
      isTrue,
    );
    await owner.auth.refreshSession();
    expect(
      ownerHttp.refreshes - before,
      2,
      reason: 'A subsequent refresh must use the rotated refresh token.',
    );
    expect((await owner.auth.getCurrentUser()).id == ownerUser.id, isTrue);
  });

  test('live durable restore, refresh, logout, and cleared storage', () async {
    final store = _FixtureSessionStore();
    final first = AnythinkClient(project: config.project, sessionStore: store);
    final next = AnythinkClient(project: config.project, sessionStore: store);
    addTearDown(() => _dispose(next));
    addTearDown(() => _dispose(first));
    await _signIn(first, config.owner);
    await first.close();

    expect(await next.auth.restore(), isNotNull);
    await next.auth.refreshSession();
    expect((await next.auth.getCurrentUser()).id == ownerUser.id, isTrue);
    final revokedToken =
        (jsonDecode(store.value!) as Map<String, Object?>)['refresh_token']
            as String;
    await next.auth.signOut();
    expect(next.auth.session, isNull);
    expect(await _requestRevokedRefresh(config.project, revokedToken), 401);
    await next.close();

    final afterLogout = AnythinkClient(
      project: config.project,
      sessionStore: store,
    );
    addTearDown(afterLogout.close);
    expect(await afterLogout.auth.restore(), isNull);
  });

  test('live bad credentials are an HTTP authentication failure', () async {
    final anonymous = AnythinkClient(project: config.project);
    addTearDown(anonymous.close);
    await _expectStatus(
      401,
      () => anonymous.auth.signInWithPassword(
        email:
            'sdk-check-${DateTime.now().microsecondsSinceEpoch}@example.invalid',
        password: 'intentionally-invalid-sandbox-fixture',
      ),
    );
    expect(anonymous.auth.session, isNull);
    await _expectStatus(
      401,
      () => anonymous.requestJson(AnythinkMethod.get, [
        'users',
        'me',
      ], authMode: AnythinkAuthMode.anonymous),
    );
  });

  if (authOnly) return;

  test(
    'live record CRUD, data filters, and least-privilege permissions',
    () async {
      final records = owner.records.jsonEntity(_entity);
      final title = 'sdk-review-${DateTime.now().microsecondsSinceEpoch}';
      final item = await records.create({
        'title': title,
        'workflow_seen': false,
      });
      final id = item['id'] as int;
      try {
        await records.update(id, {'title': '$title-updated'});
        final result = await records.get(
          id,
          fields: ['title', 'workflow_seen'],
        );
        expect(result['title'] == '$title-updated', isTrue);
        final page = await records.list(
          query: AnythinkRecordQuery(
            pageSize: 5,
            filters: [
              AnythinkFilter(
                'title',
                AnythinkFilterOperator.equal,
                '$title-updated',
              ),
            ],
          ),
        );
        expect(
          page.items.length == 1 && page.items.first['id'] == id,
          isTrue,
          reason: 'The filter must match the new record and no others.',
        );
        final ownerPermissions = await records.getPermissions(id);
        expect(ownerPermissions.canRead && ownerPermissions.canUpdate, isTrue);

        final restricted = reader.records.jsonEntity(_entity);
        final readerPermissions = await restricted.getPermissions(
          config.markerId!,
        );
        expect(
          readerPermissions.canRead && !readerPermissions.canUpdate,
          isTrue,
        );
        await _expectStatus(404, () => restricted.get(id));
        // Use the shared marker so the denial tests write permission, not visibility.
        await _expectStatus(
          403,
          () => restricted.update(config.markerId!, {'title': _marker}),
        );
      } finally {
        await records.delete(id);
      }
      await _expectStatus(404, () => records.get(id));
    },
  );

  test(
    'live private upload, signed download, access denial, and cleanup',
    () async {
      final bytes = utf8.encode(_fileLabel);
      final file = await owner.files.upload(
        filename: 'sdk-review-${DateTime.now().microsecondsSinceEpoch}.txt',
        length: bytes.length,
        bytes: Stream.value(bytes),
        contentType: 'text/plain',
      );
      try {
        expect(!file.isPublic && file.size == bytes.length, isTrue);
        final download = await owner.files.getDownloadLink(file.id);
        expect(download.expiresAt.isAfter(DateTime.now()), isTrue);
        final content = await _downloadOnce(download.uri, bytes.length);
        expect(content == _fileLabel, isTrue);
        await _expectStatus(403, () => reader.files.getDownloadLink(file.id));
        await _expectStatus(
          404,
          () => reader.requestJson(AnythinkMethod.get, [
            'files',
            '${file.id}',
            'public',
          ], authMode: AnythinkAuthMode.anonymous),
        );
      } finally {
        await owner.files.delete(file.id);
      }
    },
  );

  test('live workflow acceptance, completion, and permission denial', () async {
    final records = owner.records.jsonEntity(_entity);
    final title =
        'sdk-review-workflow-${DateTime.now().microsecondsSinceEpoch}';
    final item = await records.create({'title': title, 'workflow_seen': false});
    final id = item['id'] as int;
    try {
      await _expectStatus(
        403,
        () => reader.workflows.trigger(
          _workflow,
          recordId: id,
          entity: _entity,
          data: {'record_id': id, 'title': title},
        ),
      );
      expect((await records.get(id))['workflow_seen'] == false, isTrue);
      await owner.workflows.trigger(
        _workflow,
        recordId: id,
        entity: _entity,
        data: {'record_id': id, 'title': title},
      );
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      var seen = false;
      while (DateTime.now().isBefore(deadline)) {
        seen = (await records.get(id))['workflow_seen'] == true;
        if (seen) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(seen, isTrue, reason: 'The queued job must update its fixture.');
    } finally {
      await records.delete(id);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Future<AnythinkUser> _signIn(AnythinkClient client, _Credentials user) async {
  await _fixtureStep(
    'Password exchange',
    () => client.auth.signInWithPassword(
      email: user.email,
      password: user.password,
    ),
  );
  return _fixtureStep('Current user lookup', client.auth.getCurrentUser);
}

Future<T> _fixtureStep<T>(String step, Future<T> Function() operation) async {
  try {
    return await operation();
  } on AnythinkException catch (failure) {
    final status = failure.statusCode;
    fail(
      '$step failed with ${failure.kind.name}${status == null ? '' : ', HTTP $status'}.',
    );
  }
}

Future<void> _dispose(AnythinkClient client) async {
  try {
    if (client.auth.session != null) await client.auth.signOut();
  } finally {
    await client.close();
  }
}

Future<void> _expectStatus(
  int code,
  Future<Object?> Function() operation,
) async {
  try {
    await operation();
  } on AnythinkException catch (failure) {
    expect(failure.statusCode, code, reason: 'Unexpected live HTTP status.');
    return;
  }
  fail('Expected HTTP $code but the live request succeeded.');
}

// Fetch from a separate client with no bearer and with redirects disabled.
// This client exists only for a bounded fixture download in the live suite.
Future<String> _downloadOnce(Uri uri, int expectedLength) async {
  final client = http.Client();
  try {
    return await (() async {
      final response = await client.send(
        http.Request('GET', uri)..followRedirects = false,
      );
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        fail(
          'The signed fixture download returned HTTP ${response.statusCode}.',
        );
      }
      final data = <int>[];
      await for (final chunk in response.stream) {
        if (data.length + chunk.length > expectedLength) {
          fail('The signed fixture download exceeded its declared size.');
        }
        data.addAll(chunk);
      }
      return utf8.decode(data);
    })().timeout(const Duration(seconds: 20));
  } on http.ClientException {
    fail('The signed download connection failed.');
  } finally {
    client.close();
  }
}

Future<int> _requestRevokedRefresh(
  AnythinkProject project,
  String token,
) async {
  final client = http.Client();
  try {
    final uri = project.origin.replace(
      pathSegments: ['org', project.id, 'auth', 'v1', 'refresh'],
    );
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'token': token});
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 20));
    await response.stream.listen(null).cancel();
    return response.statusCode;
  } on http.ClientException {
    fail('The live refresh revocation check could not connect.');
  } finally {
    client.close();
  }
}

final class _FixtureSessionStore implements AnythinkSessionStore {
  String? value;

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String? replacement) async {
    value = replacement;
  }
}

final class _CountingClient extends http.BaseClient {
  final _client = http.Client();
  int refreshes = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.path.endsWith('/auth/v1/refresh')) refreshes++;
    return _client.send(request);
  }

  @override
  void close() => _client.close();
}

final class _Credentials {
  const _Credentials(this.email, this.password);

  final String email;
  final String password;
}

final class _Sandbox {
  const _Sandbox(this.project, this.markerId, this.owner, this.reader);

  final AnythinkProject project;
  final int? markerId;
  final _Credentials owner;
  final _Credentials reader;

  static Future<_Sandbox> load({required bool authOnly}) async {
    if (!Platform.isMacOS && !Platform.isLinux) {
      throw StateError('Use macOS or Linux to check sandbox file permissions.');
    }
    final home = Platform.environment['HOME'];
    final path =
        Platform.environment['ANYTHINK_SANDBOX_CONFIG'] ??
        (home == null ? null : '$home/.config/anythink-sdk/sandbox.json');
    if (path == null || !await File(path).exists()) {
      throw StateError(
        'Live sandbox credentials are missing. See doc/sandbox-validation.md.',
      );
    }
    final file = File(path);
    final resolved = await file.resolveSymbolicLinks();
    final workspace = await Directory.current.resolveSymbolicLinks();
    if (resolved == workspace || resolved.startsWith('$workspace/')) {
      throw StateError(
        'Keep the sandbox credential file outside the checkout.',
      );
    }
    final stat = await File(resolved).stat();
    if ((stat.mode & 0x1ff) != 0x180 || stat.size > 8192) {
      throw StateError('Use a small, private sandbox JSON file with mode 600.');
    }

    final Object? value;
    try {
      value = jsonDecode(await File(resolved).readAsString());
    } on FormatException {
      throw StateError('Sandbox configuration is not valid JSON.');
    }
    if (value is! Map<String, Object?> ||
        (!authOnly && value['sandbox'] != true)) {
      throw StateError(
        'The credentials must explicitly target a disposable sandbox.',
      );
    }
    final fields = value;
    String string(String field) {
      final valueOfField = fields[field];
      if (valueOfField is! String || valueOfField.trim().isEmpty) {
        throw StateError('Missing sandbox configuration field: $field.');
      }
      return valueOfField;
    }

    final markerId = value['marker_id'];
    if (!authOnly && (markerId is! int || markerId <= 0)) {
      throw StateError('A positive sandbox marker_id is required.');
    }
    return _Sandbox(
      AnythinkProject.cloud(id: string('project_id')),
      authOnly ? null : markerId as int,
      _Credentials(string('owner_email'), string('owner_password')),
      _Credentials(string('reader_email'), string('reader_password')),
    );
  }
}
