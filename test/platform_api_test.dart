import 'dart:async';
import 'dart:convert';

import 'package:anythink_flutter_sdk/anythink_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _project = AnythinkProject.cloud(id: '42');
const _bearer = 'Bearer fixture-access';

String _path(http.BaseRequest request) =>
    request.url.pathSegments.skip(2).join('/');

http.Response _json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status);

http.Response _tokens() => _json({
  'access_token': 'fixture-access',
  'refresh_token': 'fixture-refresh',
  'expires_in': 1800,
});

AnythinkClient _client(FutureOr<http.Response> Function(http.Request) handler) {
  final transport = MockClient((request) async {
    expect(request.url.pathSegments.take(2), ['org', '42']);
    expect(request.followRedirects, isFalse);
    expect(request.headers, isNot(contains('x-api-key')));
    if (_path(request) == 'auth/v1/token') return _tokens();
    if (_path(request) == 'auth/v1/logout') return http.Response('', 200);
    return handler(request);
  });
  final client = AnythinkClient(project: _project, httpClient: transport);
  addTearDown(transport.close);
  addTearDown(client.close);
  return client;
}

Future<void> _signIn(AnythinkClient client) => client.auth.signInWithPassword(
  email: 'fixture@example.test',
  password: 'fixture',
);

AnythinkJson _page(
  List<AnythinkJson> items, {
  int page = 1,
  bool next = false,
}) => {
  'items': items,
  'page': page,
  'page_size': 25,
  'total_items': 42,
  'total_pages': 2,
  'has_next_page': next,
  'has_previous_page': page > 1,
  'retrieval_time': 4,
};

Matcher _failure(AnythinkErrorKind kind) =>
    isA<AnythinkException>().having((error) => error.kind, 'kind', kind);

const _file = {
  'id': 17,
  'original_file_name': 'cover.jpg',
  'file_type': 'image/jpeg',
  'file_size': 3,
  'is_public': false,
  'folder_id': 2,
};

void main() {
  test(
    'reuses a typed schema and field descriptors on both read surfaces',
    () async {
      const status = AnythinkField<String>('status');
      const total = AnythinkField<int>('total');
      final schema = AnythinkRecordSchema(
        'orders',
        decode: (json) => (id: json['id'] as int, total: json['total'] as int),
      );
      final client = _client((request) {
        final isPublic = request.url.pathSegments.contains('public');
        expect(request.headers['authorization'], isPublic ? isNull : _bearer);
        expect(request.url.queryParameters, {
          'page': '1',
          'fields': 'total',
          'status': 'IN:paid,shipped',
          'total': 'GTE:10,LTE:30',
        });
        return _json(
          _page([
            {'id': 1, 'total': 15},
          ]),
        );
      });
      await _signIn(client);
      final query = AnythinkRecordQuery(
        fields: [total.name],
        filters: [
          status.oneOf(['paid', 'shipped']),
          total.atLeast(10),
          total.atMost(30),
        ],
      );
      final signedIn = await client.records
          .fromSchema(schema)
          .list(query: query);
      final public = await client.records
          .publicFromSchema(schema)
          .list(query: query);
      expect(signedIn.items, [(id: 1, total: 15)]);
      expect(public.items, signedIn.items);
    },
  );

  test(
    'typed records encode selection, sort, repeated filters and group scope',
    () async {
      final client = _client((request) {
        expect(request.headers['authorization'], _bearer);
        expect(request.method, 'GET');
        if (_path(request) == 'entities/orders/items/6') {
          expect(request.url.queryParameters, {
            'fields': 'status',
            'group_scope': '4',
          });
          return _json({'id': 6, 'status': 'paid'});
        }
        expect(_path(request), 'entities/orders/items');
        expect(request.url.queryParameters, {
          'page': '2',
          'pageSize': '25',
          'fields': 'status,customer.name',
          'group_scope': '4',
          'sortBy': 'total',
          'sortDirection': 'desc',
          'total': 'GTE:10,LT:30',
          'status': 'IN:paid,shipped',
          'note': 'a+b & c',
        });
        return _json(
          _page([
            {'id': 6, 'status': 'paid'},
          ], page: 2),
        );
      });
      await _signIn(client);
      final orders = client.records.entity(
        'orders',
        decode: (json) =>
            (id: json['id'] as int, status: json['status'] as String),
      );
      final rows = await orders.list(
        query: AnythinkRecordQuery(
          page: 2,
          pageSize: 25,
          fields: ['status', 'customer.name'],
          groupId: 4,
          sortBy: 'total',
          sortDirection: AnythinkSortDirection.desc,
          filters: [
            AnythinkFilter('total', AnythinkFilterOperator.atLeast, 10),
            AnythinkFilter('total', AnythinkFilterOperator.lessThan, 30),
            AnythinkFilter('status', AnythinkFilterOperator.oneOf, [
              'paid',
              'shipped',
            ]),
            AnythinkFilter('note', AnythinkFilterOperator.equal, 'a+b & c'),
          ],
        ),
      );
      expect(rows.items.single, (id: 6, status: 'paid'));
      expect(rows.page, 2);
      expect(rows.totalItems, 42);
      expect(rows.hasPreviousPage, isTrue);
      expect(rows.retrievalTime, const Duration(milliseconds: 4));
      expect((await orders.get(6, fields: ['status'], groupId: 4)).id, 6);
    },
  );

  test(
    'rejects ambiguous filters and keeps public records anonymous',
    () async {
      final client = _client((request) {
        expect(_path(request), 'entities/articles/public/items');
        expect(request.headers, isNot(contains('authorization')));
        return _json(
          _page([
            {'id': 1, 'title': 'Public'},
          ]),
        );
      });
      await _signIn(client);
      for (final (field, value) in [
        ('pageSize', '10'),
        ('status', 'GT:10'),
        ('status', 'a,b'),
      ]) {
        expect(
          () => AnythinkFilter(field, AnythinkFilterOperator.equal, value),
          throwsArgumentError,
        );
      }
      final articles = client.records.publicJsonEntity('articles');
      await expectLater(
        articles.list(query: AnythinkRecordQuery(pageSize: 1001)),
        throwsArgumentError,
      );
      await expectLater(
        articles.list(query: AnythinkRecordQuery(groupId: 7)),
        throwsArgumentError,
      );
      const status = AnythinkField<String>('status');
      for (final other in [
        status.equalTo('draft'),
        status.notEqualTo('draft'),
      ]) {
        await expectLater(
          articles.list(
            query: AnythinkRecordQuery(
              filters: [status.equalTo('paid'), other],
            ),
          ),
          throwsArgumentError,
        );
      }
      expect((await articles.list()).items.single['title'], 'Public');
    },
  );

  test(
    'record writes use POST/PUT/DELETE and preserve explicit null',
    () async {
      final calls = <String>[];
      final client = _client((request) {
        final route = '${request.method} ${_path(request)}';
        calls.add(route);
        expect(request.headers['authorization'], _bearer);
        switch (route) {
          case 'POST entities/orders/items':
            expect(jsonDecode(request.body), {'note': 'ready'});
            return _json({'id': 5}, 201);
          case 'POST entities/orders/items/bulk':
            expect(jsonDecode(request.body), [
              {'note': 'second'},
            ]);
            return _json([
              {'id': 6},
            ]);
          case 'PUT entities/orders/items/5':
            expect(jsonDecode(request.body), {'note': null});
            return http.Response('', 204);
          case 'DELETE entities/orders/items/5':
            return http.Response('', 204);
          case 'GET entities/orders/items/5/permissions':
            return _json({
              'read': true,
              'create': false,
              'update': true,
              'delete': false,
            });
          default:
            fail('Unexpected records endpoint');
        }
      });
      await _signIn(client);
      final orders = client.records.jsonEntity('orders');
      expect((await orders.create({'note': 'ready'}))['id'], 5);
      expect(
        (await orders.createMany([
          {'note': 'second'},
        ])).single['id'],
        6,
      );
      final permissions = await orders.getPermissions(5);
      expect(permissions.canUpdate, isTrue);
      expect(permissions.canDelete, isFalse);
      await orders.update(5, {'note': null});
      await orders.delete(5);
      expect(calls, hasLength(5));
    },
  );

  test(
    'record pagination follows metadata and rejects a repeated page',
    () async {
      var requests = 0;
      final client = _client((request) {
        final page = int.parse(request.url.queryParameters['page']!);
        requests++;
        return _json(_page([], page: page == 3 ? 2 : page, next: true));
      });
      await _signIn(client);
      final entity = client.records.jsonEntity('orders');
      expect(await entity.pages(maxPages: 1).length, 1);
      expect(requests, 1);
      final seen = <int>[];
      await expectLater(
        entity.pages().map((page) {
          seen.add(page.page);
          return page;
        }).drain<void>(),
        throwsA(_failure(AnythinkErrorKind.protocol)),
      );
      expect(seen, [1, 2]);
    },
  );

  test(
    'a paused record page stream cannot continue under a new user',
    () async {
      var requests = 0;
      final client = _client((request) {
        requests++;
        return _json(_page([], next: true));
      });
      await _signIn(client);
      final pages = StreamIterator(client.records.jsonEntity('orders').pages());
      expect(await pages.moveNext(), isTrue);
      await client.auth.signOut();
      await _signIn(client);
      await expectLater(
        pages.moveNext(),
        throwsA(_failure(AnythinkErrorKind.sessionChanged)),
      );
      expect(requests, 1);
      await pages.cancel();
    },
  );

  test('an invalid record envelope raises a protocol error', () async {
    final client = _client(
      (_) => _json({
        'items': {'id': 4},
        'page': 1,
      }),
    );
    await _signIn(client);
    await expectLater(
      client.records.jsonEntity('orders').list(),
      throwsA(_failure(AnythinkErrorKind.protocol)),
    );
  });

  test('unrepresentable server timings are protocol errors', () async {
    final client = _client(
      (_) => _json({..._page([]), 'retrieval_time': 1e308}),
    );
    await _signIn(client);
    await expectLater(
      client.records.jsonEntity('orders').list(),
      throwsA(_failure(AnythinkErrorKind.protocol)),
    );
  });

  test('list and get preserve application decoder errors', () async {
    final client = _client(
      (request) => _json(
        _path(request).endsWith('/1')
            ? {'id': 1}
            : _page([
                {'id': 1},
              ]),
      ),
    );
    await _signIn(client);
    const failure = FormatException('App requires a projected field.');
    final records = client.records.entity<String>(
      'orders',
      decode: (_) => throw failure,
    );
    await expectLater(records.get(1), throwsA(same(failure)));
    await expectLater(records.list(), throwsA(same(failure)));
  });

  test('uses the CLI sentinels for null and existence filters', () async {
    var queries = 0;
    final client = _client((request) {
      queries++;
      expect(_path(request), 'entities/articles/items');
      expect(request.url.queryParameters, {
        'page': '1',
        'published_at': 'NULL:',
        'archived_at': 'NNULL:',
        'author': 'EXISTS:',
        'editor': 'NOT_EXISTS:',
      });
      return _json(_page([]));
    });
    await _signIn(client);
    final articles = client.records.jsonEntity('articles');
    const published = AnythinkField<String>('published_at');
    expect(
      (await articles.list(
        query: AnythinkRecordQuery(
          filters: [
            published.isNull(),
            AnythinkFilter.isNotNull('archived_at'),
            const AnythinkField<int>('author').exists(),
            AnythinkFilter.doesNotExist('editor'),
          ],
        ),
      )).items,
      isEmpty,
    );
    await expectLater(
      articles.list(
        query: AnythinkRecordQuery(
          filters: [published.isNull(), published.notEqualTo('2026-01-01')],
        ),
      ),
      throwsArgumentError,
    );
    expect(() => published.equalTo('nnull:'), throwsArgumentError);
    expect(queries, 1);
  });

  test(
    'search uses its own wire grammar and models facets and similar hits',
    () async {
      final client = _client((request) {
        switch (_path(request)) {
          case 'search':
            expect(request.headers['authorization'], _bearer);
            expect(request.url.queryParameters, {
              'q': 'café + tea',
              'e': 'posts',
              'fl': 'status = published',
              'f': 'status',
              's': 'created_at:desc',
              'hl': 'true',
              'page': '1',
              'pageSize': '10',
            });
            return _json({
              ..._page([
                {'id': '10', '__entity': 'posts', '__name': 'Coffee'},
              ]),
              'facet_distribution': {
                'status': {'published': 3},
              },
            });
          case 'search/public/similar':
            expect(request.headers, isNot(contains('authorization')));
            expect(request.url.queryParameters, {
              'e': 'posts',
              'id': '10',
              'limit': '4',
            });
            return _json([
              {'id': 7, '__entity': 'posts'},
            ]);
          default:
            fail('Unexpected search endpoint');
        }
      });
      await _signIn(client);
      final result = await client.search.query(
        AnythinkSearchQuery(
          'café + tea',
          entities: ['posts'],
          filterExpression: 'status = published',
          facets: ['status'],
          sort: ['created_at:desc'],
          highlight: true,
          pageSize: 10,
        ),
      );
      expect(result.hits.items.single.id, '10');
      expect(result.facets?['status']?['published'], 3);
      expect(
        (await client.search.similar(
          'posts',
          10,
          limit: 4,
          isPublic: true,
        )).single.id,
        '7',
      );
      await expectLater(
        client.search.query(AnythinkSearchQuery('x', pageSize: 101)),
        throwsArgumentError,
      );
    },
  );

  test('file upload sends one multipart part with private defaults', () async {
    var uploads = 0;
    final transport = MockClient.streaming((request, body) async {
      if (_path(request) == 'auth/v1/token') {
        await body.drain<void>();
        return http.StreamedResponse(Stream.value(_tokens().bodyBytes), 200);
      }
      uploads++;
      expect(request, isA<http.AbortableMultipartRequest>());
      expect(request.method, 'POST');
      expect(_path(request), 'files');
      expect(request.followRedirects, isFalse);
      expect(request.headers['authorization'], _bearer);
      expect(request.url.queryParameters, {
        'isPublic': 'false',
        'folderId': '2',
      });
      expect(
        request.headers['content-type'],
        startsWith('multipart/form-data; boundary='),
      );
      final wire = utf8.decode(await body.toBytes());
      expect(
        wire,
        contains(
          'content-disposition: form-data; name="file"; filename="cover.jpg"',
        ),
      );
      expect(wire, contains('content-type: image/jpeg'));
      expect(wire, contains('\r\nabc\r\n'));
      return http.StreamedResponse(
        Stream.value(_json(_file).bodyBytes),
        uploads == 1 ? 201 : 200,
      );
    });
    final client = AnythinkClient(project: _project, httpClient: transport);
    addTearDown(client.close);
    addTearDown(transport.close);
    await _signIn(client);
    for (var attempt = 0; attempt < 2; attempt++) {
      final file = await client.files.upload(
        filename: 'cover.jpg',
        bytes: Stream.fromIterable([
          [97],
          [98, 99],
        ]),
        length: 3,
        folderId: 2,
        contentType: 'image/jpeg',
      );
      expect(file.name, 'cover.jpg');
      expect(file.isPublic, isFalse);
      expect(file.folderId, 2);
    }
    expect(uploads, 2);
    await expectLater(
      client.files.upload(
        filename: 'cover.jpg',
        bytes: const Stream.empty(),
        length: 100 * 1024 * 1024,
      ),
      throwsArgumentError,
    );
    expect(uploads, 2);
  });

  test('file folder discovery and moves use the active user session', () async {
    final moves = <int>[];
    final client = _client((request) {
      expect(request.headers['authorization'], _bearer);
      expect(request.url.hasQuery, isFalse);
      const root = {
        'id': 1,
        'name': 'Documents',
        'parent_folder_id': null,
        'user_id': null,
        'path': 'Documents',
        'file_count': 3,
        'sub_folder_count': 1,
      };
      switch (_path(request)) {
        case 'files/folders':
          expect(request.method, 'GET');
          return _json([root]);
        case 'files/folders/tree':
          expect(request.method, 'GET');
          return _json([
            root,
            {
              'id': 2,
              'name': 'Receipts',
              'parent_folder_id': 1,
              'user_id': 10,
              'path': 'Documents/Receipts',
              'file_count': 2,
              'sub_folder_count': 0,
            },
          ]);
        case 'files/17':
          expect(request.method, 'PUT');
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body.keys, ['folder_id']);
          moves.add(body['folder_id'] as int);
          return http.Response('', 204);
        default:
          fail('Unexpected route');
      }
    });

    await expectLater(
      client.files.listFolders(),
      throwsA(_failure(AnythinkErrorKind.signedOut)),
    );
    await _signIn(client);
    final top = (await client.files.listFolders()).single;
    expect(top.parentId, isNull);
    expect(top.directSubfolderCount, 1);
    expect(top.fileCount, 3);
    final tree = await client.files.listFolders(recursive: true);
    expect(tree.last.parentId, top.id);
    expect(tree.last.ownerUserId, 10);
    expect(tree.last.path, 'Documents/Receipts');
    await client.files.move(17, folderId: tree.last.id);
    await client.files.move(17, folderId: null);
    await expectLater(client.files.move(17, folderId: -1), throwsArgumentError);
    expect(moves, [2, 0]);
  });

  test('file metadata updates are partial and reprobes are queued', () async {
    var writes = 0;
    final client = _client((request) {
      expect(request.headers['authorization'], _bearer);
      switch ((_path(request), request.method)) {
        case ('files/17', 'GET'):
          return _json({
            ..._file,
            'description': 'Product photo',
            'alt_text': 'Blue mug',
            'tags': 'shop,catalog',
            'custom_metadata': '{"source":"app"}',
          });
        case ('files/17', 'PUT'):
          writes++;
          expect(jsonDecode(request.body), {
            'alt_text': '',
            'tags': 'shop,updated',
          });
          return http.Response('', 204);
        case ('files/17/reprobe', 'POST'):
          writes++;
          expect(request.body, isEmpty);
          return http.Response('', 202);
        default:
          fail('Unexpected file request');
      }
    });
    await _signIn(client);
    final file = await client.files.get(17);
    expect(file.description, 'Product photo');
    expect(file.altText, 'Blue mug');
    expect(file.tags, 'shop,catalog');
    expect(file.customMetadata, '{"source":"app"}');
    await client.files.updateMetadata(17, altText: '', tags: 'shop,updated');
    await client.files.reprobe(17);
    await expectLater(client.files.updateMetadata(17), throwsArgumentError);
    expect(writes, 2);
  });

  test(
    'file metadata and signed download link stay within the API transport',
    () async {
      final client = _client((request) {
        expect(request.headers['authorization'], _bearer);
        switch (_path(request)) {
          case 'files':
            expect(request.url.queryParameters, {
              'page': '1',
              'fileType': 'image',
              'folderId': '0',
              'sortBy': 'file_size',
              'sortDirection': 'desc',
            });
            return _json(_page([_file]));
          case 'files/17':
            if (request.method == 'DELETE') {
              expect(request.headers['authorization'], _bearer);
              return http.Response('', 204);
            }
            return _json(_file);
          case 'files/17/url':
            return _json({
              'url': 'https://media.example.test/signed?signature=fixture',
              'expires_at': '2026-12-10T16:00:00Z',
            });
          case 'files/18/url':
            return _json({
              'url': 'http://media.example.test/signed',
              'expires_at': '2026-12-10T16:00:00Z',
            });
          default:
            fail('The project transport must not fetch a signed URL');
        }
      });
      await _signIn(client);
      expect((await client.files.get(17)).id, 17);
      expect(
        (await client.files.list(
          type: AnythinkFileType.image,
          folderId: 0,
          sortBy: AnythinkFileSort.size,
          sortDirection: AnythinkSortDirection.desc,
        )).items.single.size,
        3,
      );
      final link = await client.files.getDownloadLink(17);
      expect(link.uri.host, 'media.example.test');
      expect(link.expiresAt.isUtc, isTrue);
      await expectLater(
        client.files.getDownloadLink(18),
        throwsA(_failure(AnythinkErrorKind.protocol)),
      );
      expect(client.files.publicUrl(17).path, '/org/42/files/17/public');
      await client.files.delete(17);
    },
  );

  test(
    'invalid multipart input aborts the request and is reported safely',
    () async {
      Future<void>? aborted;
      final transport = MockClient.streaming((request, body) async {
        if (request is http.AbortableMultipartRequest) {
          aborted = request.abortTrigger;
        }
        await body.drain<void>();
        expect(_path(request), 'auth/v1/token');
        return http.StreamedResponse(Stream.value(_tokens().bodyBytes), 200);
      });
      addTearDown(transport.close);
      final client = AnythinkClient(project: _project, httpClient: transport);
      addTearDown(client.close);
      await _signIn(client);
      Stream<List<int>> failedSource() async* {
        throw StateError('local file could not be read');
      }

      for (final bytes in [
        Stream.value([0]),
        Stream.value([0, 1, 2]),
        Stream.value([0, 256]),
        failedSource(),
      ]) {
        await expectLater(
          client.files.upload(filename: 'cover.jpg', bytes: bytes, length: 2),
          throwsA(_failure(AnythinkErrorKind.uploadInput)),
        );
        await aborted!.timeout(const Duration(seconds: 1));
        aborted = null;
      }
    },
  );

  test('a timed-out upload releases a source still being read', () async {
    final canceled = Completer<void>();
    final source = StreamController<List<int>>(onCancel: canceled.complete);
    final transport = MockClient.streaming((request, body) async {
      await body.drain<void>();
      expect(_path(request), 'auth/v1/token');
      return http.StreamedResponse(Stream.value(_tokens().bodyBytes), 200);
    });
    addTearDown(transport.close);
    final client = AnythinkClient(
      project: _project,
      httpClient: transport,
      requestTimeout: const Duration(milliseconds: 150),
    );
    addTearDown(client.close);
    await _signIn(client);
    await expectLater(
      client.files.upload(
        filename: 'cover.jpg',
        bytes: source.stream,
        length: 1,
      ),
      throwsA(_failure(AnythinkErrorKind.timeout)),
    );
    await canceled.future.timeout(const Duration(seconds: 1));
    await source.close();
  });

  test('Apple purchase proof is sent only for the expected user', () async {
    var submissions = 0;
    var boundUserId = 7;
    final client = _client((request) {
      if (_path(request) == 'users/me') return _json({'id': 7});
      expect(
        _path(request),
        'integrations/anythinkpay/subscriptions/apple/verify',
      );
      submissions++;
      return _json({
        'subscription_id': 'fixture',
        'bound_user_id': boundUserId,
        'has_access': true,
        'matched_known_plan': true,
      });
    });
    await _signIn(client);
    await expectLater(
      client.payments.verifyAppleTransaction('proof', expectedUserId: 8),
      throwsA(_failure(AnythinkErrorKind.accountMismatch)),
    );
    expect(submissions, 0);
    expect(
      (await client.payments.verifyAppleTransaction(
        'proof',
        expectedUserId: 7,
      )).boundUserId,
      7,
    );
    boundUserId = 8;
    await expectLater(
      client.payments.restoreAppleTransaction(
        'fixture-transaction',
        expectedUserId: 7,
      ),
      throwsA(_failure(AnythinkErrorKind.protocol)),
    );
    expect(submissions, 2);
  });

  test(
    'a workflow trigger returns only after documented queue acceptance',
    () async {
      var triggerCalls = 0;
      final client = _client((request) {
        triggerCalls++;
        expect(request.headers['authorization'], _bearer);
        expect(request.method, 'POST');
        expect(_path(request), 'workflows/api/request-review');
        expect(request.url.queryParameters, {
          'id': '5',
          'entity_name': 'orders',
        });
        expect(jsonDecode(request.body), {'reason': 'manual'});
        return http.Response('', triggerCalls == 1 ? 204 : 200);
      });
      await _signIn(client);
      Future<void> trigger() => client.workflows.trigger(
        'request-review',
        recordId: 5,
        entity: 'orders',
        data: {'reason': 'manual'},
      );
      await trigger();
      await expectLater(
        trigger(),
        throwsA(_failure(AnythinkErrorKind.protocol)),
      );
      await expectLater(
        client.workflows.trigger('nested/route'),
        throwsArgumentError,
      );
      expect(triggerCalls, 2);
    },
  );

  test(
    'integration mutations require ownership even if shared rows are visible',
    () async {
      final writes = <String>[];
      final owned = {
        'id': 'mine',
        'user_id': 5,
        'integration_definition_id': 'google-calendar',
        'name': 'Personal',
        'is_enabled': true,
      };
      final client = _client((request) {
        expect(request.headers['authorization'], _bearer);
        switch (_path(request)) {
          case 'users/me':
            return _json({'id': 5});
          case 'integrations/connections':
          case 'integrations/definitions/google-calendar/connections':
            return _json([
              owned,
              {'id': 'shared', 'user_id': null},
              {'id': 'other', 'user_id': 6},
            ]);
          case 'integrations/connections/mine':
            writes.add(request.method);
            if (request.method == 'PUT') {
              expect(jsonDecode(request.body), {'is_enabled': false});
            }
            return http.Response('', 204);
          default:
            fail('Attempted to send an unowned mutation');
        }
      });
      await _signIn(client);
      expect(
        (await client.integrations.listMyConnections(
          provider: 'google-calendar',
        )).single.id,
        'mine',
      );
      await expectLater(
        client.integrations.disconnectMyConnection('shared'),
        throwsA(_failure(AnythinkErrorKind.connectionNotOwned)),
      );
      await expectLater(
        client.integrations.updateMyConnection('other', enabled: false),
        throwsA(_failure(AnythinkErrorKind.connectionNotOwned)),
      );
      await client.integrations.updateMyConnection('mine', enabled: false);
      await client.integrations.disconnectMyConnection('mine');
      expect(writes, ['PUT', 'DELETE']);
    },
  );

  test(
    'payment reads and Apple verification distinguish plan names from SKUs',
    () async {
      var verifications = 0;
      final client = _client((request) {
        expect(request.headers['authorization'], _bearer);
        switch (_path(request)) {
          case 'integrations/anythinkpay/payment-options':
            expect(request.url.queryParameters, {
              'platform': 'ios',
              'storefront': 'GBR',
            });
            return _json({
              'primary_provider': 'apple',
              'providers': ['apple', 'future_provider'],
              'web_checkout_allowed': false,
              'storefront': 'GBR',
            });
          case 'integrations/anythinkpay/subscriptions/me/entitlement':
            return _json({
              'has_access': true,
              'product_id': 'Pro',
              'trial_bonus_days': 7,
              'pending_product_id': 'Elite',
            });
          case 'integrations/anythinkpay/subscription-plans':
            final plan = {
              'id': 1,
              'plan_name': 'Pro',
              'amount': 1.99,
              'currency': 'gbp',
              'billing_interval': 'month',
              'interval_count': 1,
              'is_active': true,
            };
            return _json([
              plan,
              {...plan, 'id': 2, 'is_active': false},
            ]);
          case 'integrations/anythinkpay/balances/me':
            return _json([
              {'unit_type': 'credit', 'currency': 'gbp', 'total': 500},
            ]);
          case 'integrations/anythinkpay/subscriptions/apple/verify':
            expect(request.method, 'POST');
            expect(
              jsonDecode(request.body),
              ++verifications == 1
                  ? {'signed_transaction': 'fixture-jws'}
                  : {'original_transaction_id': '1000000123456789'},
            );
            return _json({
              'has_access': true,
              'matched_known_plan': verifications == 2,
              'product_id': 'app.pro.monthly',
              'subscription_id': 'test-plan',
              'bound_user_id': 5,
            });
          case 'integrations/anythinkpay/offers/me/redeem/WELCOME':
            expect(request.method, 'POST');
            return _json({
              'success': false,
              'rejection_reason': 'not_eligible',
            });
          default:
            fail('Unexpected payment route');
        }
      });
      await _signIn(client);
      expect(
        (await client.payments.getOptions(
          platform: AnythinkPaymentPlatform.ios,
          storefront: 'GBR',
        )).providers.last,
        'future_provider',
      );
      final entitlement = await client.payments.getEntitlement();
      expect(entitlement.planName, 'Pro');
      expect(entitlement.pendingPlanName, 'Elite');
      expect(entitlement.trialBonusDays, 7);
      expect((await client.payments.listPlans()).single.amount, 1.99);
      expect((await client.payments.listMyBalances()).single.total, 500);
      final purchase = await client.payments.verifyAppleTransaction(
        'fixture-jws',
      );
      expect(purchase.productId, 'app.pro.monthly');
      expect(purchase.grantsAccess, isFalse);
      expect(
        (await client.payments.restoreAppleTransaction(
          '1000000123456789',
        )).grantsAccess,
        isTrue,
      );
      expect((await client.payments.redeemOffer('WELCOME')).success, isFalse);
    },
  );

  test(
    'entitlement GET with trial side effects is not replayed on 401',
    () async {
      var reads = 0;
      final client = _client((request) {
        expect(
          _path(request),
          'integrations/anythinkpay/subscriptions/me/entitlement',
        );
        reads++;
        return http.Response('', 401);
      });
      await _signIn(client);
      await expectLater(
        client.payments.getEntitlement(),
        throwsA(_failure(AnythinkErrorKind.http)),
      );
      expect(reads, 1);
    },
  );

  test(
    'push device ownership is inferred and tap actions use signed proof alone',
    () async {
      var taps = 0;
      final client = _client((request) {
        expect(request.method, 'POST');
        if (_path(request) == 'push/devices') {
          expect(request.headers['authorization'], _bearer);
          expect(jsonDecode(request.body), {
            'provider': 'web_push',
            'token': 'fixture-device',
            'metadata': {'platform': 'web'},
          });
          return _json({'id': 7, 'registered_at': '2026-12-10T16:00:00Z'});
        }
        expect(_path(request), 'push/action-events');
        expect(request.headers, isNot(contains('authorization')));
        expect(jsonDecode(request.body), {
          'notification_id': 'fixture-signed',
          'category': 'order',
          'action_id': 'track',
          'data': {'order_id': '1'},
        });
        return _json(
          taps++ == 0 ? {'received': true} : {'duplicate': true},
          202,
        );
      });
      await _signIn(client);
      expect(
        (await client.push.registerDevice(
          provider: AnythinkPushProvider.webPush,
          token: 'fixture-device',
          metadata: {'platform': 'web'},
        )).id,
        7,
      );
      Future<AnythinkPushActionResult> tap() => client.push.reportAction(
        notificationId: 'fixture-signed',
        category: 'order',
        actionId: 'track',
        data: {'order_id': '1'},
      );
      expect(await tap(), AnythinkPushActionResult.received);
      expect(await tap(), AnythinkPushActionResult.duplicate);
    },
  );
}
