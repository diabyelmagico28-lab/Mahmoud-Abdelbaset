class ShadowingCue {
  final Duration start;
  final Duration end;
  final String de;
  final String translation;
  final List<int> wordOffsetsMs;
  final String? audioUrl;
  final String? fallbackAudioUrl;
  final String? speaker;
  final String? speakerUrl;
  final String? license;
  final String? sourceUrl;

  const ShadowingCue({
    required this.start,
    required this.end,
    required this.de,
    this.translation = '',
    this.wordOffsetsMs = const [],
    this.audioUrl,
    this.fallbackAudioUrl,
    this.speaker,
    this.speakerUrl,
    this.license,
    this.sourceUrl,
  });

  ShadowingCue copyWith({
    Duration? start,
    Duration? end,
    String? de,
    String? translation,
    List<int>? wordOffsetsMs,
    String? audioUrl,
    String? fallbackAudioUrl,
    String? speaker,
    String? speakerUrl,
    String? license,
    String? sourceUrl,
  }) =>
      ShadowingCue(
        start: start ?? this.start,
        end: end ?? this.end,
        de: de ?? this.de,
        translation: translation ?? this.translation,
        wordOffsetsMs: wordOffsetsMs ?? this.wordOffsetsMs,
        audioUrl: audioUrl ?? this.audioUrl,
        fallbackAudioUrl: fallbackAudioUrl ?? this.fallbackAudioUrl,
        speaker: speaker ?? this.speaker,
        speakerUrl: speakerUrl ?? this.speakerUrl,
        license: license ?? this.license,
        sourceUrl: sourceUrl ?? this.sourceUrl,
      );

  Map<String, dynamic> toJson() => {
        's': start.inMilliseconds,
        'e': end.inMilliseconds,
        'de': de,
        'tr': translation,
        if (wordOffsetsMs.isNotEmpty) 'w': wordOffsetsMs,
        if (audioUrl != null && audioUrl!.isNotEmpty) 'audioUrl': audioUrl,
        if (fallbackAudioUrl != null && fallbackAudioUrl!.isNotEmpty) 'fallbackAudioUrl': fallbackAudioUrl,
        if (speaker != null && speaker!.isNotEmpty) 'speaker': speaker,
        if (speakerUrl != null && speakerUrl!.isNotEmpty) 'speakerUrl': speakerUrl,
        if (license != null && license!.isNotEmpty) 'license': license,
        if (sourceUrl != null && sourceUrl!.isNotEmpty) 'sourceUrl': sourceUrl,
      };

  factory ShadowingCue.fromJson(Map<String, dynamic> j) => ShadowingCue(
        start: Duration(milliseconds: (j['s'] as num?)?.toInt() ?? 0),
        end: Duration(milliseconds: (j['e'] as num?)?.toInt() ?? 0),
        de: (j['de'] ?? '').toString(),
        translation: (j['tr'] ?? j['ar'] ?? '').toString(),
        wordOffsetsMs: (j['w'] as List<dynamic>?)
                ?.map((e) => (e as num).toInt())
                .toList() ??
            const [],
        audioUrl: j['audioUrl']?.toString(),
        fallbackAudioUrl: j['fallbackAudioUrl']?.toString(),
        speaker: j['speaker']?.toString(),
        speakerUrl: j['speakerUrl']?.toString(),
        license: j['license']?.toString(),
        sourceUrl: j['sourceUrl']?.toString(),
      );
}

class ShadowingSession {
  final String id;

  /// 'tatoeba' | 'common_voice' | 'librivox'
  final String source;

  /// 'clip_pack' (one MP3 per cue) | 'library_track' (one continuous MP3 with timestamps)
  final String mode;

  /// 'A1' | 'A2' | 'B1' | 'B2'
  final String level;

  final String title;
  final String titleDe;
  final String topic;
  final int durationSec;
  final String? audioUrl;
  final String? fallbackAudioUrl;
  final String speaker;
  final String license;
  final String sourceUrl;
  final String licenseUrl;
  final List<ShadowingCue> cues;

  const ShadowingSession({
    required this.id,
    required this.source,
    required this.mode,
    required this.level,
    required this.title,
    required this.titleDe,
    required this.topic,
    required this.durationSec,
    this.audioUrl,
    this.fallbackAudioUrl,
    required this.speaker,
    required this.license,
    required this.sourceUrl,
    required this.licenseUrl,
    required this.cues,
  });

  bool get isClipPack => mode == 'clip_pack';

  String get durationLabel {
    final m = (durationSec ~/ 60).toString().padLeft(2, '0');
    final s = (durationSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  factory ShadowingSession.fromJson(Map<String, dynamic> j) => ShadowingSession(
        id: (j['id'] ?? '').toString(),
        source: (j['source'] ?? '').toString(),
        mode: (j['mode'] ?? 'library_track').toString(),
        level: (j['level'] ?? 'A1').toString(),
        title: (j['title'] ?? '').toString(),
        titleDe: (j['titleDe'] ?? '').toString(),
        topic: (j['topic'] ?? '').toString(),
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
        audioUrl: j['audioUrl']?.toString(),
        fallbackAudioUrl: j['fallbackAudioUrl']?.toString(),
        speaker: (j['speaker'] ?? '').toString(),
        license: (j['license'] ?? '').toString(),
        sourceUrl: (j['sourceUrl'] ?? '').toString(),
        licenseUrl: (j['licenseUrl'] ?? '').toString(),
        cues: (j['cues'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ShadowingCue.fromJson)
            .where((c) => c.de.trim().isNotEmpty)
            .toList(),
      );
}
