/// The disk cache behind profile photos: bytes by version, and nothing else.
///
/// A photo arrives as a short-lived signed address and an opaque version
/// (`PersonPhoto`). The picture of a version never changes, the address does on
/// every payload, and the address is a bearer credential for the file (spec
/// 21.2: it is never stored). The stock cache manager keeps the address in its
/// on-disk record (a `url` column), so this one:
///
/// * keeps the picture's bytes under the **version** and records the version in
///   that column instead: [_VersionOnlyRepository] rewrites every record it is
///   given, so the address exists in memory for the length of a request and
///   never on disk;
/// * loads once per **address**: two avatars holding the same address share a
///   request, but two avatars holding different addresses for one version each
///   make their own, so an address that has expired can never take down the load
///   of a fresh one that joined it. When one succeeds the bytes are the
///   version's and the other loads answer from them;
/// * **installs** a version's picture one response at a time: requests run
///   independently and each reads its whole body first (so a slow one holds up
///   nobody and a body that fails halfway leaves no file), and only the
///   publication of the bytes is queued for a version; one that finds the
///   picture already there is dropped unwritten. Two valid addresses that
///   answer together therefore leave one file, not two.
library;

import 'dart:convert';
import 'dart:io' show File, HttpException;
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../domain/person_photo.dart';

const _tagSeparator = '|';

/// The key an avatar's picture goes by while it loads: the photo's version and a
/// short tag of its address. Flutter's image cache joins every load that has
/// the same key, so a key of the version alone would let an avatar holding a
/// fresh address join a load of an expired one and fail with it. The tag is
/// only a name in memory; [AvatarCacheManager] stores the bytes under the
/// version it carries ([versionOf]).
String avatarCacheKey(PersonPhoto photo) {
  final tag = sha256
      .convert(utf8.encode(photo.url))
      .toString()
      .substring(0, 16);
  return '${photo.version}$_tagSeparator$tag';
}

/// The version inside an [avatarCacheKey]; any other key is its own version.
String versionOf(String key) {
  final at = key.lastIndexOf(_tagSeparator);
  return at < 0 ? key : key.substring(0, at);
}

/// The key a chat photo goes by while it loads: its conversation and message
/// id (namespaced so it never collides with a profile photo version) plus a
/// short tag of its signed address. [AvatarCacheManager] stores the bytes
/// under `chat:<conversationKey>:<messageId>` only, never the address.
String chatPhotoCacheKey({
  required String conversationKey,
  required int messageId,
  required String url,
}) {
  final tag = sha256.convert(utf8.encode(url)).toString().substring(0, 16);
  return 'chat:$conversationKey:$messageId$_tagSeparator$tag';
}

/// Counts the wipes: a photo asked for before one is not kept after it.
var _wipes = 0;

const _wiped = HttpException('The photos were wiped meanwhile.');

/// A private photo cached under [key]: from this phone when it is here,
/// otherwise fetched from the signed address [url] returns. The bytes are kept
/// under [key] only, never the address.
Future<File> cachedPrivatePhotoFile(
  String key, {
  required Future<String> Function() url,
}) async {
  final wipes = _wipes;
  final cache = CachedNetworkImageProvider.defaultCacheManager;
  final kept = await cache.getFileFromCache(key);
  if (kept != null) return kept.file;
  final address = await url();
  if (wipes != _wipes) throw _wiped;
  return cache
      .getFileStream(address, key: key)
      .where((answer) => answer is FileInfo)
      .map((answer) => (answer as FileInfo).file)
      .first;
}

/// Parcel photo [mediaId], or its [small] copy: from this phone when it is
/// here, otherwise from the signed address [url] fetches. The bytes are kept
/// under the photo's id only, never the address.
Future<File> parcelPhotoFile(
  int mediaId, {
  required bool small,
  required Future<String> Function() url,
}) =>
    cachedPrivatePhotoFile('parcel:$mediaId${small ? ':small' : ''}', url: url);

/// Clears cached profile, parcel and chat photos on disk and in memory (sign-out).
Future<void> clearPhotoCache() async {
  PaintingBinding.instance.imageCache.clear();
  try {
    await CachedNetworkImageProvider.defaultCacheManager.emptyCache();
  } on Object {
    // Nothing more to clear when the platform cache is unavailable.
  }
}

/// Where the request for [url] goes: the seam a test replaces.
typedef AvatarFileService = FileService;

class AvatarCacheManager extends CacheManager {
  AvatarCacheManager({AvatarFileService? fileService})
    : this._(
        'wassla_profile_photos',
        fileService ?? HttpFileService(),
        CacheObjectProvider(databaseName: 'wassla_profile_photos'),
        null,
      );

  /// A cache that keeps its record in [infoFile] and its pictures in
  /// [fileSystem], for a test that has no application directory and wants to
  /// read the record that reaches the disk.
  AvatarCacheManager.at({
    required CacheInfoRepository records,
    required FileSystem fileSystem,
    required AvatarFileService fileService,
  }) : this._('wassla_profile_photos', fileService, records, fileSystem);

  AvatarCacheManager._(
    String key,
    AvatarFileService fileService,
    CacheInfoRepository repo,
    FileSystem? fileSystem,
  ) : _files = fileService,
      super(
        _config(key, fileService, _VersionOnlyRepository(repo), fileSystem),
      );

  static Config _config(
    String key,
    AvatarFileService fileService,
    CacheInfoRepository repo,
    FileSystem? fileSystem,
  ) => fileSystem == null
      ? Config(key, repo: repo, fileService: fileService)
      : Config(
          key,
          repo: repo,
          fileSystem: fileSystem,
          fileService: fileService,
        );

  final AvatarFileService _files;

  /// The request in flight for each address.
  final _inFlight = <String, Future<FileInfo>>{};

  /// The last install queued for each version.
  final _installs = <String, Future<void>>{};

  @override
  Future<void> emptyCache() {
    _wipes++;
    _inFlight.clear();
    return super.emptyCache();
  }

  /// The picture of version [key]: from disk when it is there, otherwise
  /// fetched from [url]. Nothing is revalidated: a version never changes.
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final wipes = _wipes;
    final version = versionOf(key ?? url);
    final cached = await getFileFromCache(version);
    if (cached != null) {
      yield cached;
      return;
    }
    var load = _inFlight[url];
    if (load == null) {
      load = _fetch(url, version, wipes);
      _inFlight[url] = load;
      load.whenComplete(() {
        if (identical(_inFlight[url], load)) _inFlight.remove(url);
      }).ignore();
    }
    yield await load;
  }

  Future<FileInfo> _fetch(String url, String version, int wipes) async {
    final response = await _files.get(url);
    if (!const [200, 202].contains(response.statusCode)) {
      await response.content.listen((_) {}).cancel();
      throw HttpExceptionWithStatus(
        response.statusCode,
        'Invalid statusCode: ${response.statusCode}',
        uri: Uri.tryParse(url),
      );
    }
    // The body is read first, on its own, and only then does the install queue
    // take a turn: a response that is slow or never finishes cannot hold up
    // another address's, and a body that fails halfway leaves no file at all.
    final bytes = await _readBody(response.content);
    final extension = response.fileExtension;
    return _installOnce(version, () async {
      // Another address for this version may have answered first (and may
      // still have been writing when this one answered): its bytes are the
      // same picture, so this response is dropped rather than stored twice.
      final existing = await getFileFromCache(version);
      if (existing != null) return existing;
      return _publish(
        wipes,
        url,
        bytes,
        version,
        extension.startsWith('.') ? extension.substring(1) : extension,
        response.validTill,
      );
    });
  }

  /// Writes [bytes] under a path of its own and records it, **awaiting both**,
  /// and deletes the file again if either fails: a full disk (a partial write)
  /// or a refused record leaves nothing behind that no record names, and never
  /// answers success for a picture the cache cannot find again. (The stock
  /// `putFile` starts the record write without waiting for it.)
  Future<FileInfo> _publish(
    int wipes,
    String url,
    Uint8List bytes,
    String version,
    String extension,
    DateTime validTill,
  ) async {
    if (wipes != _wipes) throw _wiped;
    final name =
        '${_random.nextInt(1 << 32).toRadixString(36)}'
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}.$extension';
    final file = await config.fileSystem.createFile(name);
    try {
      await file.writeAsBytes(bytes);
      await store.putFile(
        CacheObject(
          url,
          key: version,
          relativePath: name,
          validTill: validTill,
        ),
      );
      if (wipes != _wipes) {
        await removeFile(version);
        throw _wiped;
      }
    } on Object {
      try {
        if (await file.exists()) await file.delete();
      } on Object {
        // Nothing more can be done for it.
      }
      rethrow;
    }
    return FileInfo(file, FileSource.Online, validTill, url);
  }

  static final _random = Random.secure();

  /// The whole body, or an error: a picture is a few tens of kilobytes, and one
  /// larger than [_maxBytes] is not a profile photo.
  static Future<Uint8List> _readBody(Stream<List<int>> content) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in content) {
      builder.add(chunk);
      if (builder.length > _maxBytes) {
        throw const HttpException('The photo is larger than a profile photo.');
      }
    }
    return builder.takeBytes();
  }

  // Matches the server's 10 MB limit for chat photos.
  static const _maxBytes = 10 * 1024 * 1024;

  /// Runs [install] after every install queued before it for [version] has
  /// finished, whether those succeeded or not.
  Future<FileInfo> _installOnce(
    String version,
    Future<FileInfo> Function() install,
  ) {
    final before = _installs[version] ?? Future<void>.value();
    final result = before.then((_) => install());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _installs[version] = tail;
    tail.whenComplete(() {
      if (identical(_installs[version], tail)) _installs.remove(version);
    }).ignore();
    return result;
  }
}

/// Rewrites every record on its way to storage so that its address is the key
/// (the picture's version): the address a request used is never written.
class _VersionOnlyRepository implements CacheInfoRepository {
  _VersionOnlyRepository(this._inner);

  final CacheInfoRepository _inner;

  CacheObject _scrub(CacheObject object) => object.copyWith(url: object.key);

  @override
  Future<bool> exists() => _inner.exists();

  @override
  Future<bool> open() => _inner.open();

  @override
  Future<dynamic> updateOrInsert(CacheObject cacheObject) =>
      _inner.updateOrInsert(_scrub(cacheObject));

  @override
  Future<CacheObject> insert(
    CacheObject cacheObject, {
    bool setTouchedToNow = true,
  }) => _inner.insert(_scrub(cacheObject), setTouchedToNow: setTouchedToNow);

  @override
  Future<CacheObject?> get(String key) => _inner.get(key);

  @override
  Future<int> delete(int id) => _inner.delete(id);

  @override
  Future<int> deleteAll(Iterable<int> ids) => _inner.deleteAll(ids);

  @override
  Future<int> update(CacheObject cacheObject, {bool setTouchedToNow = true}) =>
      _inner.update(_scrub(cacheObject), setTouchedToNow: setTouchedToNow);

  @override
  Future<List<CacheObject>> getAllObjects() => _inner.getAllObjects();

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) =>
      _inner.getObjectsOverCapacity(capacity);

  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) =>
      _inner.getOldObjects(maxAge);

  @override
  Future<bool> close() => _inner.close();

  @override
  Future<void> deleteDataFile() => _inner.deleteDataFile();
}
