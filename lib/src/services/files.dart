part of '../client.dart';

enum AnythinkFileType { image, video, audio, document }

enum AnythinkFileSort {
  id('id'),
  name('original_file_name'),
  size('file_size'),
  createdAt('created_at'),
  updatedAt('updated_at');

  const AnythinkFileSort(this._wire);
  final String _wire;
}

/// File metadata. Media analysis can fill optional fields after upload.
final class AnythinkFile {
  AnythinkFile._(AnythinkJson json)
    : id = json['id'] as int,
      name = json['original_file_name'] as String,
      contentType = json['file_type'] as String?,
      size = json['file_size'] as int?,
      isPublic = json['is_public'] as bool,
      folderId = json['folder_id'] as int?,
      cdnUrl = json['cdn_url'] == null ? null : _httpsUrl(json['cdn_url']),
      mediaCategory = json['media_category'] as String?,
      width = json['width'] as int?,
      height = json['height'] as int?,
      durationSeconds = json['duration_seconds'] as num?;

  final int id;
  final String name;
  final String? contentType;
  final int? size;
  final bool isPublic;

  /// Folder ID, when present in the response.
  final int? folderId;
  final Uri? cdnUrl;
  final String? mediaCategory;
  final int? width;
  final int? height;
  final num? durationSeconds;
}

/// A folder visible to the signed-in user.
final class AnythinkFileFolder {
  AnythinkFileFolder._(AnythinkJson json)
    : id = json['id'] as int,
      name = json['name'] as String,
      parentId = json['parent_folder_id'] as int?,
      ownerUserId = json['user_id'] as int?,
      path = json['path'] as String,
      fileCount = json['file_count'] as int,
      directSubfolderCount = json['sub_folder_count'] as int;

  /// ID to pass to file listings, uploads or moves.
  final int id;

  /// Display name of this folder.
  final String name;

  /// Parent folder ID, or null at the top level.
  final int? parentId;

  /// Owner of a personal folder, or null for a shared folder.
  final int? ownerUserId;

  /// Display path supplied by Anythink.
  final String path;

  /// The number of files in this folder and its descendants.
  final int fileCount;

  /// The number of immediate child folders.
  final int directSubfolderCount;
}

/// A short-lived download credential. Use it with a credential-free client.
final class AnythinkFileLink {
  AnythinkFileLink._(AnythinkJson json)
    : uri = _httpsUrl(json['url']),
      expiresAt = DateTime.parse(json['expires_at'] as String).toUtc();

  final Uri uri;
  final DateTime expiresAt;
}

/// File operations under the active session's file permissions.
final class AnythinkFiles {
  AnythinkFiles._(this._client);
  final AnythinkClient _client;

  Future<AnythinkPage<AnythinkFile>> list({
    int page = 1,
    int? pageSize,
    String? search,
    AnythinkFileType? type,
    int? folderId,
    AnythinkFileSort? sortBy,
    AnythinkSortDirection? sortDirection,
  }) async {
    if (folderId != null && folderId < 0) {
      throw ArgumentError('folderId must be nonnegative.');
    }
    final response = await _client._request(
      AnythinkMethod.get,
      ['files'],
      query: {
        ..._pageQuery(page, pageSize),
        'search': ?search,
        'fileType': ?type?.name,
        if (folderId != null) 'folderId': '$folderId',
        'sortBy': ?sortBy?._wire,
        'sortDirection': ?sortDirection?.name,
      },
    );
    return _decode(
      response,
      (json) => AnythinkPage._parse(_object(json), AnythinkFile._, page),
    );
  }

  Future<AnythinkFile> get(int id) async => _decode(
    await _client._request(AnythinkMethod.get, [
      'files',
      '${_positive(id, 'id')}',
    ]),
    (json) => AnythinkFile._(_object(json)),
  );

  /// Lists visible top-level folders. Set [recursive] to request a flat list
  /// containing descendants. Use the returned parent IDs to build a tree.
  Future<List<AnythinkFileFolder>> listFolders({
    bool recursive = false,
  }) async => _decode(
    await _client._request(AnythinkMethod.get, [
      'files',
      'folders',
      if (recursive) 'tree',
    ]),
    (json) => _objects(json, AnythinkFileFolder._),
  );

  /// Moves a file to [folderId], or out of folders when [folderId] is null.
  /// Requires the current user's file update permission.
  Future<void> move(int id, {required int? folderId}) async {
    await _client._request(
      AnythinkMethod.put,
      ['files', '${_positive(id, 'id')}'],
      body: {
        'folder_id': folderId == null ? 0 : _positive(folderId, 'folderId'),
      },
    );
  }

  /// Deletes a file using the active user's file delete permission.
  Future<void> delete(int id) async {
    await _client._request(AnythinkMethod.delete, [
      'files',
      '${_positive(id, 'id')}',
    ]);
  }

  /// Uploads one file, private by default. Supply the exact byte length.
  ///
  /// The input is consumed once. The browser HTTP client buffers the multipart
  /// body. Native streaming depends on the supplied HTTP transport. Invalid
  /// bytes, a mismatched length, or a source read failure produces
  /// [AnythinkErrorKind.uploadInput].
  Future<AnythinkFile> upload({
    required String filename,
    required Stream<List<int>> bytes,
    required int length,
    String? contentType,
    bool isPublic = false,
    int? folderId,
  }) async {
    _nonBlank(filename, 'filename');
    if (filename.contains(RegExp(r'[/\\\x00-\x1f\x7f]'))) {
      throw ArgumentError(
        'Supply a filename without a path or control characters.',
      );
    }
    if (length < 0 || length > 50 * 1024 * 1024) {
      throw ArgumentError('File length exceeds the supported upload limit.');
    }
    if (folderId != null) _positive(folderId, 'folderId');
    final mediaType = contentType == null ? null : MediaType.parse(contentType);
    final response = await _client.auth._authorized(
      (token) => _client._transport.upload(
        ['files'],
        query: {
          'isPublic': '$isPublic',
          if (folderId != null) 'folderId': '$folderId',
        },
        buildFile: (abort) => http.MultipartFile(
          'file',
          _exactLength(bytes, length, abort),
          length,
          filename: filename,
          contentType: mediaType,
        ),
        accessToken: token,
      ),
    );
    // The REST reference uses 201. The CLI fixture also returns 200 with the
    // same file metadata, so accept both without resending the upload.
    if (response.status != 200) _expectStatus(response, 201);
    return _decode(response, (json) => AnythinkFile._(_object(json)));
  }

  Stream<List<int>> _exactLength(
    Stream<List<int>> bytes,
    int length,
    Future<void> abort,
  ) async* {
    var remaining = length;
    final reader = StreamIterator(
      bytes.handleError((Object _) {
        throw const AnythinkException(AnythinkErrorKind.uploadInput);
      }),
    );
    StreamIterator<List<int>>? activeReader = reader;
    var aborted = false;
    abort.then((_) {
      aborted = true;
      return activeReader?.cancel();
    }).ignore();
    try {
      while (await reader.moveNext()) {
        final chunk = reader.current;
        remaining -= chunk.length;
        if (remaining < 0 ||
            (chunk is! Uint8List &&
                chunk.any((byte) => byte < 0 || byte > 255))) {
          throw const AnythinkException(AnythinkErrorKind.uploadInput);
        }
        yield chunk;
      }
      if (remaining != 0 && !aborted) {
        throw const AnythinkException(AnythinkErrorKind.uploadInput);
      }
    } finally {
      activeReader = null;
      await reader.cancel();
    }
  }

  /// Requests a fresh signed URL using the current user's file permission.
  Future<AnythinkFileLink> getDownloadLink(int id) async => _decode(
    await _client._request(AnythinkMethod.get, [
      'files',
      '${_positive(id, 'id')}',
      'url',
    ]),
    (json) => AnythinkFileLink._(_object(json)),
  );

  /// The public redirect endpoint, for use with no bearer credentials.
  Uri publicUrl(int id) => _client.project.origin.replace(
    pathSegments: [
      'org',
      _client.project.id,
      'files',
      '${_positive(id, 'id')}',
      'public',
    ],
  );
}
