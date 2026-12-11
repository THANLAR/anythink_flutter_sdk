part of '../client.dart';

/// Categories accepted by the file listing filter.
enum AnythinkFileType {
  /// Images.
  image,

  /// Videos.
  video,

  /// Audio files.
  audio,

  /// Documents and files outside the image, video, and audio categories.
  document,
}

/// Sort fields accepted by the file listing endpoint.
enum AnythinkFileSort {
  /// Sort by numeric file ID.
  id('id'),

  /// Sort by original filename.
  name('original_file_name'),

  /// Sort by size in bytes.
  size('file_size'),

  /// Sort by creation time.
  createdAt('created_at'),

  /// Sort by most recent update time, in the requested direction.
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
      description = json['description'] as String?,
      altText = json['alt_text'] as String?,
      tags = json['tags'] as String?,
      customMetadata = json['custom_metadata'] as String?,
      cdnUrl = json['cdn_url'] == null ? null : _httpsUrl(json['cdn_url']),
      mediaCategory = json['media_category'] as String?,
      width = json['width'] as int?,
      height = json['height'] as int?,
      durationSeconds = json['duration_seconds'] as num?;

  /// The record ID used for file operations and file-field attachments.
  final int id;

  /// The original filename supplied on upload.
  final String name;

  /// The media type attached to the file, if reported.
  final String? contentType;

  /// The size in bytes, when known.
  final int? size;

  /// Whether the project exposes the file without authentication.
  final bool isPublic;

  /// Folder ID, when present in the response.
  final int? folderId;

  /// Description supplied by the application or project editors.
  final String? description;

  /// Alternative text for an image, when supplied.
  final String? altText;

  /// Tags in the server's comma-separated string representation.
  final String? tags;

  /// Application-defined metadata stored as text.
  final String? customMetadata;

  /// An HTTPS CDN address supplied by the server, if present.
  final Uri? cdnUrl;

  /// The server's coarse media classification, if present.
  final String? mediaCategory;

  /// Image or video frame width in pixels, when probed.
  final int? width;

  /// Image or video frame height in pixels, when probed.
  final int? height;

  /// Audio or video duration in seconds, when probed.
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

  /// The signed HTTPS URL. Treat the full URL as temporary credential material.
  final Uri uri;

  /// The UTC deadline for using the signed URL.
  final DateTime expiresAt;
}

/// File operations under the active session's file permissions.
final class AnythinkFiles {
  AnythinkFiles._(this._client);
  final AnythinkClient _client;

  /// Lists a one-based page of visible files with optional search and sort.
  /// Use `folderId: 0` to show files outside folders or omit it for all folders.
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

  /// Reads one file's metadata using the signed-in user's file read permission.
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

  /// Updates supplied file metadata under the current user's update permission.
  ///
  /// Omitted arguments are left alone. Supply tags as a comma-separated string.
  /// The server stores [customMetadata] as text, including any JSON you encode.
  Future<void> updateMetadata(
    int id, {
    String? description,
    String? altText,
    String? tags,
    String? customMetadata,
  }) async {
    final values = {
      'description': ?description,
      'alt_text': ?altText,
      'tags': ?tags,
      'custom_metadata': ?customMetadata,
    };
    if (values.isEmpty) {
      throw ArgumentError('Supply at least one metadata field.');
    }
    await _client._request(AnythinkMethod.put, [
      'files',
      '${_positive(id, 'id')}',
    ], body: values);
  }

  /// Queues another file metadata probe under the user's update permission.
  ///
  /// Completion means the server accepted the job. Use [get] to read its
  /// results after the background worker finishes.
  Future<void> reprobe(int id) async {
    final response = await _client._request(AnythinkMethod.post, [
      'files',
      '${_positive(id, 'id')}',
      'reprobe',
    ]);
    _expectStatus(response, 202);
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
