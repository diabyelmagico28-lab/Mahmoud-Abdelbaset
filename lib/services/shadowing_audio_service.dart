import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:disk_space_2/disk_space_2.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/shadowing_models.dart';
import 'curriculum_repository.dart';
import 'edge_tts_service.dart';

/// Loads the localized open human-voice shadowing catalog (`Tatoeba`, `Mozilla Common Voice`,
/// `LibriVox`) and manages automatic local MP3 caching with fallback URL support.
class ShadowingAudioService {
  static final ShadowingAudioService _instance =
      ShadowingAudioService._internal();
  factory ShadowingAudioService() => _instance;
  ShadowingAudioService._internal() : _testRoot = null;
  final Directory? _testRoot;
  @visibleForTesting
  ShadowingAudioService.forTest(Directory root) : _testRoot = root;

  static const String _cacheFolderName = 'dm_shadowing_cache';
  static const Map<String, String> _requestHeaders = {
    'User-Agent':
        'DeutschMeister/7.3 (Android; Educational German Learning App)',
  };

  final Map<String, List<ShadowingSession>> _catalogCache = {};
  final Set<String> _prefetchInFlight = {};
  Directory? _cacheDir;
  static const wifiKey = 'dm_wifi_audio_only';
  final Map<String, Future<File>> _jobs = {};
  Future<bool> get wifiOnly async =>
      (await SharedPreferences.getInstance()).getBool(wifiKey) ?? false;
  Future<bool> networkAllowed() async {
    if (_testRoot != null || !await wifiOnly) return true;
    return (await Connectivity().checkConnectivity())
        .contains(ConnectivityResult.wifi);
  }

  static bool hasMp3Frame(List<int> bytes) {
    for (var i = 0; i + 3 < bytes.length; i++) {
      if (bytes[i] == 255 &&
          (bytes[i + 1] & 224) == 224 &&
          (bytes[i + 1] & 6) == 2 &&
          (bytes[i + 1] & 24) != 8 &&
          (bytes[i + 2] & 240) != 240 &&
          (bytes[i + 2] & 240) != 0 &&
          (bytes[i + 2] & 12) != 12) return true;
    }
    return false;
  }

  static Future<bool> validAudio(File file) async {
    if (!await file.exists() || await file.length() <= 512) return false;
    final handle = await file.open();
    try {
      final header = await handle.read(10);
      if (header.length < 10) return false;
      if (header[0] == 73 && header[1] == 68 && header[2] == 51) {
        final offset =
            header.skip(6).fold<int>(0, (a, b) => (a << 7) + (b & 127));
        await handle.setPosition(10 + offset);
      } else {
        await handle.setPosition(0);
      }
      return hasMp3Frame(await handle.read(4096));
    } finally {
      await handle.close();
    }
  }

  Future<int?> estimate(ShadowingSession s) async {
    if (!await networkAllowed()) return null;
    final urls = s.isClipPack ? s.cues.map((e) => e.audioUrl) : [s.audioUrl];
    final client = http.Client();
    var total = 0;
    try {
      for (final url in urls) {
        if (url == null) return null;
        final r = await client
            .head(Uri.parse(url), headers: _requestHeaders)
            .timeout(const Duration(seconds: 6));
        final n = int.tryParse(r.headers['content-length'] ?? '');
        if (r.statusCode != 200 || n == null || n <= 0) return null;
        total += n;
      }
      return total;
    } finally {
      client.close();
    }
  }

  Future<void> _fetch(String url, File target) async {
    if (!await networkAllowed()) throw const HttpException('Wi-Fi');
    final part = File(
        '${target.path}.${EdgeTtsService.sha256HexUpper(url).substring(0, 12)}.part');
    var offset = await part.exists() ? await part.length() : 0;
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers.addAll(_requestHeaders);
      request.headers['Accept-Encoding'] = 'identity';
      if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
      final r = await client.send(request).timeout(const Duration(seconds: 25));
      final type = (r.headers['content-type'] ?? '').toLowerCase();
      if (r.statusCode == 416 && await part.exists()) await part.delete();
      if ((r.statusCode != 200 && r.statusCode != 206) ||
          !(type.startsWith('audio/') ||
              type.startsWith('application/octet-stream') ||
              type.isEmpty)) {
        throw HttpException('Invalid audio response ${r.statusCode}');
      }
      if (r.statusCode == 200) offset = 0;
      final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
          .firstMatch(r.headers['content-range'] ?? '');
      if (r.statusCode == 206 &&
          (range == null || int.parse(range[1]!) != offset)) {
        if (await part.exists()) await part.delete();
        throw const HttpException('Invalid byte range');
      }
      final expected =
          r.statusCode == 206 ? int.parse(range![3]!) : r.contentLength;
      if (expected != null && _testRoot == null) {
        double? mb;
        try {
          mb = await DiskSpace.getFreeDiskSpace;
        } catch (_) {}
        if (mb != null && mb * 1048576 < expected * 2 - offset) {
          throw const FileSystemException('Not enough space');
        }
      }
      final stream =
          part.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
      try {
        await stream.addStream(r.stream.timeout(const Duration(seconds: 20)));
        await stream.flush();
      } finally {
        await stream.close();
      }
      if (expected != null && await part.length() != expected)
        throw const HttpException('Incomplete audio');
      if (!await validAudio(part)) {
        await part.delete();
        throw const FormatException('Invalid MP3');
      }
      await part.rename(target.path);
    } finally {
      client.close();
    }
  }

  Future<List<ShadowingSession>> loadLibrary(
      {String lang = 'ar', bool forceReload = false}) async {
    if (!forceReload && _catalogCache.containsKey(lang)) {
      return _catalogCache[lang]!;
    }
    final raw = await CurriculumRepository.loadLocalizedDataAsset(
      'shadowing_library.json',
      lang: lang,
    );
    final decoded = jsonDecode(raw) as List<dynamic>;
    final list = decoded
        .whereType<Map<String, dynamic>>()
        .map(ShadowingSession.fromJson)
        .where((s) => s.id.isNotEmpty && s.cues.isNotEmpty)
        .toList();
    _catalogCache[lang] = list;
    return list;
  }

  Future<Directory> _ensureCacheDir() async {
    if (_cacheDir != null && await _cacheDir!.exists()) {
      return _cacheDir!;
    }
    final tmp = _testRoot ?? await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/$_cacheFolderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is File &&
          (entry.path.endsWith('.part') || entry.path.contains('.tmp_')) &&
          DateTime.now().difference(await entry.lastModified()).inDays >= 7) {
        try {
          await entry.delete();
        } catch (_) {}
      }
    }
    _cacheDir = dir;
    return dir;
  }

  String _safeFileName(String cacheKey) {
    final hash = EdgeTtsService.sha256HexUpper(cacheKey).substring(0, 20);
    final slug = cacheKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final clipped = slug.length > 24 ? slug.substring(0, 24) : slug;
    return '${clipped}_$hash.mp3';
  }

  Future<File> _savedFile(String key) async {
    final root = _testRoot ?? await getApplicationSupportDirectory();
    return File('${root.path}/dm_downloads/${_safeFileName(key)}');
  }

  Future<File> cachedFileFor(String cacheKey) async {
    final saved = await _savedFile(cacheKey);
    if (await validAudio(saved)) return saved;
    final dir = await _ensureCacheDir();
    return File('${dir.path}/${_safeFileName(cacheKey)}');
  }

  Future<bool> hasValidCache(String cacheKey) async {
    try {
      final f = await cachedFileFor(cacheKey);
      return await validAudio(f);
    } catch (_) {
      return false;
    }
  }

  /// Returns a valid local MP3 file for [url], downloading (with optional [fallbackUrl])
  /// and atomically saving to the local cache if missing.
  Future<File> getOrDownloadAudio(
    String url, {
    String? fallbackUrl,
    required String cacheKey,
  }) async {
    return _jobs.putIfAbsent(
        cacheKey,
        () => _obtain(url, fallbackUrl, cacheKey)
            .whenComplete(() { _jobs.remove(cacheKey); }));
  }

  Future<File> _obtain(String url, String? fallbackUrl, String cacheKey) async {
    final target = await cachedFileFor(cacheKey);
    if (await validAudio(target)) return target;
    for (final candidate in {
      url,
      if (fallbackUrl != null && fallbackUrl.isNotEmpty) fallbackUrl
    }) {
      try {
        await _fetch(candidate, target);
        return target;
      } catch (_) {
        if (!await networkAllowed()) break;
      }
    }
    throw const HttpException('Audio unavailable');
  }

  Future<bool> _saved(String key) async {
    final file = await _savedFile(key);
    return await validAudio(file);
  }

  Future<int> countCachedCues(ShadowingSession session) async {
    try {
      if (session.isClipPack) {
        int cached = 0;
        for (int i = 0; i < session.cues.length; i++) {
          if (await _saved('${session.id}_$i')) cached++;
        }
        return cached;
      } else {
        if (session.audioUrl == null || session.audioUrl!.isEmpty) return 0;
        return await _saved('track_${session.id}') ? session.cues.length : 0;
      }
    } catch (_) {
      return 0;
    }
  }

  Future<bool> isSessionCached(ShadowingSession session) async {
    try {
      if (session.isClipPack) {
        if (session.cues.isEmpty) return false;
        final cached = await countCachedCues(session);
        return cached >= session.cues.length;
      } else {
        if (session.audioUrl == null || session.audioUrl!.isEmpty) return false;
        return await _saved('track_${session.id}');
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveDownload(String url,
      {String? fallbackUrl, required String cacheKey}) async {
    final target = await _savedFile(cacheKey);
    final source = await getOrDownloadAudio(url,
        fallbackUrl: fallbackUrl, cacheKey: cacheKey);
    if (source.path == target.path) return;
    await target.parent.create(recursive: true);
    final temp =
        File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.part');
    try {
      await source.copy(temp.path);
      await temp.rename(target.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    try {
      await source.delete();
    } on FileSystemException {
      // Playback may still hold the temporary copy.
    }
  }

  Future<int> savedSize(ShadowingSession session) async {
    final keys = session.isClipPack
        ? List.generate(session.cues.length, (i) => '${session.id}_$i')
        : ['track_${session.id}'];
    var bytes = 0;
    for (final key in keys) {
      final file = await _savedFile(key);
      if (await file.exists()) bytes += await file.length();
    }
    return bytes;
  }

  Future<void> removeDownload(ShadowingSession session) async {
    final keys = session.isClipPack
        ? List.generate(session.cues.length, (i) => '${session.id}_$i')
        : ['track_${session.id}'];
    for (final key in keys) {
      final file = await _savedFile(key);
      if (await file.exists()) await file.delete();
    }
  }

  /// Downloads every MP3 in [session] into local cache for 100% offline playback.
  Future<({int downloaded, int total})> downloadFullSession(
    ShadowingSession session, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (session.isClipPack) {
      final total = session.cues.length;
      int done = 0;
      onProgress?.call(0, total);
      for (int i = 0; i < total; i++) {
        final cue = session.cues[i];
        final url = cue.audioUrl;
        if (url != null && url.isNotEmpty) {
          try {
            await _saveDownload(
              url,
              fallbackUrl: cue.fallbackAudioUrl,
              cacheKey: '${session.id}_$i',
            );
            done++;
          } catch (e) {
            debugPrint('downloadFullSession clip $i error: $e');
          }
        }
        onProgress?.call(i + 1, total);
      }
      return (downloaded: done, total: total);
    } else {
      final url = session.audioUrl;
      if (url == null || url.isEmpty) return (downloaded: 0, total: 1);
      onProgress?.call(0, 1);
      try {
        await _saveDownload(
          url,
          fallbackUrl: session.fallbackAudioUrl,
          cacheKey: 'track_${session.id}',
        );
        onProgress?.call(1, 1);
        return (downloaded: 1, total: 1);
      } catch (e) {
        debugPrint('downloadFullSession track error: $e');
        onProgress?.call(1, 1);
        return (downloaded: 0, total: 1);
      }
    }
  }

  /// Silently pre-caches upcoming clips in a clip-pack session for snappy transitions.
  Future<void> prefetchClipPack(
    ShadowingSession session, {
    int startIdx = 0,
    int count = 4,
  }) async {
    if (!session.isClipPack) return;
    final end = (startIdx + count).clamp(0, session.cues.length);
    for (int i = startIdx.clamp(0, session.cues.length); i < end; i++) {
      final url = session.cues[i].audioUrl;
      if (url == null || url.isEmpty) continue;
      final key = '${session.id}_$i';
      if (_prefetchInFlight.contains(key)) continue;
      _prefetchInFlight.add(key);
      getOrDownloadAudio(
        url,
        fallbackUrl: session.cues[i].fallbackAudioUrl,
        cacheKey: key,
      ).catchError((_) => File('')).whenComplete(() {
        _prefetchInFlight.remove(key);
      });
    }
  }

  Future<int> getCacheSizeBytes() async {
    try {
      final dir = await _ensureCacheDir();
      if (!await dir.exists()) return 0;
      int total = 0;
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clearCache() async {
    try {
      final dir = await _ensureCacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      _cacheDir = null;
    } catch (e) {
      debugPrint('ShadowingAudio clearCache error: $e');
    }
  }
}
