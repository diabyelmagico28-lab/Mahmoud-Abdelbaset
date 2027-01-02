import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/curriculum_models.dart';
import '../services/gemini_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/app_snack.dart';
import '../widgets/dm_chat_ui.dart';
import '../services/app_strings.dart';
import 'settings_screen.dart';

/// Carries rich screen/lesson context when opening GeminiTutorScreen on top of the current screen.
class GeminiContextRequest {
  final String sourceBadge;
  final String fullContext;
  final String? levelOverride;
  final String? initialPrompt;
  final bool autoSend;
  final GeminiTutorMode initialMode;
  final List<String> suggestedPrompts;

  const GeminiContextRequest({
    required this.sourceBadge,
    required this.fullContext,
    this.levelOverride,
    this.initialPrompt,
    this.autoSend = false,
    this.initialMode = GeminiTutorMode.explain,
    this.suggestedPrompts = const [],
  });
}

class GeminiTutorScreen extends StatefulWidget {
  final AppState appState;
  final VoidCallback onOpenSettings;
  final GeminiContextRequest? contextualRequest;

  const GeminiTutorScreen({
    super.key,
    required this.appState,
    required this.onOpenSettings,
    this.contextualRequest,
  });

  /// Opens GeminiTutorScreen pushed onto the current Navigator stack so Back returns to the exact caller screen.
  static Future<void> openContextual(
    BuildContext context, {
    required AppState appState,
    required GeminiContextRequest request,
    VoidCallback? onOpenSettings,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GeminiTutorScreen(
          appState: appState,
          contextualRequest: request,
          onOpenSettings: onOpenSettings ??
              () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => SettingsScreen(appState: appState)),
                  ),
        ),
      ),
    );
  }

  @override
  State<GeminiTutorScreen> createState() => _GeminiTutorScreenState();
}

class _GeminiTutorScreenState extends State<GeminiTutorScreen> {
  static const _kChatHistory = 'dm_gemini_chat_history';
  static const List<String> _availableModels = [
    'gemini-3.8-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash-lite',
    'gemini-4-hydrogen',
    'gemini-4-neon',
  ];

  GeminiTutorMode _mode = GeminiTutorMode.explain;
  final List<ChatMessage> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<String>? _activeStream;
  bool _isSending = false;
  bool _isListeningVoice = false;
  bool _autoSpeak = false;
  bool _showScrollDown = false;
  String? _activeSourceBadge;
  String? _activeLessonContext;
  String? _activeLevelOverride;
  List<String> _contextPrompts = const [];

  bool get _isContextual => widget.contextualRequest != null;
  String get _effectiveLevel => _activeLevelOverride ?? widget.appState.activeLevel;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
    final req = widget.contextualRequest;
    if (req != null) {
      _mode = req.initialMode;
      _activeSourceBadge = req.sourceBadge;
      _activeLessonContext = req.fullContext;
      _activeLevelOverride = req.levelOverride;
      _contextPrompts = req.suggestedPrompts;
      final initPrompt = req.initialPrompt?.trim() ?? '';
      if (initPrompt.isNotEmpty) {
        if (req.autoSend) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _sendText(initPrompt);
          });
        } else {
          _controller.text = initPrompt;
        }
      }
    } else {
      widget.appState.addListener(_onAppStateChanged);
      _loadChatHistory().then((_) {
        if (mounted) _consumePendingContext();
      });
    }
  }

  Completer<void>? _pendingCompleter;

  void _finishPendingStream() {
    final c = _pendingCompleter;
    _pendingCompleter = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  void dispose() {
    _finishPendingStream();
    _activeStream?.cancel();
    _scrollController.removeListener(_onScrollChanged);
    if (!_isContextual) {
      widget.appState.removeListener(_onAppStateChanged);
    }
    SpeechService().stopListening();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final distFromBottom = _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = distFromBottom > 120;
    if (shouldShow != _showScrollDown && mounted) {
      setState(() => _showScrollDown = shouldShow);
    }
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (animated) {
        _scrollController.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  bool get _isNearBottom {
    if (!_scrollController.hasClients) return true;
    return (_scrollController.position.maxScrollExtent - _scrollController.offset) < 160;
  }

  Future<void> _loadChatHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kChatHistory);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        if (!mounted) return;
        setState(() {
          if (_messages.isEmpty) {
            for (final item in list) {
              final m = item as Map<String, dynamic>;
              _messages.add(ChatMessage(
                role: m['role'] as String,
                text: m['text'] as String,
                timestamp: DateTime.tryParse((m['ts'] as String?) ?? '') ?? DateTime.now(),
              ));
            }
          }
        });
        _scrollToBottom(animated: false);
      }
    } catch (_) {}
  }

  Future<void> _saveChatHistory() async {
    if (_isContextual) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final toSave = _messages.length > 30 ? _messages.sublist(_messages.length - 30) : _messages;
      final encoded = jsonEncode(
        toSave.map((m) => {'role': m.role, 'text': m.text, 'ts': m.timestamp.toIso8601String()}).toList(),
      );
      await prefs.setString(_kChatHistory, encoded);
    } catch (_) {}
  }

  Future<void> _clearChatHistory() async {
    _finishPendingStream();
    await _activeStream?.cancel();
    _activeStream = null;
    if (!mounted) return;
    setState(() {
      _isSending = false;
      _messages.clear();
      if (!_isContextual) {
        _activeSourceBadge = null;
        _activeLessonContext = null;
        _contextPrompts = const [];
      }
    });
    if (!_isContextual) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kChatHistory);
    }
  }

  void _onAppStateChanged() {
    if (widget.appState.pendingGeminiPrompt != null) _consumePendingContext();
  }

  void _consumePendingContext() {
    final prompt = widget.appState.pendingGeminiPrompt;
    final ctx = widget.appState.pendingGeminiContext;
    if (prompt != null) {
      setState(() {
        _activeSourceBadge = ctx;
        _activeLessonContext = ctx;
        _mode = GeminiTutorMode.explain;
      });
      widget.appState.clearPendingGemini();
      _sendText(prompt);
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_isListeningVoice) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _isListeningVoice = false);
      return;
    }
    final ok = await SpeechService().init();
    if (!ok || !mounted) return;
    setState(() => _isListeningVoice = true);
    await SpeechService().startListening(
      onResult: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _controller.text = text;
          if (isFinal) _isListeningVoice = false;
        });
      },
    );
  }

  Future<void> _sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isSending) return;
    if (!widget.appState.hasAnyAiKey) {
      showAutoSnack(
        context,
        trUi('أضف مفتاح Gemini API المجاني من الإعدادات أولاً.'),
        actionLabel: trUi('الإعدادات'),
        onAction: widget.onOpenSettings,
        seconds: 3,
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    await _activeStream?.cancel();

    final historySnapshot = List<ChatMessage>.from(_messages);
    final replyIdx = _messages.length + 1;
    final buf = StringBuffer();

    setState(() {
      _messages.add(ChatMessage(role: 'user', text: trimmed, timestamp: DateTime.now()));
      _messages.add(ChatMessage(role: 'model', text: '', timestamp: DateTime.now()));
      _isSending = true;
      _controller.clear();
    });
    _saveChatHistory();
    _scrollToBottom();

    final completer = Completer<void>();
    _pendingCompleter = completer;
    _activeStream = widget.appState
        .streamAi(
          mode: _mode,
          levelOverride: _effectiveLevel,
          history: historySnapshot,
          userText: trimmed,
          lessonContext: _activeLessonContext,
        )
        .listen(
          (chunk) {
            if (!mounted || replyIdx >= _messages.length) return;
            final stickBottom = _isNearBottom;
            buf.write(chunk);
            setState(() {
              _messages[replyIdx] = ChatMessage(
                role: 'model',
                text: buf.toString(),
                timestamp: _messages[replyIdx].timestamp,
              );
            });
            if (stickBottom) _scrollToBottom(animated: false);
          },
          onError: (e) {
            if (!completer.isCompleted) completer.completeError(e);
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );

    try {
      await completer.future;
      if (!mounted) return;
      final finalReply = buf.toString().trim();
      if (finalReply.isNotEmpty) {
        _saveChatHistory();
        widget.appState.addXp(5);
        if (_autoSpeak) {
          final deOnly = GeminiService.extractGermanOnly(finalReply, nativeLanguage: widget.appState.nativeLanguage);
          if (deOnly.isNotEmpty) TtsService().speak(deOnly);
        }
      }
    } catch (e) {
      if (!mounted || replyIdx >= _messages.length) return;
      final errText = buf.toString().trim().isNotEmpty
          ? '${buf.toString().trim()}\n\n⚠️ ${e.toString().replaceFirst('Exception: ', '')}'
          : '⚠️ ${e.toString().replaceFirst('Exception: ', '')}';
      setState(() {
        _messages[replyIdx] = ChatMessage(
          role: 'model',
          text: errText,
          timestamp: _messages[replyIdx].timestamp,
        );
      });
      _saveChatHistory();
    } finally {
      if (identical(_pendingCompleter, completer)) _pendingCompleter = null;
      _activeStream = null;
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  List<String> get _quickPrompts {
    switch (_mode) {
      case GeminiTutorMode.explain:
        return [
          trUi('حلّل تقدمي الحالي وقولي أذاكر إيه النهارده بالظبط؟'),
          trUi('درّبني على نقط ضعفي الموجودة في بنك أخطائي'),
          trUi('اشرح لي الفرق بين kennen و wissen بأمثلة'),
        ];
      case GeminiTutorMode.roleplay:
        return [
          trUiFmt('ابدأ معي محادثة في مطعم ألماني (مستوى {0})', [_effectiveLevel]),
          trUi('ابدأ معي محادثة عند الطبيب'),
          trUi('ابدأ معي مقابلة عمل قصيرة بالألمانية'),
        ];
      case GeminiTutorMode.writing:
        return [
          trUi('صحح لي: Ich gehe morgen in die Arbeit weil ich habe viel Termin.'),
          trUi('صحح لي: Gestern ich habe ein Buch gelesen und es war sehr gut.'),
        ];
      case GeminiTutorMode.quiz:
        return [
          trUiFmt('اعمل لي اختبار قصير على نقط ضعفي ومستواي {0}', [_effectiveLevel]),
          trUiFmt('اعمل لي 3 أسئلة قواعد لمستوى {0}', [_effectiveLevel]),
        ];
      case GeminiTutorMode.liveCall:
        return const [];
    }
  }

  String _shortModelLabel(String id) {
    return switch (id) {
      'gemini-3.8-flash' => '3.8',
      'gemini-3.6-flash' => '3.6',
      'gemini-3.5-flash-lite' => '3.5 Lite',
      'gemini-4-hydrogen' => '4 Hydrogen',
      'gemini-4-neon' => '4 Neon',
      _ => id.replaceFirst('gemini-', ''),
    };
  }

  Widget _floatingCircleBtn({
    required IconData icon,
    required VoidCallback onTap,
    required bool isDark,
    String? tooltip,
    Color? iconColor,
  }) {
    final bg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF3F4F6);
    final border = isDark ? Colors.white10 : Colors.black.withOpacity(0.06);
    final fg = iconColor ?? (isDark ? Colors.white : const Color(0xFF111827));
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: bg,
        shape: CircleBorder(side: BorderSide(color: border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 38, height: 38, child: Icon(icon, size: 19, color: fg)),
        ),
      ),
    );
  }

  Widget _floatingPill({
    required Widget child,
    required bool isDark,
  }) {
    final bg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF3F4F6);
    final border = isDark ? Colors.white10 : Colors.black.withOpacity(0.06);
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }

  void _saveReplyToSrs(String replyText) {
    final deOnly = GeminiService.extractGermanOnly(replyText, nativeLanguage: widget.appState.nativeLanguage);
    final toSave = deOnly.isNotEmpty ? deOnly : replyText.trim();
    widget.appState.addSentenceToSrs(toSave, replyText.trim(), level: _effectiveLevel);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(duration: const Duration(seconds: 2), content: Text(trUi('⭐ تم حفظ الجملة في «جُمَلي المحفوظة» للمراجعة!'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = widget.appState.hasAnyAiKey;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chatBg = isDark ? Colors.black : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF111827);
    final currentModel = _availableModels.contains(widget.appState.geminiModel)
        ? widget.appState.geminiModel
        : 'gemini-3.8-flash';

    return Scaffold(
      backgroundColor: chatBg,
      appBar: AppBar(
        backgroundColor: chatBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 56,
        automaticallyImplyLeading: false,
        titleSpacing: 12,
        title: _isContextual
            ? Row(
                children: [
                  _floatingCircleBtn(
                    icon: Icons.arrow_back_ios_new_rounded,
                    isDark: isDark,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _activeSourceBadge ?? trUi('مساعد Gemini'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: fg),
                    ),
                  ),
                  if (_messages.isNotEmpty)
                    _floatingCircleBtn(
                      icon: Icons.delete_outline_rounded,
                      tooltip: trUi('مسح المحادثة المحفوظة'),
                      isDark: isDark,
                      onTap: _clearChatHistory,
                    ),
                ],
              )
            : Row(
                children: [
                  // Model Switcher Pill
                  PopupMenuButton<String>(
                    initialValue: currentModel,
                    onSelected: (m) => widget.appState.setGeminiModel(m),
                    itemBuilder: (_) => _availableModels
                        .map((m) => PopupMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13.5))))
                        .toList(),
                    child: _floatingPill(
                      isDark: isDark,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _shortModelLabel(currentModel),
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: fg.withOpacity(0.7)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Level Switcher Pill
                  PopupMenuButton<String>(
                    tooltip: trUi('تبديل المستوى السريع'),
                    initialValue: _effectiveLevel,
                    onSelected: (lvl) => widget.appState.setActiveLevel(lvl),
                    itemBuilder: (_) => ['A1', 'A2', 'B1', 'B2', 'C1', 'C2']
                        .map((l) => PopupMenuItem(value: l, child: Text(trUiFmt('مستوى {0}', [l]))))
                        .toList(),
                    child: _floatingPill(
                      isDark: isDark,
                      child: Text(
                        _effectiveLevel,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Mode Switcher Pill
                  PopupMenuButton<GeminiTutorMode>(
                    initialValue: _mode,
                    onSelected: (m) => setState(() => _mode = m),
                    itemBuilder: (_) => GeminiTutorMode.values
                        .where((m) => m != GeminiTutorMode.liveCall)
                        .map((m) => PopupMenuItem(value: m, child: Text(GeminiService.modeTitleAr(m))))
                        .toList(),
                    child: _floatingPill(
                      isDark: isDark,
                      child: Icon(Icons.tune_rounded, size: 17, color: fg),
                    ),
                  ),
                  const Spacer(),
                  // Overflow Actions Pill (Persona / Auto-Speak / Clear)
                  PopupMenuButton<String>(
                    onSelected: (val) {
                      if (val == 'speak') {
                        setState(() => _autoSpeak = !_autoSpeak);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            duration: const Duration(seconds: 2),
                            content: Text(_autoSpeak ? trUi('🔊 تم تفعيل النطق التلقائي لردود Gemini') : trUi('🔇 تم إيقاف النطق التلقائي')),
                          ),
                        );
                      } else if (val == 'persona') {
                        const personas = ['egyptian_tutor', 'german_friend', 'dm_examiner'];
                        final next = personas[(personas.indexOf(widget.appState.aiPersona) + 1) % personas.length];
                        widget.appState.setAiPersona(next);
                      } else if (val == 'clear') {
                        _clearChatHistory();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'persona',
                        child: Text(GeminiService.personaTitleAr(widget.appState.aiPersona)),
                      ),
                      PopupMenuItem(
                        value: 'speak',
                        child: Row(
                          children: [
                            Icon(_autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_outlined, size: 18),
                            const SizedBox(width: 8),
                            Text(_autoSpeak ? trUi('إيقاف النطق التلقائي') : trUi('تفعيل النطق التلقائي للردود')),
                          ],
                        ),
                      ),
                      if (_messages.isNotEmpty)
                        PopupMenuItem(
                          value: 'clear',
                          child: Row(
                            children: [
                              const Icon(Icons.delete_outline_rounded, size: 18),
                              const SizedBox(width: 8),
                              Text(trUi('مسح المحادثة المحفوظة')),
                            ],
                          ),
                        ),
                    ],
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF3F4F6),
                        shape: BoxShape.circle,
                        border: Border.all(color: isDark ? Colors.white10 : Colors.black.withOpacity(0.06)),
                      ),
                      child: Icon(Icons.more_horiz_rounded, size: 20, color: fg),
                    ),
                  ),
                ],
              ),
      ),
      body: Column(
        children: [
          if (!hasKey)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.amber.shade700.withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.key_rounded, color: Colors.amber),
                  const SizedBox(width: 10),
                  Expanded(child: Text(trUi('احصل على مفتاح Gemini المجاني بحسابك في جوجل والصقه مرة واحدة.'), style: const TextStyle(fontSize: 12.5))),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
                        child: Text(trUi('اجلب مفتاحك'), style: const TextStyle(fontSize: 12)),
                      ),
                      TextButton(onPressed: widget.onOpenSettings, child: Text(trUi('لصق المفتاح'), style: const TextStyle(fontSize: 12))),
                    ],
                  ),
                ],
              ),
            ),

          Expanded(
            child: Stack(
              children: [
                _messages.isEmpty
                    ? ListView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                        children: [
                          const SizedBox(height: 24),
                          Text(
                            trUiFmt('مساعدك الشخصي بالألمانية ({0})', [_effectiveLevel]),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: fg),
                          ),
                          const SizedBox(height: 20),
                          if (_contextPrompts.isNotEmpty)
                            ..._contextPrompts.map((p) => _promptPill(p, isDark, () => _sendText(p))),
                          if (!_isContextual)
                            ..._quickPrompts.map((p) => _promptPill(p, isDark, () => _sendText(p))),
                        ],
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final streamingThis = _isSending && index == _messages.length - 1 && msg.role != 'user';
                          if (streamingThis && msg.text.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                children: [
                                  const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)),
                                  const SizedBox(width: 10),
                                  Text(
                                    trUi('Gemini يكتب الرد...'),
                                    style: TextStyle(fontSize: 14, color: isDark ? Colors.white54 : Colors.black45),
                                  ),
                                ],
                              ),
                            );
                          }
                          return DmChatMessageView(
                            text: msg.text,
                            isUser: msg.role == 'user',
                            isStreaming: streamingThis,
                            nativeLanguage: widget.appState.nativeLanguage,
                            onSaveToSrs: msg.role != 'user' ? () => _saveReplyToSrs(msg.text) : null,
                          );
                        },
                      ),

                if (_showScrollDown && _messages.isNotEmpty)
                  Positioned(
                    bottom: 10,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Material(
                        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                        elevation: 4,
                        shape: CircleBorder(
                          side: BorderSide(color: isDark ? Colors.white12 : Colors.black12),
                        ),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _scrollToBottom(),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Icon(Icons.arrow_downward_rounded, size: 18, color: fg),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          DmChatComposer(
            controller: _controller,
            hintText: _isListeningVoice ? trUi('جاري الاستماع بالألمانية...') : trUi('أرسل رسالة'),
            isSending: _isSending,
            isListening: _isListeningVoice,
            onToggleVoice: _toggleVoiceInput,
            onLeadingPlus: _messages.isNotEmpty ? _clearChatHistory : null,
            onSend: () => _sendText(_controller.text),
          ),
        ],
      ),
    );
  }

  Widget _promptPill(String label, bool isDark, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF7F7F8),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? Colors.white10 : Colors.black.withOpacity(0.05)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              color: isDark ? const Color(0xFFE5E7EB) : const Color(0xFF1F2937),
            ),
          ),
        ),
      ),
    );
  }
}
