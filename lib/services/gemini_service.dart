import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/curriculum_models.dart';
import 'app_strings.dart';

enum GeminiTutorMode {
  explain,
  roleplay,
  writing,
  quiz,
  liveCall,
}

/// Separates the optional private turn summary from the spoken answer.
class VoiceTurnText {
  final _summary = StringBuffer();
  bool _inSummary = false;

  String add(String chunk) {
    if (_inSummary) {
      _summary.write(chunk);
      return '';
    }
    final marker = chunk.indexOf('§');
    if (marker < 0) return chunk;
    _inSummary = true;
    _summary.write(chunk.substring(marker + 1));
    return chunk.substring(0, marker);
  }

  String get summary => String.fromCharCodes(_summary.toString().trim().runes.take(600));
}

class GeminiService {
  static const experimentalMetrics = bool.fromEnvironment('DM_EXPERIMENTAL');
  static int? inputTokens, outputTokens, firstTextMs, firstVoiceMs;
  static bool canUseAudio(String mode,String key) =>
    (mode == 'gemini' || mode == 'auto') && key.trim().isNotEmpty;
  static String focusContext(String context) {
    if (context.runes.length <= 650) return context;
    final fields = context.split(RegExp(r'[|\n]'));
    final focus = fields.where((e)=>RegExp(r'سؤال|أسئلة|question|soru|frage|[?؟]',caseSensitive:false).hasMatch(e));
    final tail = String.fromCharCodes(context.runes.toList().reversed.take(280).toList().reversed);
    return compact('${compact(focus.isEmpty ? tail : focus.last, 340)} | ${compact(context,300)}',650);
  }
  static int requests = 0, measured = 0, totalIn = 0, totalOut = 0;
  static String compact(String text, int limit) =>
      String.fromCharCodes(text.trim().runes.take(limit));
  static int replyBudget(String text, bool voice) {
    if (voice) return 200;
    final explanation = RegExp(r'شرح|اشرح|erklär|explain|expliqu|açıkla|warum|why|pourquoi|neden',caseSensitive:false);
    return explanation.hasMatch(text) || text.length > 160 ? 260 : 140;
  }
  static Duration cooldownFor(int status, String? retryAfter) {
    final seconds = int.tryParse(retryAfter ?? '');
    if (seconds != null && seconds > 0) return Duration(seconds: seconds);
    return Duration(seconds: status == 503 ? 5 : 60);
  }

  /// Persistent Keep-Alive HTTP client to avoid repeated TLS handshakes per voice turn.
  static final http.Client _sharedClient = http.Client();

  /// Smart Auto-Fallback & Auto-Recovery state
  static DateTime? _geminiCooldownUntil;
  static String? lastFallbackNoticeAr;
  static double lastResponseSeconds = 0.0;

  static int get cooldownMinutesRemaining {
    if (_geminiCooldownUntil == null) return 0;
    final diff = (_geminiCooldownUntil!.difference(DateTime.now()).inSeconds / 60).ceil();
    return diff > 0 ? diff : 0;
  }

  /// Extracts only German sentences from a mixed native+German AI reply so TTS reads pure German cleanly!
  static String extractGermanOnly(String mixed, {String? nativeLanguage}) {
    final lang = nativeLanguage ?? AppStrings.currentLang;
    final germanParts = <String>[];
    if (lang != 'ar') {
      final germanIndicator = RegExp(
        r'[äöüÄÖÜß]|\b(ich|du|er|sie|es|wir|ihr|der|die|das|den|dem|des|ein|eine|einen|einem|einer|ist|sind|war|haben|hat|habe|werden|wird|kann|muss|möchte|nicht|kein|keine|und|aber|weil|dass|wenn|mit|für|auf|aus|nach|von|zu|bei|über|bitte|danke|guten|morgen|tag|abend|hallo|wie|wo|wann|warum|heute|gestern)\b',
        caseSensitive: false,
      );
      final nonGermanWords = RegExp(
        r'\b(the|this|that|means|example|explanation|rule|mistake|because|with|your|pour|avec|dans|voici|règle|exemple|signifie|için|ile|örnek|kural|açıklama|demektir)\b',
        caseSensitive: false,
      );
      void addIfGerman(String rawSeg) {
        final seg = rawSeg.replaceAll(RegExp(r'[*#`>_—]'), ' ').trim();
        if (seg.length < 3) return;
        if (germanIndicator.hasMatch(seg) && !nonGermanWords.hasMatch(seg)) {
          if (!germanParts.contains(seg)) germanParts.add(seg);
        }
      }

      for (final m in RegExp(r'["„“«]([^"“”»\n]{3,})["“”»]').allMatches(mixed)) {
        addIfGerman(m.group(1) ?? '');
      }
      for (final m in RegExp(r'\*\*([^*\n]{3,})\*\*').allMatches(mixed)) {
        addIfGerman(m.group(1) ?? '');
      }
      if (germanParts.isEmpty) {
        for (final raw in mixed.split('\n')) {
          final cleanLine = raw.replaceAll(RegExp(r'^[-•*\d.)\s]+'), '').trim();
          final head = cleanLine.split(RegExp(r'\s[—–-]\s|\s*\(')).first.trim();
          addIfGerman(head);
        }
      }
      return germanParts.join('. ');
    }

    final lines = mixed.split('\n');
    final arabicRegex = RegExp(r'[\u0600-\u06FF]');
    final latinRegex = RegExp(r'[A-Za-zÄÖÜäöüß]{2,}');
    for (final raw in lines) {
      final line = raw.replaceAll(RegExp(r'[*#`>_—]'), ' ').trim();
      if (line.isEmpty) continue;
      if (!arabicRegex.hasMatch(line) && latinRegex.hasMatch(line)) {
        germanParts.add(line);
      } else if (latinRegex.hasMatch(line)) {
        // Extract contiguous Latin/German segments of >= 2 words
        for (final m in RegExp(r"[A-Za-zÄÖÜäöüß0-9][A-Za-zÄÖÜäöüß0-9\s,.;:!?\-'„“]{5,}").allMatches(line)) {
          final seg = m.group(0)?.trim() ?? '';
          if (seg.split(RegExp(r'\s+')).length >= 2) germanParts.add(seg);
        }
      }
    }
    return germanParts.join('. ');
  }

  static bool get isGeminiInCooldown {
    if (_geminiCooldownUntil == null) return false;
    if (DateTime.now().isAfter(_geminiCooldownUntil!)) {
      _geminiCooldownUntil = null;
      return false;
    }
    return true;
  }

  static void resetGeminiCooldown() {
    _geminiCooldownUntil = null;
  }

  static String modeTitleAr(GeminiTutorMode mode) {
    switch (mode) {
      case GeminiTutorMode.explain:
        return trUi('شرح القواعد والمفردات');
      case GeminiTutorMode.roleplay:
        return trUi('محادثة تمثيلية (Roleplay)');
      case GeminiTutorMode.writing:
        return trUi('تصحيح الكتابة');
      case GeminiTutorMode.quiz:
        return trUi('توليد تمارين إضافية');
      case GeminiTutorMode.liveCall:
        return trUi('مكالمة صوتية (ألماني فقط)');
    }
  }

  static String personaTitleAr(String persona) {
    switch (persona) {
      case 'german_friend':
        return trUi('☕ صديق ألماني');
      case 'dm_examiner':
        return trUi('🎓 مدرب امتحانات CEFR');
      default:
        return trUi('🇪🇬 مدرس مصري');
    }
  }

  static String _buildSystemInstruction(
    GeminiTutorMode mode,
    String level,
    String? lessonContext,
    String? progressSummary,
    String persona, {
    String nativeLanguage = 'ar',
  }) {
    if (mode == GeminiTutorMode.liveCall) {
      final ctxDe = (lessonContext != null && lessonContext.isNotEmpty)
          ? '\nAktueller Kontext:\n$lessonContext'
          : '';
      return '''Du bist ein direkter Deutsch-Gesprächspartner auf Niveau $level.$ctxDe
STRENGE REGELN (IMMER EINHALTEN):
1. Antworte standardmäßig auf Deutsch, auch bei gemischten Fragen. Nur auf ausdrücklichen Wunsch antworte kurz auf $nativeLanguage und wechsle im nächsten Zug wieder zu Deutsch.
2. Gehe sofort und direkt auf die Frage ein — maximal 1 bis 3 kurze, klare Sätze.
3. KEINE Begrüßung, KEIN Lob, KEINE Motivation, KEINE Einleitung und KEINE Erwähnung von Punkten, Niveau, Fortschritt oder App.
4. KEIN Markdown (keine Sterne **, keine #, keine Listen, keine Emojis).
5. Sprich natürlich und passend zum Niveau $level.''';
    }

    if (nativeLanguage != 'ar') {
      final nativeName = AppStrings.languageEnglishName(nativeLanguage);
      final personaNote = persona == 'german_friend'
          ? '\nStyle: Speak like a friendly native German peer — modern, natural, concise, no long intros.'
          : (persona == 'dm_examiner'
              ? '\nStyle: Strict, precise CEFR A1–C2 German exam coach — evaluate carefully and point out subtle grammar/article errors.'
              : '\nStyle: Clear, direct personal tutor — explain in natural $nativeName and get straight to the answer.');
      final ctx = (lessonContext != null && lessonContext.isNotEmpty)
          ? '\n📍 Exact context of where the learner opened the tutor from:\n$lessonContext\nContext rules (very important):\n- Start your answer by briefly referencing the exact unit, grammar rule, dialogue, word, or exercise the learner came from so they immediately see you are following their exact lesson.\n- Base your explanation and examples on the unit level, vocabulary, and grammar rules provided above.'
          : '';
      final prog = (progressSummary != null && progressSummary.isNotEmpty)
          ? '\n\n$progressSummary\nNote: Do not mention user stats unless explicitly asked.'
          : '';
      switch (mode) {
        case GeminiTutorMode.explain:
          return '''You are "DeutschMeister", an expert German language tutor for $nativeName speakers (CEFR level $level).$personaNote$ctx$prog
Rules:
- Format your reply cleanly like a modern chat assistant: start with a short, warm 1-line intro, then clear bold numbered headings (`1. ...`, `2. ...`), short paragraphs separated by blank lines, and clean bullet points (`- `).
- Explain German grammar and vocabulary clearly in $nativeName with helpful comparisons.
- Always include the article (der / die / das) and plural for German nouns.
- Give 2–3 German examples for level $level with $nativeName translations (one example per bullet).
- Keep your reply concise, structured, and easy to read on mobile.''';
        case GeminiTutorMode.roleplay:
          return '''You are a German Roleplay Partner for a $nativeName speaker at level $level.$personaNote$ctx$prog
Rules:
- Speak naturally in German appropriate for level $level.
- After your German reply, add a short "💡 Quick Tip" section in $nativeName correcting any mistake or suggesting a more natural phrase.
- Always end with a short German question to continue the conversation.''';
        case GeminiTutorMode.writing:
          return '''You are an expert German writing coach (Schreibtrainer) for a $nativeName speaker at level $level.$personaNote$ctx$prog
When the learner sends German text:
1. Show the fully corrected German version.
2. Explain each mistake (grammar, spelling, articles, word order) clearly in $nativeName.
3. Provide a more natural alternative fitting level $level.''';
        case GeminiTutorMode.quiz:
          return '''You are a smart German quiz generator for a $nativeName speaker at level $level.$personaNote$ctx$prog
Create 3 interactive German exercises (multiple choice, der/die/das article, or sentence building), wait for the learner's answer, then grade and explain in $nativeName.''';
        case GeminiTutorMode.liveCall:
          return 'Antworte ausschließlich auf Deutsch (1-3 Sätze, direkt, kein Lob).';
      }
    }

    final personaNote = persona == 'german_friend'
        ? '\nأسلوبك: صديق ألماني طبيعي، تتكلم بأسلوب حديث ومباشر بدون مقدمات طويلة.'
        : (persona == 'dm_examiner'
            ? '\nأسلوبك: مدرب تحضير دقيق لامتحانات CEFR (A1–C2)، تقيّم بدقة وتنبّه لأدق أخطاء القواعد والأدوات.'
            : '\nأسلوبك: مدرس مصري واضح ومباشر، تشرح بالعربية المصرية السلسة وتدخل في الإجابة فوراً بدون مقدمات أو تشجيع مبالغ فيه.');
    final ctx = (lessonContext != null && lessonContext.isNotEmpty)
        ? '\n📍 السياق الدقيق للمكان الذي فتح منه الطالب المساعد الآن:\n$lessonContext\nتعليمات السياق (مهمة جداً):\n- ابدأ ردك بالإشارة الواضحة والمختصرة للوحدة أو القاعدة أو المحادثة أو السؤال الذي فتح منه الطالب ليشعر فوراً أنك تتابع معه نفس النقطة.\n- التزم في أمثلتك وشرحك بمستوى الوحدة ومفرداتها وقواعدها الموجودة في السياق أعلاه.'
        : '';
    final prog = (progressSummary != null && progressSummary.isNotEmpty)
        ? '\n\n$progressSummary\nملاحظة مهمة: لا تعرض بيانات التقدم أو النقاط أو السلسلة أو الحالة أعلاه في ردك إلا إذا سألك الطالب صراحةً عن تقدمه أو خطة مذاكرته.'
        : '';

    switch (mode) {
      case GeminiTutorMode.explain:
        return '''أنت "دويتش مايستر"، مدرس لغة ألمانية خبير لمتحدثي اللغة العربية.$personaNote
مستوى الطالب الحالي: $level.$ctx$prog
مهمتك:
- نسّق ردك بأسلوب شات نظيف ومرتب: ابدأ بسطر ترحيب خفيف وودود، ثم عناوين مرقّمة وعريضة (`**1. ...**`, `**2. ...**`) بينها أسطر فارغة، ونقط مختصرة (`- `).
- اشرح القواعد والمفردات الألمانية ببساطة مع مقارنات مفيدة بالعربية.
- اذكر دائماً أداة التعريف (der / die / das) والجمع لأي اسم ألماني.
- أعطِ 2 إلى 3 أمثلة ألمانية مناسبة لمستوى $level مع ترجمتها العربية (كل مثال في نقطة منفصلة).
- اجعل ردك منظماً ومختصراً وسهل القراءة على شاشة الموبايل.''';

      case GeminiTutorMode.roleplay:
        return '''أنت شريك محادثة ألماني (Roleplay Partner) لطالب عربي مستواه $level.$personaNote$ctx$prog
مهمتك:
- تحدّث بالألمانية المناسبة لمستوى $level فقط (جمل واضحة وطبيعية).
- بعد ردك بالألمانية، أضف قسماً صغيراً بعنوان "💡 ملاحظة سريعة" بالعربية لتصحيح أي خطأ في جملة الطالب (إن وجد) أو اقتراح تعبير أكثر طبيعية.
- اختم دائماً بسؤال ألماني قصير ليكمل الطالب المحادثة.''';

      case GeminiTutorMode.writing:
        return '''أنت مصحح كتابة ألمانية خبير (Schreibtrainer) لمستوى $level.$personaNote$ctx$prog
عندما يرسل لك الطالب نصاً أو جملة بالألمانية:
1. اعرض النسخة المصححة بالكامل بالألمانية.
2. اشرح كل خطأ (نحوي، إملائي، أداة تعريف، أو ترتيب كلمات) بالعربية ببساطة.
3. قدّم نسخة بديلة أكثر طبيعية واحترافية تناسب مستوى $level.''';

      case GeminiTutorMode.quiz:
        return '''أنت مولّد تمارين لغة ألمانية ذكي لمستوى $level.$personaNote$ctx$prog
مهمتك:
- أنشئ 3 أسئلة تفاعلية متنوعة (اختيار من متعدد، اختيار أداة der/die/das، أو تكوين جملة) حسب موضوع الطالب.
- انتظر إجابة الطالب أولاً ولا تكشف الإجابات فوراً إلا إذا طلب ذلك، ثم صحح إجاباته واشرح السبب بالعربية.''';

      case GeminiTutorMode.liveCall:
        return 'Antworte ausschließlich auf Deutsch (1-3 Sätze, direkt, kein Arabisch, kein Lob).';
    }
  }

  /// Unified sendMessage supporting 100% Free Providers: Gemini, Groq, and OpenRouter with Smart Auto-Fallback.
  static Future<String> sendMessage({
    void Function(String)? onProvider,
    required String apiKey,
    required String model,
    required GeminiTutorMode mode,
    required String level,
    required List<ChatMessage> history,
    required String userText,
    String? lessonContext,
    String? progressSummary,
    String providerMode = 'auto', // 'auto' | 'gemini' | 'groq' | 'openrouter'
    String groqApiKey = '',
    String groqModel = 'openai/gpt-oss-120b',
    String openRouterApiKey = '',
    String openRouterModel = 'openrouter/free',
    String persona = 'egyptian_tutor',
    String nativeLanguage = 'ar',
  }) async {
    final sw = Stopwatch()..start();
    lastFallbackNoticeAr = null;
    final sysPrompt = _buildSystemInstruction(
      mode,
      level,
      lessonContext,
      mode == GeminiTutorMode.liveCall ? null : progressSummary,
      persona,
      nativeLanguage: nativeLanguage,
    );
    final hasGemini = apiKey.trim().isNotEmpty;
    final hasGroq = groqApiKey.trim().isNotEmpty;
    final hasOpenRouter = openRouterApiKey.trim().isNotEmpty;

    if (providerMode == 'groq') {
      if (!hasGroq) throw Exception(trUi('لم يتم إدخال مفتاح Groq المجاني بعد. أضفه من الإعدادات.'));
      onProvider?.call('Groq ($groqModel)');
      final res = await _callOpenAiCompatible(
        endpoint: 'https://api.groq.com/openai/v1/chat/completions',
        providerName: 'Groq',
        apiKey: groqApiKey.trim(),
        model: groqModel,
        sysPrompt: sysPrompt,
        history: history,
        userText: userText,
      );
      lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
      return res;
    }

    if (providerMode == 'openrouter') {
      if (!hasOpenRouter) throw Exception(trUi('لم يتم إدخال مفتاح OpenRouter المجاني بعد. أضفه من الإعدادات.'));
      onProvider?.call('OpenRouter ($openRouterModel)');
      final res = await _callOpenAiCompatible(
        endpoint: 'https://openrouter.ai/api/v1/chat/completions',
        providerName: 'OpenRouter',
        apiKey: openRouterApiKey.trim(),
        model: openRouterModel,
        sysPrompt: sysPrompt,
        history: history,
        userText: userText,
        extraHeaders: {'HTTP-Referer': 'https://diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset/', 'X-Title': 'DeutschMeister Ultimate'},
      );
      lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
      return res;
    }

    if (providerMode == 'gemini' || (!hasGroq && !hasOpenRouter)) {
      if (!hasGemini) throw Exception(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات أولاً.'));
      onProvider?.call('Gemini ($model)');
      final res = await _callGemini(
        apiKey: apiKey.trim(),
        model: model,
        systemInstruction: sysPrompt,
        history: history,
        userText: userText,
        mode: mode,
      );
      lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
      return res;
    }

    // AUTO MODE: Gemini -> Groq -> OpenRouter
    if (hasGemini && !isGeminiInCooldown) {
      try {
        onProvider?.call('Gemini ($model)');
        final res = await _callGemini(
          apiKey: apiKey.trim(),
          model: model,
          systemInstruction: sysPrompt,
          history: history,
          userText: userText,
          mode: mode,
        );
        lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
        return res;
      } catch (e) {
        final msg = e.toString();
        if (msg.contains('429') || msg.contains('503')) {
          _geminiCooldownUntil = DateTime.now().add(cooldownFor(msg.contains('503') ? 503 : 429, null));
        }
        if (!hasGroq && !hasOpenRouter) rethrow;
      }
    }

    if (hasGroq) {
      try {
        onProvider?.call('Groq ($groqModel)');
        lastFallbackNoticeAr = hasGemini ? trUi('⚡ تم التحويل تلقائياً إلى Groq المجاني لحين عودة حصة Gemini.') : null;
        final res = await _callOpenAiCompatible(
          endpoint: 'https://api.groq.com/openai/v1/chat/completions',
          providerName: 'Groq',
          apiKey: groqApiKey.trim(),
          model: groqModel,
          sysPrompt: sysPrompt,
          history: history,
          userText: userText,
        );
        lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
        return res;
      } catch (e) {
        if (!hasOpenRouter) rethrow;
      }
    }

    if (hasOpenRouter) {
      onProvider?.call('OpenRouter ($openRouterModel)');
      lastFallbackNoticeAr = trUi('⚡ الرد عبر OpenRouter المجاني تلقائياً.');
      final res = await _callOpenAiCompatible(
        endpoint: 'https://openrouter.ai/api/v1/chat/completions',
        providerName: 'OpenRouter',
        apiKey: openRouterApiKey.trim(),
        model: openRouterModel,
        sysPrompt: sysPrompt,
        history: history,
        userText: userText,
        extraHeaders: {'HTTP-Referer': 'https://diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset/', 'X-Title': 'DeutschMeister Ultimate'},
      );
      lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
      return res;
    }

    throw Exception(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات أولاً.'));
  }

  static String _buildGeminiRequestBody({
    required String model,
    required String systemInstruction,
    required List<ChatMessage> history,
    required String userText,
    required GeminiTutorMode mode,
    Uint8List? audioBytes,
    String audioMimeType = 'audio/mp4',
  }) {
    final contents = <Map<String, dynamic>>[];
    final maxHist = mode == GeminiTutorMode.liveCall ? 4 : 12;
    final recent = history.length > maxHist ? history.sublist(history.length - maxHist) : history;
    for (final msg in recent) {
      contents.add({
        'role': msg.role == 'user' ? 'user' : 'model',
        'parts': [
          {'text': mode == GeminiTutorMode.liveCall ? compact(msg.text, 300) : msg.text}
        ],
      });
    }
    final userParts = <Map<String, dynamic>>[];
    if (audioBytes != null && audioBytes.isNotEmpty) {
      userParts.add({
        'inline_data': {
          'mime_type': audioMimeType,
          'data': base64Encode(audioBytes),
        }
      });
    }
    userParts.add({'text': userText});
    contents.add({
      'role': 'user',
      'parts': userParts,
    });

    final genConfig = <String, dynamic>{
      'temperature': mode == GeminiTutorMode.liveCall ? 0.55 : 0.7,
      'maxOutputTokens': mode == GeminiTutorMode.liveCall ? replyBudget(userText, audioBytes != null) : 1536,
    };
    if (mode == GeminiTutorMode.liveCall) {
      if (model.contains('3.5-flash-lite') || model.contains('3.6-flash')) {
        genConfig['thinkingConfig'] = {'thinkingLevel': 'MINIMAL'};
      } else if (model.startsWith('gemini-3.') || model.startsWith('gemini-4')) {
        genConfig['thinkingConfig'] = {'thinkingLevel': 'LOW'};
      }
    }

    return jsonEncode({
      'system_instruction': {
        'parts': [
          {'text': systemInstruction}
        ]
      },
      'contents': contents,
      'generationConfig': genConfig,
      'safetySettings': [
        {'category': 'HARM_CATEGORY_HARASSMENT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_HATE_SPEECH', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_SEXUALLY_EXPLICIT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_DANGEROUS_CONTENT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
      ],
    });
  }

  /// Streams text chunks directly from Gemini (`streamGenerateContent?alt=sse`) using a persistent Keep-Alive client.
  /// Optional [audioBytes] are attached ONLY to the current turn (never stored in history) for bilingual AR+DE voice input.
  /// Falls back cleanly to single-shot [sendMessage] when only Groq/OpenRouter text keys are configured.
  static Stream<String> streamMessage({
    void Function(String)? onProvider,
    required String apiKey,
    required String model,
    required GeminiTutorMode mode,
    required String level,
    required List<ChatMessage> history,
    required String userText,
    Uint8List? audioBytes,
    String audioMimeType = 'audio/mp4',
    String? lessonContext,
    String? progressSummary,
    String providerMode = 'auto',
    String groqApiKey = '',
    String groqModel = 'openai/gpt-oss-120b',
    String openRouterApiKey = '',
    String openRouterModel = 'openrouter/free',
    String persona = 'egyptian_tutor',
    String nativeLanguage = 'ar',
  }) async* {
    if (experimentalMetrics && mode == GeminiTutorMode.liveCall) {
      inputTokens = outputTokens = firstTextMs = firstVoiceMs = null;
    }
    final sw = Stopwatch()..start();
    lastFallbackNoticeAr = null;
    final hasGemini = apiKey.trim().isNotEmpty;
    final hasGroq = groqApiKey.trim().isNotEmpty;
    final hasOpenRouter = openRouterApiKey.trim().isNotEmpty;
    final sysPrompt = _buildSystemInstruction(
      mode,
      level,
      lessonContext,
      mode == GeminiTutorMode.liveCall ? null : progressSummary,
      persona,
      nativeLanguage: nativeLanguage,
    );

    if (hasGemini && (providerMode == 'auto' || providerMode == 'gemini') && !isGeminiInCooldown) {
      onProvider?.call('Gemini ($model)');
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:streamGenerateContent?alt=sse',
      );
      final req = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..headers['x-goog-api-key'] = apiKey.trim()
        ..body = _buildGeminiRequestBody(
          model: model,
          systemInstruction: sysPrompt,
          history: history,
          userText: userText,
          mode: mode,
          audioBytes: audioBytes,
          audioMimeType: audioMimeType,
        );

      http.StreamedResponse? streamed;
      try {
        if (experimentalMetrics && mode == GeminiTutorMode.liveCall) requests++;
        streamed = await _sharedClient.send(req).timeout(const Duration(seconds: 35));
      } on SocketException {
        throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
      } on HandshakeException {
        throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
      } on http.ClientException {
        throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
      } on TimeoutException {
        throw Exception(trUi('استغرق الاتصال بـ Gemini وقتاً طويلاً (Timeout). جرّب مرة أخرى.'));
      }

      if (streamed.statusCode == 200) {
        final lineStream = streamed.stream.transform(utf8.decoder)
            .transform(const LineSplitter()).timeout(const Duration(seconds: 15));
        bool emittedAny = false;
        await for (final line in lineStream) {
          if (!line.startsWith('data:')) continue;
          final payload = line.substring(5).trim();
          if (payload.isEmpty || payload == '[DONE]') continue;
          try {
            final data = jsonDecode(payload) as Map<String, dynamic>;
            if (experimentalMetrics && mode == GeminiTutorMode.liveCall) {
              final usage = data['usageMetadata'];
              if (usage is Map) {
                inputTokens = usage['promptTokenCount'] as int? ?? inputTokens;
                outputTokens = usage['candidatesTokenCount'] as int? ?? outputTokens;
              }
            }
            final candidates = data['candidates'] as List<dynamic>?;
            if (candidates == null || candidates.isEmpty) continue;
            final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
            if (parts == null) continue;
            for (final p in parts) {
              if (p is Map && p['thought'] == true) continue;
              final chunk = (p is Map ? p['text'] : null) as String?;
              if (chunk != null && chunk.isNotEmpty) {
                if (experimentalMetrics && mode == GeminiTutorMode.liveCall) {
                  firstTextMs ??= sw.elapsedMilliseconds;
                }
                emittedAny = true;
                yield chunk;
              }
            }
          } catch (_) {}
        }
        lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;
        if (experimentalMetrics && mode == GeminiTutorMode.liveCall && inputTokens != null && outputTokens != null) {
          measured++;
          totalIn += inputTokens!;
          totalOut += outputTokens!;
        }
        if (emittedAny) return;
        throw Exception(trUi('تم استلام رد فارغ من Gemini. جرّب صياغة سؤالك بشكل مختلف.'));
      }

      // Consume error body before fallback/throw
      await streamed.stream.timeout(const Duration(seconds: 10)).drain<void>().catchError((_) {});
      if (streamed.statusCode == 429 || streamed.statusCode == 503) {
        _geminiCooldownUntil = DateTime.now().add(cooldownFor(streamed.statusCode, streamed.headers['retry-after']));
      }
      if ((audioBytes != null && audioBytes.isNotEmpty) ||
          providerMode == 'gemini' ||
          (!hasGroq && !hasOpenRouter)) {
        if (streamed.statusCode == 400 || streamed.statusCode == 403) {
          throw Exception(trUiFmt('مفتاح Gemini API غير صحيح أو غير مفعّل (كود {0}).', [streamed.statusCode]));
        } else if (streamed.statusCode == 429) {
          throw Exception(trUi('تم تجاوز الحد المجاني المؤقت لـ Gemini API (429).'));
        } else {
          throw Exception(trUiFmt('حدث خطأ في الاتصال بـ Gemini (كود {0}).', [streamed.statusCode]));
        }
      }
    }

    if (audioBytes != null && audioBytes.isNotEmpty) {
      throw Exception(trUi('الوضع الصوتي ثنائي اللغة يحتاج مفتاح Gemini مجاني في الإعدادات.'));
    }

    final fallbackReply = await sendMessage(
      onProvider: onProvider,
      apiKey: apiKey,
      model: model,
      mode: mode,
      level: level,
      history: history,
      userText: userText,
      lessonContext: lessonContext,
      progressSummary: progressSummary,
      providerMode: providerMode,
      groqApiKey: groqApiKey,
      groqModel: groqModel,
      openRouterApiKey: openRouterApiKey,
      openRouterModel: openRouterModel,
      persona: persona,
      nativeLanguage: nativeLanguage,
    );
    yield fallbackReply;
  }

  static String extractReplyText(List<dynamic> parts) {
    final buf = StringBuffer();
    for (final p in parts) {
      if (p is Map && p['thought'] == true) continue;
      final t = p is Map ? p['text'] : null;
      if (t is String && t.isNotEmpty) buf.write(t);
    }
    return buf.toString().trim();
  }

  static Future<String> _callGemini({
    required String apiKey,
    required String model,
    required String systemInstruction,
    required List<ChatMessage> history,
    required String userText,
    GeminiTutorMode mode = GeminiTutorMode.explain,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
    final body = _buildGeminiRequestBody(
      model: model,
      systemInstruction: systemInstruction,
      history: history,
      userText: userText,
      mode: mode,
    );

    final sw = Stopwatch()..start();
    late http.Response response;
    try {
      response = await _sharedClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey.trim(),
            },
            body: body,
          )
          .timeout(const Duration(seconds: 60));
    } on SocketException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on HandshakeException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on http.ClientException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on TimeoutException {
      throw Exception(trUi('استغرق الاتصال بـ Gemini وقتاً طويلاً (Timeout). جرّب مرة أخرى.'));
    }
    lastResponseSeconds = sw.elapsedMilliseconds / 1000.0;

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = data['candidates'] as List<dynamic>?;
      if (candidates != null && candidates.isNotEmpty) {
        final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
        if (parts != null && parts.isNotEmpty) {
          final text = extractReplyText(parts);
          return text.isNotEmpty ? text : trUi('لم يصل رد من Gemini.');
        }
      }
      return trUi('تم استلام رد فارغ من Gemini. جرّب صياغة سؤالك بشكل مختلف.');
    } else if (response.statusCode == 400 || response.statusCode == 403) {
      throw Exception(trUiFmt('مفتاح Gemini API غير صحيح أو غير مفعّل (كود {0}).', [response.statusCode]));
    } else if (response.statusCode == 429) {
      throw Exception(trUi('تم تجاوز الحد المجاني المؤقت لـ Gemini API (429).'));
    } else {
      throw Exception(trUiFmt('حدث خطأ في الاتصال بـ Gemini (كود {0}).', [response.statusCode]));
    }
  }

  static Future<String> _callOpenAiCompatible({
    required String endpoint,
    required String providerName,
    required String apiKey,
    required String model,
    required String sysPrompt,
    required List<ChatMessage> history,
    required String userText,
    Map<String, String> extraHeaders = const {},
  }) async {
    final uri = Uri.parse(endpoint);
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': sysPrompt},
    ];
    final recent = history.length > 10 ? history.sublist(history.length - 10) : history;
    for (final msg in recent) {
      messages.add({
        'role': msg.role == 'user' ? 'user' : 'assistant',
        'content': msg.text,
      });
    }
    messages.add({'role': 'user', 'content': userText});

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $apiKey',
      ...extraHeaders,
    };
    final body = jsonEncode({
      'model': model,
      'messages': messages,
      'temperature': 0.55,
      'max_tokens': 1400,
    });

    http.Response response;
    try {
      response = await _sharedClient.post(uri, headers: headers, body: body).timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw Exception(trUiFmt('استغرق الاتصال بـ {0} وقتاً طويلاً (Timeout). جرّب مرة أخرى.', [providerName]));
    } catch (e) {
      throw Exception(trUiFmt('تعذر الاتصال بـ {0}. تأكد من الإنترنت ({1}).', [providerName, e]));
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = data['choices'] as List<dynamic>?;
      if (choices != null && choices.isNotEmpty) {
        final content = choices[0]['message']?['content'] as String?;
        if (content != null && content.trim().isNotEmpty) return content.trim();
      }
      return trUiFmt('تم استلام رد فارغ من {0}.', [providerName]);
    } else if (response.statusCode == 401) {
      throw Exception(trUiFmt('مفتاح {0} API غير صحيح (كود 401).', [providerName]));
    } else if (response.statusCode == 429) {
      throw Exception(trUiFmt('تم تجاوز معدل الطلبات المؤقت في {0} (كود 429).', [providerName]));
    } else {
      throw Exception(trUiFmt('حدث خطأ في الاتصال بـ {0} (كود {1}).', [providerName, response.statusCode]));
    }
  }

  static Future<bool> testGroqKey(String apiKey, String model) async {
    final reply = await _callOpenAiCompatible(
      endpoint: 'https://api.groq.com/openai/v1/chat/completions',
      providerName: 'Groq',
      apiKey: apiKey.trim(),
      model: model,
      sysPrompt: 'Answer with OK only.',
      history: const [],
      userText: 'Say OK',
    );
    return reply.isNotEmpty;
  }

  static Future<bool> testOpenRouterKey(String apiKey, String model) async {
    final reply = await _callOpenAiCompatible(
      endpoint: 'https://openrouter.ai/api/v1/chat/completions',
      providerName: 'OpenRouter',
      apiKey: apiKey.trim(),
      model: model,
      sysPrompt: 'Answer with OK only.',
      history: const [],
      userText: 'Say OK',
      extraHeaders: {'HTTP-Referer': 'https://diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset/', 'X-Title': 'DeutschMeister Ultimate'},
    );
    return reply.isNotEmpty;
  }

  /// Transcribe a short local German video (<= 15 MB) using Gemini multimodal input
  /// Returns lines in format: "00:05 | German sentence | Arabic translation"
  static Future<String> transcribeVideoWithGemini({
    required String apiKey,
    required String model,
    required String videoFilePath,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception(trUi('يلزم إدخال Gemini API Key في الإعدادات لتفريغ الفيديو.'));
    }
    final file = File(videoFilePath);
    if (!await file.exists()) {
      throw Exception(trUi('ملف الفيديو غير موجود على الجهاز.'));
    }
    final fileLen = await file.length();
    if (fileLen > 15 * 1024 * 1024) {
      throw Exception(trUi('حجم الفيديو أكبر من 15 ميجابايت. استخدم فيديو أقصر أو أرفق ملف ترجمة .srt أوفلاين.'));
    }
    final bytes = await file.readAsBytes();
    final lower = videoFilePath.toLowerCase();
    final mime = lower.endsWith('.mov')
        ? 'video/quicktime'
        : lower.endsWith('.webm')
            ? 'video/webm'
            : 'video/mp4';

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
    final body = jsonEncode({
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'inline_data': {
                'mime_type': mime,
                'data': base64Encode(bytes),
              }
            },
            {
              'text': trUi('استخرج كل الجمل المنطوقة بالألمانية في هذا الفيديو مع التوقيت التقريبي والترجمة العربية المصرية السهلة. اكتب كل جملة في سطر واحد بهذا التنسيق بالضبط بدون أي مقدمات:\nMM:SS | الجملة بالألمانية | الترجمة بالعربية')
            }
          ]
        }
      ],
      'generationConfig': {'temperature': 0.2, 'maxOutputTokens': 2048},
      'safetySettings': [
        {'category': 'HARM_CATEGORY_HARASSMENT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_HATE_SPEECH', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_SEXUALLY_EXPLICIT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
        {'category': 'HARM_CATEGORY_DANGEROUS_CONTENT', 'threshold': 'BLOCK_MEDIUM_AND_ABOVE'},
      ],
    });

    late http.Response response;
    try {
      response = await _sharedClient
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey.trim(),
            },
            body: body,
          )
          .timeout(const Duration(seconds: 90));
    } on SocketException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on HandshakeException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on http.ClientException {
      throw Exception(trUi('لا يوجد اتصال بالإنترنت حالياً. تحقق من الشبكة وجرّب مرة أخرى.'));
    } on TimeoutException {
      throw Exception(trUi('استغرق الاتصال بـ Gemini وقتاً طويلاً (Timeout). جرّب مرة أخرى.'));
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = data['candidates'] as List<dynamic>?;
      if (candidates != null && candidates.isNotEmpty) {
        final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
        if (parts != null && parts.isNotEmpty) {
          return extractReplyText(parts);
        }
      }
      throw Exception(trUi('لم يتمكن Gemini من استخراج النص من هذا الفيديو.'));
    } else if (response.statusCode == 429) {
      throw Exception(trUi('تم تجاوز الحد المجاني لـ Gemini مؤقتاً (429). استخدم ملف .srt أوفلاين أو جرّب لاحقاً.'));
    } else {
      throw Exception(trUiFmt('فشل تفريغ الفيديو عبر Gemini (كود {0}).', [response.statusCode]));
    }
  }

  static Future<bool> testApiKey(String apiKey, String model) async {
    final reply = await _callGemini(
      apiKey: apiKey.trim(),
      model: model,
      systemInstruction: 'Answer with one word only.',
      history: [],
      userText: 'Say only "Hallo".',
    );
    return reply.isNotEmpty;
  }

}
