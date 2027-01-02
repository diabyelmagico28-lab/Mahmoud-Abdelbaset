import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/curriculum_models.dart';
import 'app_strings.dart';
import 'edge_tts_service.dart';

class TtsService {
  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();

  final FlutterTts _tts = FlutterTts();
  AudioPlayer? _aiPlayerInstance;
  AudioPlayer get _aiPlayer => _aiPlayerInstance ??= AudioPlayer();

  bool _initialized = false;
  bool _cancelSequence = false;
  int _speakEpoch = 0;

  double defaultRate = 0.48;
  double defaultPitch = 1.0;

  // Layer 1: Optional Cloud Neural TTS (OFF by default for store compliance; opt-in in Settings)
  bool useEdgeTts = false;
  String edgeGermanVoice = 'de-DE-KatjaNeural';
  String edgeArabicVoice = 'ar-EG-SalmaNeural';
  String _lastUsedEngine = '';
  String get lastUsedEngine => _lastUsedEngine.isEmpty ? trUi('جاهز') : _lastUsedEngine;
  set lastUsedEngine(String v) => _lastUsedEngine = v;

  // Layer 2: Optional Gemini Neural TTS (fallback or explicit choice)
  bool useGeminiTts = false;
  String geminiApiKey = '';
  String geminiVoiceName = 'Kore';

  // Layer 3: Enhanced/Premium Offline Device Voice
  List<Map<String, String>> availableGermanVoices = [];
  String? selectedVoiceName;
  String? selectedVoiceLocale;
  List<Map<String, String>> availableArabicVoices = [];
  String? selectedArabicVoiceName;
  String? selectedArabicVoiceLocale;
  final Map<String, Map<String, String>> _nativeVoicesByLang = {};

  int get currentEpoch => _speakEpoch;

  Future<void> ensureIosSpeakerRoute() async {
    if (!Platform.isIOS) return;
    try {
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playAndRecord,
        [
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ],
      );
    } catch (_) {}
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      await ensureIosSpeakerRoute();
      await _tts.setLanguage('de-DE');
      await _tts.setSpeechRate(defaultRate);
      await _tts.setVolume(1.0);
      await _tts.setPitch(defaultPitch);
      await _tts.awaitSpeakCompletion(true);
      await loadGermanVoices();
      _initialized = true;
    } catch (_) {}
  }

  int _rankGermanVoice(Map<String, String> v) {
    final name = (v['name'] ?? '').toLowerCase();
    final locale = (v['locale'] ?? '').toLowerCase();
    int score = 0;
    if (locale == 'de-de' || locale == 'de_de') score += 30;
    if (name.contains('premium')) score += 100;
    if (name.contains('enhanced')) score += 85;
    if (name.contains('neural') || name.contains('wavenet') || name.contains('studio')) score += 80;
    if (name.contains('siri')) score += 75;
    if (name.contains('petra') || name.contains('anna') || name.contains('markus') || name.contains('helena') || name.contains('viktor')) {
      score += 45;
    }
    if (name.contains('network')) score += 35;
    if (name.contains('compact') || name.contains('eloquence')) score -= 30;
    return score;
  }

  Future<List<Map<String, String>>> loadGermanVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        final list = <Map<String, String>>[];
        final arList = <Map<String, String>>[];
        final nativePools = <String, List<Map<String, String>>>{
          'en': [],
          'tr': [],
          'fr': [],
        };
        for (final item in raw) {
          if (item is Map) {
            final locale = (item['locale'] ?? '').toString();
            final name = (item['name'] ?? '').toString();
            final lc = locale.toLowerCase();
            if (lc.startsWith('de')) {
              list.add({'name': name, 'locale': locale});
            } else if (lc.startsWith('ar')) {
              arList.add({'name': name, 'locale': locale});
            } else if (lc.startsWith('en')) {
              nativePools['en']!.add({'name': name, 'locale': locale});
            } else if (lc.startsWith('tr')) {
              nativePools['tr']!.add({'name': name, 'locale': locale});
            } else if (lc.startsWith('fr')) {
              nativePools['fr']!.add({'name': name, 'locale': locale});
            }
          }
        }
        int rankNative(Map<String, String> v, String code) {
          final n = (v['name'] ?? '').toLowerCase();
          final l = (v['locale'] ?? '').toLowerCase();
          int s = 0;
          if (code == 'en' && (l == 'en-us' || l == 'en_us' || l == 'en-gb' || l == 'en_gb')) s += 30;
          if (code == 'tr' && (l == 'tr-tr' || l == 'tr_tr')) s += 30;
          if (code == 'fr' && (l == 'fr-fr' || l == 'fr_fr')) s += 30;
          if (n.contains('premium')) s += 100;
          if (n.contains('enhanced')) s += 85;
          if (n.contains('neural') || n.contains('wavenet') || n.contains('studio')) s += 80;
          if (n.contains('siri')) s += 75;
          if (n.contains('network')) s += 35;
          if (n.contains('compact') || n.contains('eloquence')) s -= 30;
          return s;
        }
        nativePools.forEach((code, pool) {
          if (pool.isNotEmpty) {
            pool.sort((a, b) => rankNative(b, code).compareTo(rankNative(a, code)));
            _nativeVoicesByLang[code] = pool.first;
          }
        });
        arList.sort((a, b) {
          int rank(Map<String, String> v) {
            final n = (v['name'] ?? '').toLowerCase();
            final l = (v['locale'] ?? '').toLowerCase();
            int s = 0;
            if (l.contains('eg')) s += 40;
            if (l.contains('sa') || l == 'ar-001') s += 30;
            if (n.contains('premium')) s += 100;
            if (n.contains('enhanced')) s += 85;
            if (n.contains('neural') || n.contains('wavenet')) s += 80;
            if (n.contains('maged') || n.contains('majed') || n.contains('tarik') || n.contains('laila') || n.contains('salma')) s += 45;
            return s;
          }
          return rank(b).compareTo(rank(a));
        });
        availableArabicVoices = arList;
        if (arList.isNotEmpty) {
          selectedArabicVoiceName = arList.first['name'];
          selectedArabicVoiceLocale = arList.first['locale'];
          _nativeVoicesByLang['ar'] = arList.first;
        }
        list.sort((a, b) => _rankGermanVoice(b).compareTo(_rankGermanVoice(a)));
        availableGermanVoices = list;
        if (list.isNotEmpty) {
          if (selectedVoiceName != null && selectedVoiceName!.isNotEmpty) {
            final match = list.cast<Map<String, String>?>().firstWhere(
                  (v) => v?['name'] == selectedVoiceName,
                  orElse: () => null,
                );
            if (match != null) {
              await _tts.setVoice(match);
              return list;
            }
          }
          selectedVoiceName = list.first['name'];
          selectedVoiceLocale = list.first['locale'];
          await _tts.setVoice(list.first);
        }
      }
    } catch (_) {}
    return availableGermanVoices;
  }

  Future<void> applyPreferredVoice(String? name, String? locale) async {
    selectedVoiceName = name;
    selectedVoiceLocale = locale;
    await init();
    if (name != null && name.isNotEmpty && locale != null && locale.isNotEmpty) {
      try {
        await _tts.setVoice({'name': name, 'locale': locale});
      } catch (_) {}
    }
  }

  String _hashKey(String text, String voice) {
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    final src = '$voice|$text';
    for (int i = 0; i < src.length; i++) {
      final c = src.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ (c + i)) * 0x01000193) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<Directory> _getCacheDir() async {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docDir.path}/dm_tts_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Uint8List _wrapPcm16AsWav(Uint8List pcmBytes, {int sampleRate = 24000, int channels = 1}) {
    final byteRate = sampleRate * channels * 2;
    final blockAlign = channels * 2;
    final dataLen = pcmBytes.length;
    final header = ByteData(44);
    header.setUint8(0, 0x52); header.setUint8(1, 0x49); header.setUint8(2, 0x46); header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataLen, Endian.little);
    header.setUint8(8, 0x57); header.setUint8(9, 0x41); header.setUint8(10, 0x56); header.setUint8(11, 0x45);
    header.setUint8(12, 0x66); header.setUint8(13, 0x6D); header.setUint8(14, 0x74); header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, 16, Endian.little);
    header.setUint8(36, 0x64); header.setUint8(37, 0x61); header.setUint8(38, 0x74); header.setUint8(39, 0x61);
    header.setUint32(40, dataLen, Endian.little);

    final out = Uint8List(44 + dataLen);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, 44 + dataLen, pcmBytes);
    return out;
  }

  Future<void> _playFileAndMaybeAwait(String path, {required double rate, required int epoch, required bool awaitCompletion}) async {
    if (epoch != _speakEpoch) return;
    await ensureIosSpeakerRoute();
    await _tts.stop();
    await _aiPlayer.stop();
    if (epoch != _speakEpoch) return;
    await _aiPlayer.setPlaybackRate(rate.clamp(0.5, 1.5));
    if (!awaitCompletion) {
      await _aiPlayer.play(DeviceFileSource(path));
      return;
    }
    final completer = Completer<void>();
    final sub = _aiPlayer.onPlayerComplete.listen((_) {
      if (!completer.isCompleted) completer.complete();
    });
    Timer? timer;
    try {
      await _aiPlayer.play(DeviceFileSource(path));
      timer = Timer.periodic(const Duration(milliseconds: 120), (t) {
        if (epoch != _speakEpoch && !completer.isCompleted) {
          completer.complete();
        }
      });
      await completer.future.timeout(const Duration(seconds: 35), onTimeout: () {});
    } finally {
      timer?.cancel();
      await sub.cancel();
    }
  }

  Future<bool> _trySpeakWithEdgeCache(
    String text, {
    required String voice,
    double playbackRate = 1.0,
    required int epoch,
    bool awaitCompletion = false,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return false;
    try {
      final dir = await _getCacheDir();
      final key = _hashKey(clean, 'edge_$voice');
      final file = File('${dir.path}/$key.mp3');

      if (!await file.exists()) {
        final mp3 = await EdgeTtsService.synthesizeToMp3(text: clean, voice: voice);
        if (mp3 == null || mp3.isEmpty) return false;
        await file.writeAsBytes(mp3, flush: true);
        unawaited(_enforceCacheLimit());
      }

      if (epoch != _speakEpoch) return true;
      await _playFileAndMaybeAwait(file.path, rate: playbackRate, epoch: epoch, awaitCompletion: awaitCompletion);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _trySpeakWithGeminiCache(
    String text, {
    double playbackRate = 1.0,
    required int epoch,
    bool awaitCompletion = false,
    bool isArabicOrMixed = false,
  }) async {
    if (geminiApiKey.trim().isEmpty || text.trim().isEmpty) return false;
    try {
      final dir = await _getCacheDir();
      final key = _hashKey(text.trim(), 'gem_$geminiVoiceName');
      final file = File('${dir.path}/$key.wav');

      if (!await file.exists()) {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-tts:generateContent',
        );
        final nativeName = AppStrings.languageEnglishName(AppStrings.currentLang);
        final promptText = isArabicOrMixed
            ? (AppStrings.currentLang == 'ar'
                ? trUiFmt('اقرأ النص التالي بصوت طبيعي وواضح جداً (العربي بالمصري والألماني بنطق ألماني سليم): {0}', [text.trim()])
                : 'Read the following mixed $nativeName and German text naturally and clearly (each language with accurate native pronunciation): ${text.trim()}')
            : 'Lies den folgenden deutschen Text natürlich und deutlich vor: ${text.trim()}';
        final body = jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': promptText}
              ]
            }
          ],
          'generationConfig': {
            'responseModalities': ['AUDIO'],
            'speechConfig': {
              'voiceConfig': {
                'prebuiltVoiceConfig': {'voiceName': geminiVoiceName}
              }
            }
          }
        });
        final resp = await http
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'x-goog-api-key': geminiApiKey.trim(),
              },
              body: body,
            )
            .timeout(const Duration(seconds: 22));
        if (resp.statusCode != 200) return false;
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final parts = data['candidates']?[0]?['content']?['parts'] as List<dynamic>?;
        final inline = parts?.cast<Map<String, dynamic>?>().firstWhere(
              (p) => p?['inlineData'] != null,
              orElse: () => null,
            )?['inlineData'] as Map<String, dynamic>?;
        final b64 = inline?['data'] as String?;
        if (b64 == null || b64.isEmpty) return false;
        final rawBytes = base64Decode(b64);
        final mime = (inline?['mimeType'] as String?) ?? '';
        final wavBytes = mime.contains('wav') ? rawBytes : _wrapPcm16AsWav(rawBytes, sampleRate: 24000);
        await file.writeAsBytes(wavBytes, flush: true);
        unawaited(_enforceCacheLimit());
      }

      if (epoch != _speakEpoch) return true;
      await _playFileAndMaybeAwait(file.path, rate: playbackRate, epoch: epoch, awaitCompletion: awaitCompletion);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Pre-caches a single German phrase permanently on disk (skips if already cached).
  Future<bool> preCacheGermanPhrase(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return true;
    try {
      final dir = await _getCacheDir();
      final key = _hashKey(clean, 'edge_$edgeGermanVoice');
      final file = File('${dir.path}/$key.mp3');
      if (await file.exists() && await file.length() > 128) return true;
      final mp3 = await EdgeTtsService.synthesizeToMp3(text: clean, voice: edgeGermanVoice);
      if (mp3 != null && mp3.isNotEmpty) {
        await file.writeAsBytes(mp3, flush: true);
        unawaited(_enforceCacheLimit());
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isGermanPhraseCached(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return false;
    try {
      final dir = await _getCacheDir();
      final key = _hashKey(clean, 'edge_$edgeGermanVoice');
      final f1 = File('${dir.path}/$key.mp3');
      if (await f1.exists() && await f1.length() > 128) return true;
      final gKey = _hashKey(clean, 'gem_$geminiVoiceName');
      final f2 = File('${dir.path}/$gKey.wav');
      return await f2.exists() && await f2.length() > 128;
    } catch (_) {
      return false;
    }
  }

  static const int _maxCacheBytes = 150 * 1024 * 1024; // 150 MB LRU cap

  Future<void> _enforceCacheLimit() async {
    try {
      final dir = await _getCacheDir();
      final entities = await dir.list().toList();
      final files = entities.whereType<File>().toList();
      final stats = <MapEntry<File, FileStat>>[];
      int total = 0;
      for (final f in files) {
        final st = await f.stat();
        total += st.size;
        stats.add(MapEntry(f, st));
      }
      if (total <= _maxCacheBytes) return;
      stats.sort((a, b) => a.value.modified.compareTo(b.value.modified));
      for (final entry in stats) {
        if (total <= (_maxCacheBytes * 0.8).round()) break;
        try {
          await entry.key.delete();
          total -= entry.value.size;
        } catch (e) {
          debugPrint('TTS cache trim error: $e');
        }
      }
    } catch (e) {
      debugPrint('TTS enforceCacheLimit error: $e');
    }
  }

  Future<Map<String, dynamic>> getCacheStats() async {
    try {
      final dir = await _getCacheDir();
      final entities = await dir.list().toList();
      final files = entities.whereType<File>().toList();
      int totalBytes = 0;
      for (final f in files) {
        totalBytes += await f.length();
      }
      return {'count': files.length, 'mb': (totalBytes / (1024 * 1024)).toStringAsFixed(2)};
    } catch (e) {
      debugPrint('TTS getCacheStats error: $e');
      return {'count': 0, 'mb': '0.00'};
    }
  }

  Future<void> clearAudioCache() async {
    try {
      final dir = await _getCacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> speak(
    String text, {
    bool slow = false,
    double? pitch,
    bool forceNeural = false,
    bool forceDeviceVoice = false,
    bool requirePlayback = false,
    int? speaker,
    bool awaitCompletion = false,
    double? playbackRate,
  }) async {
    final int myEpoch = ++_speakEpoch;
    _cancelSequence = true;
    await init();
    if (myEpoch != _speakEpoch) return;
    try {
      await _tts.stop();
      await _aiPlayerInstance?.stop();
    } catch (_) {}
    if (myEpoch != _speakEpoch) return;

    final rate = playbackRate ?? (slow ? 0.78 : 1.0);

    // Layer 1: Microsoft Edge Neural TTS (strictly opt-in via Settings; bypassed during calls)
    if (!forceDeviceVoice && useEdgeTts) {
      final ok = await _trySpeakWithEdgeCache(
        text,
        voice: edgeGermanVoice,
        playbackRate: rate,
        epoch: myEpoch,
        awaitCompletion: awaitCompletion,
      );
      if (ok) { lastUsedEngine = trUiFmt('✅ Edge البشري ({0})', [edgeGermanVoice]); return; }
      if (myEpoch != _speakEpoch) return;
    }

    // Layer 2: Gemini Neural TTS (bypassed during calls)
    if (!forceDeviceVoice && (useGeminiTts || forceNeural) && geminiApiKey.trim().isNotEmpty) {
      final ok = await _trySpeakWithGeminiCache(
        text,
        playbackRate: rate,
        epoch: myEpoch,
        awaitCompletion: awaitCompletion,
      );
      if (ok) { lastUsedEngine = trUiFmt('✅ Gemini العصبي ({0})', [geminiVoiceName]); return; }
      if (myEpoch != _speakEpoch) return;
    }

    if (myEpoch != _speakEpoch) return;
    lastUsedEngine = (!forceDeviceVoice && useEdgeTts)
        ? trUi('⚠️ صوت الجهاز الأوفلاين (تعذر الاتصال بـ Edge)')
        : trUi('🔊 صوت الجهاز الأوفلاين');

    // Layer 3: Smart Offline Device Voice (Enhanced/Premium auto-selected)
    try {
      await _aiPlayerInstance?.stop();
      await _tts.stop();
      if (myEpoch != _speakEpoch) return;
      await ensureIosSpeakerRoute();
      await _tts.setLanguage('de-DE');
      if (speaker != null && availableGermanVoices.isNotEmpty) {
        final voice=availableGermanVoices[speaker % availableGermanVoices.length];
        await _tts.setVoice({'name':voice['name']!, 'locale':voice['locale']!});
      } else if (selectedVoiceName != null && selectedVoiceLocale != null) {
        await _tts.setVoice({'name': selectedVoiceName!, 'locale': selectedVoiceLocale!});
      }
      final deviceRate = slow
          ? 0.30
          : (playbackRate != null ? (defaultRate * playbackRate).clamp(0.28, 0.65) : defaultRate);
      await _tts.setSpeechRate(deviceRate);
      await _tts.setPitch(pitch ?? defaultPitch);
      if (myEpoch != _speakEpoch) return;
      await _tts.awaitSpeakCompletion(awaitCompletion);
      final status=await _tts.speak(text);
      if(requirePlayback && status!=1) throw StateError('Speech unavailable');
    } catch (_) {if(requirePlayback) rethrow;}
  }

  Future<void> _applyNativeDeviceVoice(String langCode) async {
    if (langCode == 'ar' && selectedArabicVoiceName != null && selectedArabicVoiceLocale != null) {
      await _tts.setLanguage(selectedArabicVoiceLocale!);
      await _tts.setVoice({'name': selectedArabicVoiceName!, 'locale': selectedArabicVoiceLocale!});
      return;
    }
    final match = _nativeVoicesByLang[langCode];
    if (match != null && match['name'] != null && match['locale'] != null) {
      await _tts.setLanguage(match['locale']!);
      await _tts.setVoice({'name': match['name']!, 'locale': match['locale']!});
      return;
    }
    await _tts.setLanguage(AppStrings.ttsLocaleForNative(langCode));
  }

  Future<void> speakArabic(
    String text, {
    double playbackRate = 1.0,
    bool awaitCompletion = false,
    bool forceDeviceVoice = false,
  }) async {
    final int myEpoch = ++_speakEpoch;
    _cancelSequence = true;
    await init();
    if (myEpoch != _speakEpoch) return;
    try {
      await _tts.stop();
      await _aiPlayerInstance?.stop();
    } catch (_) {}
    if (myEpoch != _speakEpoch) return;

    if (!forceDeviceVoice && useEdgeTts) {
      final ok = await _trySpeakWithEdgeCache(
        text,
        voice: edgeArabicVoice,
        playbackRate: playbackRate,
        epoch: myEpoch,
        awaitCompletion: awaitCompletion,
      );
      if (ok) { lastUsedEngine = trUiFmt('✅ Edge البشري ({0})', [edgeArabicVoice]); return; }
      if (myEpoch != _speakEpoch) return;
    }

    if (!forceDeviceVoice && useGeminiTts && geminiApiKey.trim().isNotEmpty) {
      final ok = await _trySpeakWithGeminiCache(
        text,
        playbackRate: playbackRate,
        epoch: myEpoch,
        awaitCompletion: awaitCompletion,
        isArabicOrMixed: true,
      );
      if (ok || myEpoch != _speakEpoch) return;
    }

    if (myEpoch != _speakEpoch) return;
    if (forceDeviceVoice) lastUsedEngine = trUi('🔊 صوت الجهاز الأوفلاين');
    try {
      await ensureIosSpeakerRoute();
      await _applyNativeDeviceVoice(AppStrings.currentLang);
      await _tts.setSpeechRate((playbackRate * 0.50).clamp(0.32, 0.62));
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(awaitCompletion);
      await _tts.speak(text);
    } catch (e) {
      debugPrint('speakArabic device fallback error: $e');
    }
  }

  /// Cleans Markdown/emojis and speaks mixed Arabic + German text segment-by-segment
  /// in native Egyptian Arabic and German voices (ideal for Live Teacher Voice Call!).
  Future<void> speakBilingual(String rawText, {double playbackRate = 1.0, bool forceDeviceVoice = false}) async {
    final int myEpoch = ++_speakEpoch;
    _cancelSequence = true;
    await init();
    if (myEpoch != _speakEpoch) return;
    try {
      await _tts.stop();
      await _aiPlayerInstance?.stop();
    } catch (_) {}
    if (myEpoch != _speakEpoch) return;

    final cleaned = rawText
        .replaceAll(RegExp(r'[*#`_~>]+'), ' ')
        .replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return;

    if (!forceDeviceVoice && !useEdgeTts && useGeminiTts && geminiApiKey.trim().isNotEmpty) {
      final ok = await _trySpeakWithGeminiCache(
        cleaned,
        playbackRate: playbackRate,
        epoch: myEpoch,
        awaitCompletion: true,
        isArabicOrMixed: true,
      );
      if (ok || myEpoch != _speakEpoch) return;
    }

    final segments = _splitBilingualSegments(cleaned);
    for (final seg in segments) {
      if (myEpoch != _speakEpoch) break;
      final txt = seg['text'] ?? '';
      final isDe = seg['lang'] == 'de';
      if (txt.trim().isEmpty) continue;

      bool spoken = false;
      if (!forceDeviceVoice && useEdgeTts) {
        spoken = await _trySpeakWithEdgeCache(
          txt,
          voice: isDe ? edgeGermanVoice : edgeArabicVoice,
          playbackRate: playbackRate,
          epoch: myEpoch,
          awaitCompletion: true,
        );
      }
      if (!forceDeviceVoice && !spoken && myEpoch == _speakEpoch && useGeminiTts && geminiApiKey.trim().isNotEmpty) {
        spoken = await _trySpeakWithGeminiCache(
          txt,
          playbackRate: playbackRate,
          epoch: myEpoch,
          awaitCompletion: true,
          isArabicOrMixed: !isDe,
        );
      }
      if (!spoken && myEpoch == _speakEpoch) {
        try {
          await ensureIosSpeakerRoute();
          if (isDe) {
            await _tts.setLanguage('de-DE');
            if (selectedVoiceName != null && selectedVoiceLocale != null) {
              await _tts.setVoice({'name': selectedVoiceName!, 'locale': selectedVoiceLocale!});
            }
          } else {
            await _applyNativeDeviceVoice(AppStrings.currentLang);
          }
          await _tts.setSpeechRate((playbackRate * defaultRate).clamp(0.28, 0.65));
          await _tts.awaitSpeakCompletion(true);
          await _tts.speak(txt);
        } catch (_) {}
      }
    }
  }

  List<Map<String, String>> _splitBilingualSegments(String text) {
    final result = <Map<String, String>>[];
    if (AppStrings.currentLang != 'ar') {
      // For Latin-script native languages (EN/TR/FR), split ONLY quoted German phrases as 'de'
      // so explanations are spoken in the user's native voice instead of a German accent.
      final quotedDe = RegExp(r'["„“«]([^"“”»]+)["“”»]');
      int lastEnd = 0;
      for (final m in quotedDe.allMatches(text)) {
        if (m.start > lastEnd) {
          final nativePart = text.substring(lastEnd, m.start).trim();
          if (nativePart.isNotEmpty) result.add({'lang': 'ar', 'text': nativePart});
        }
        final dePart = (m.group(1) ?? '').trim();
        if (dePart.isNotEmpty) result.add({'lang': 'de', 'text': dePart});
        lastEnd = m.end;
      }
      if (lastEnd < text.length) {
        final tail = text.substring(lastEnd).trim();
        if (tail.isNotEmpty) result.add({'lang': 'ar', 'text': tail});
      }
      if (result.isEmpty) {
        result.add({'lang': 'ar', 'text': text});
      }
      return result;
    }

    final germanRun = RegExp(r'''["„“']?[A-Za-zÄÖÜäöüß][A-Za-zÄÖÜäöüß0-9\s,.;:!?\-'’„“"]+''');
    int lastEnd = 0;
    for (final m in germanRun.allMatches(text)) {
      if (m.start > lastEnd) {
        final arPart = text.substring(lastEnd, m.start).replaceAll(RegExp(r'["„“«»()]+'), ' ').trim();
        if (arPart.isNotEmpty) result.add({'lang': 'ar', 'text': arPart});
      }
      final dePart = m.group(0)!.replaceAll(RegExp(r'["„“«»]+'), '').trim();
      if (dePart.isNotEmpty) result.add({'lang': 'de', 'text': dePart});
      lastEnd = m.end;
    }
    if (lastEnd < text.length) {
      final tail = text.substring(lastEnd).replaceAll(RegExp(r'["„“«»()]+'), ' ').trim();
      if (tail.isNotEmpty) result.add({'lang': 'ar', 'text': tail});
    }
    if (result.isEmpty) {
      final hasAr = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
      result.add({'lang': hasAr ? 'ar' : 'de', 'text': text});
    }
    return result;
  }

  Future<void> playDialogueSequence(
    List<DialogueLine> lines, {
    required void Function(int activeIndex) onLineChanged,
    required void Function() onDone,
  }) async {
    final int myEpoch = ++_speakEpoch;
    await init();
    _cancelSequence = false;
    try {
      await _aiPlayerInstance?.stop();
      await _tts.stop();
    } catch (_) {}
    for (int i = 0; i < lines.length; i++) {
      if (_cancelSequence || myEpoch != _speakEpoch) break;
      onLineChanged(i);
      bool spoken = false;
      if (useEdgeTts) {
        final voice = i % 2 == 0 ? edgeGermanVoice : (edgeGermanVoice == 'de-DE-KatjaNeural' ? 'de-DE-ConradNeural' : 'de-DE-KatjaNeural');
        spoken = await _trySpeakWithEdgeCache(lines[i].de, voice: voice, playbackRate: 1.0, epoch: myEpoch, awaitCompletion: true);
      }
      if (!spoken && !_cancelSequence && myEpoch == _speakEpoch) {
        try {
          await ensureIosSpeakerRoute();
          await _tts.setLanguage('de-DE');
          if (selectedVoiceName != null && selectedVoiceLocale != null) {
            await _tts.setVoice({'name': selectedVoiceName!, 'locale': selectedVoiceLocale!});
          }
          await _tts.setSpeechRate(defaultRate);
          await _tts.setPitch(i % 2 == 0 ? defaultPitch : (defaultPitch + 0.1).clamp(0.7, 1.3));
          await _tts.awaitSpeakCompletion(true);
          await _tts.speak(lines[i].de);
        } catch (_) {}
      }
      if (_cancelSequence || myEpoch != _speakEpoch) break;
      await Future.delayed(const Duration(milliseconds: 300));
    }
    onDone();
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _aiPlayerInstance?.dispose();
      _aiPlayerInstance = null;
    } catch (e) {
      debugPrint('TtsService dispose error: $e');
    }
  }

  Future<void> stop() async {
    _speakEpoch++;
    _cancelSequence = true;
    try {
      await _tts.stop();
      await _aiPlayerInstance?.stop();
    } catch (_) {}
  }
}
