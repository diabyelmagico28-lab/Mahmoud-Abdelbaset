import '../services/call_practice.dart';
import '../widgets/call_review.dart';
import '../services/ad_service.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/curriculum_models.dart';
import '../services/gemini_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/app_snack.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';

class PhoneCallSimScreen extends StatefulWidget {
  final AppState appState;

  const PhoneCallSimScreen({super.key, required this.appState});

  @override
  State<PhoneCallSimScreen> createState() => _PhoneCallSimScreenState();
}

class _PhoneCallSimScreenState extends State<PhoneCallSimScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const List<Map<String, dynamic>> _scenarios = [
    {
      'title': 'عيادة الطبيب (Arzttermin)',
      'caller': 'Praxis Dr. Weber',
      'level': 'A2',
      'goal': 'احجز موعداً واذكر أعراضك',
      'color': 0xFF0E9F6E,
      'icon': 'medical',
      'opening': 'Praxis Doktor Weber, guten Tag! Wie kann ich Ihnen helfen?',
      'hints': [
        'Ich möchte bitte einen Termin vereinbaren.',
        'Ich habe seit gestern Fieber und Halsschmerzen.',
        'Haben Sie morgen Vormittag noch etwas frei?',
      ],
    },
    {
      'title': 'صاحب الشقة (Wohnung)',
      'caller': 'Herr Schmidt — Vermieter',
      'level': 'B1',
      'goal': 'استفسر عن الإيجار وموعد المعاينة',
      'color': 0xFF2563EB,
      'icon': 'home',
      'opening': 'Schmidt am Apparat, hallo! Rufen Sie wegen der Wohnung an?',
      'hints': [
        'Ja, ist die Zwei-Zimmer-Wohnung noch frei?',
        'Wie hoch ist die Warmmiete inklusive Nebenkosten?',
        'Wann könnte ich die Wohnung besichtigen?',
      ],
    },
    {
      'title': 'مكتب العمل (Jobcenter)',
      'caller': 'Agentur für Arbeit',
      'level': 'B1',
      'goal': 'استعلم عن موعدك والأوراق المطلوبة',
      'color': 0xFF7C3AED,
      'icon': 'work',
      'opening': 'Agentur für Arbeit, guten Morgen! Worum geht es heute?',
      'hints': [
        'Ich habe eine Frage zu meinem Termin nächste Woche.',
        'Welche Unterlagen muss ich bitte mitbringen?',
        'Können wir den Termin auf Donnerstag verschieben?',
      ],
    },
    {
      'title': 'شركة الإنترنت (Telekom)',
      'caller': 'Kundenservice Internet',
      'level': 'B1',
      'goal': 'بلّغ عن انقطاع الإنترنت واطلب فني',
      'color': 0xFFDB2777,
      'icon': 'wifi',
      'opening': 'Willkommen beim Kundenservice. Haben Sie ein Problem mit Ihrem Internetanschluss?',
      'hints': [
        'Mein WLAN funktioniert seit heute Morgen nicht mehr.',
        'Ich habe den Router schon neu gestartet.',
        'Wann kann ein Techniker vorbeikommen?',
      ],
    },
    {
      'title': 'حجز مطعم (Restaurant)',
      'caller': 'Gasthaus Zum Löwen',
      'level': 'A1',
      'goal': 'احجز طاولة لشخصين مساءً',
      'color': 0xFFD97706,
      'icon': 'restaurant',
      'opening': 'Gasthaus Zum Löwen, guten Abend! Möchten Sie einen Tisch reservieren?',
      'hints': [
        'Ja, ich möchte einen Tisch für zwei Personen reservieren.',
        'Für heute Abend um neunzehn Uhr, bitte.',
        'Haben Sie auch vegetarische Gerichte?',
      ],
    },
    {
      'title': 'مكالمة عمل (Vorstellungsgespräch)',
      'caller': 'Personalabteilung GmbH',
      'level': 'B2',
      'goal': 'قدّم نفسك وحدد موعد المقابلة',
      'color': 0xFF0891B2,
      'icon': 'business',
      'opening': 'Guten Tag! Hier spricht Frau Müller von der Personalabteilung. Haben Sie kurz Zeit?',
      'hints': [
        'Ja, selbstverständlich! Vielen Dank für Ihren Anruf.',
        'Ich freue mich sehr über Ihr Interesse an meiner Bewerbung.',
        'Am Dienstag um zehn Uhr passt es mir sehr gut.',
      ],
    },
{"title": "مكتب الأجانب", "caller": "Ausländerbehörde", "level": "B1", "goal": "استفسر عن تجديد الإقامة والمستندات", "color": 4279156590, "icon": "work", "opening": "Ausländerbehörde, guten Tag. Worum geht es?", "hints": ["Ich möchte meinen Aufenthaltstitel verlängern.", "Welche Nachweise brauche ich?", "Ist noch ein Termin frei?"]},
{"title": "فتح حساب بنكي", "caller": "Bankberatung", "level": "A2", "goal": "اسأل عن الرسوم وموعد فتح الحساب", "color": 4279156590, "icon": "work", "opening": "Guten Tag, Sie sprechen mit der Kundenberatung.", "hints": ["Ich möchte ein Girokonto eröffnen.", "Was kostet das Konto im Monat?", "Kann ich morgen vorbeikommen?"]},
{"title": "مقابلة تدريب مهني", "caller": "Ausbildungsbetrieb", "level": "B1", "goal": "اشرح دافعك واسأل عن التدريب", "color": 4279156590, "icon": "work", "opening": "Warum möchten Sie Ihre Ausbildung bei uns machen?", "hints": ["Ich arbeite gern im Team.", "Ich habe bereits ein Praktikum gemacht.", "Wie läuft die Einarbeitung ab?"]},
{"title": "خلاف في الشغل", "caller": "Teamleitung", "level": "B2", "goal": "تفاوض على موعد تسليم بديل", "color": 4279156590, "icon": "work", "opening": "Der Bericht ist heute fällig. Warum ist er noch nicht fertig?", "hints": ["Uns fehlen noch die letzten Zahlen.", "Ich schlage vor, dass wir die Frist verschieben.", "Könnten wir uns auf Freitag einigen?"]},
    {"title": "في الصيدلية", "caller": "Apotheke am Markt", "level": "A1", "goal": "اسأل عن سعر ميزان الحرارة", "color": 4279203438, "icon": "medical", "opening": "Guten Tag! Was brauchen Sie?", "hints": ["Ich brauche ein Fieberthermometer.", "Wie viel kostet es?", "Kann ich es heute abholen?"]},
    {"title": "تغيير تذكرة القطار", "caller": "Reisezentrum", "level": "A2", "goal": "غيّر موعد السفر واسأل عن التكلفة", "color": 4279203438, "icon": "business", "opening": "Reisezentrum, guten Tag! Wohin möchten Sie fahren?", "hints": ["Ich möchte morgen nach Köln fahren.", "Kann ich meine Fahrkarte umbuchen?", "Wie viel kostet die Änderung?"]},
    {"title": "إصلاح التدفئة", "caller": "Hausverwaltung", "level": "B1", "goal": "اشرح العطل واتفق على موعد للإصلاح", "color": 4279203438, "icon": "home", "opening": "Hausverwaltung Berger, guten Tag. Was funktioniert nicht?", "hints": ["Die Heizung bleibt seit gestern kalt.", "Könnte jemand heute vorbeikommen?", "Ab vier Uhr bin ich zu Hause."]},
    {"title": "شكوى بشأن طلب تالف", "caller": "Reklamationsservice", "level": "B2", "goal": "تفاوض على استرداد المبلغ بدل الاستبدال", "color": 4279203438, "icon": "work", "opening": "Wir könnten Ihnen Ersatz schicken. Wäre das für Sie akzeptabel?", "hints": ["Leider ist auch die zweite Lieferung beschädigt.", "Ich würde eine Rückerstattung vorziehen.", "Bis wann können Sie mir das schriftlich bestätigen?"]},
    {'title':'Anhörung im Stadtrat','caller':'Verkehrsausschuss','level':'C1','goal':'Wägen Sie Lärmschutz und Erreichbarkeit ab.','icon':'work','color':0xFF036B70,'opening':'Worauf stützt sich Ihre Vermutung, dass der Verkehr ausweichen wird?','hints':['Die Messreihe legt das nahe.','Die Stichprobe ist allerdings klein.','Wir sollten die Nebenstraßen einbeziehen.']},
    {'title':'Fachgespräch','caller':'Redaktion','level':'C1','goal':'Begründen Sie eine Korrektur der Schlagzeile.','icon':'work','color':0xFF036B70,'opening':'Warum halten Sie unsere Überschrift für missverständlich?','hints':['Die Bedingung fehlt.','Eine Zusage steht noch aus.','Ich schlage eine präzisere Formulierung vor.']},
    {'title':'Literaturgespräch','caller':'Kulturfunk','level':'C2','goal':'Entkräften Sie einen Einwand gegen Ihre Lesart.','icon':'work','color':0xFF673AB7,'opening':'Unterstellen Sie der Autorin mit Ihrer Deutung nicht eine Absicht, die sich kaum belegen lässt?','hints':['Ich beziehe mich auf die Wirkung.','Die Wortwahl lässt beide Lesarten zu.','Eine Absicht folgt daraus keineswegs.']},
    {'title':'Streitgespräch','caller':'Ethikrat','level':'C2','goal':'Präzisieren Sie die Grenzen einer Ausnahmeregel.','icon':'work','color':0xFF673AB7,'opening':'Höhlt Ihre Ausnahme die Regel nicht gerade dort aus, wo sie am nötigsten wäre?','hints':['Der Einwand wäre berechtigt, sofern die Kontrolle entfiele.','Wir verlangen eine schriftliche Begründung.','Den Grenzfall sollten wir gesondert würdigen.']},
  ];

  static const String _kDeviceConsentPref = 'dm_call_device_consent_v1';
  static const int _silenceAutoSendMs = 1000;
  int _callGeneration = 0;
  int? _activeIdx;
  bool _hideTranscript = true;
  bool _showHints = false;
  bool _handsFree = true;
  bool _pausedByLifecycle = false;
  bool _slowMode = false;
  String? _filter;
  bool _starting = false;
  double get _rate => CallPractice.rate(_scenarios[_activeIdx!]['level'] as String, slow: _slowMode);
  bool _listening = false;
  bool _thinking = false;
  bool _speaking = false;
  int _callSecs = 0;
  int _emptyRestartCount = 0;
  String _liveSpoken = '';

  Timer? _timer;
  Timer? _speechEndTimer;
  StreamSubscription<String>? _streamSub;
  Completer<void>? _streamDone;

  void _cancelActiveStream() {
    _streamSub?.cancel();
    _streamSub = null;
    final done = _streamDone;
    _streamDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }
  late final AnimationController _pulseCtrl;
  final List<ChatMessage> _msgs = [];
  final ScrollController _scrollCtrl = ScrollController();
  final Map<int, GlobalKey> _msgKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _callGeneration++;
    _cancelActiveStream();
    _timer?.cancel();
    _speechEndTimer?.cancel();
    _pulseCtrl.dispose();
    _scrollCtrl.dispose();
    SpeechService().stopListening();
    TtsService().stop();
    super.dispose();
  }

  IconData _iconFor(String key) {
    switch (key) {
      case 'medical':
        return Icons.local_hospital_rounded;
      case 'home':
        return Icons.home_work_rounded;
      case 'work':
        return Icons.badge_rounded;
      case 'wifi':
        return Icons.wifi_rounded;
      case 'restaurant':
        return Icons.restaurant_rounded;
      default:
        return Icons.business_center_rounded;
    }
  }

  void _scrollToMessageStart(int idx) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final k = _msgKeys[idx];
      if (k?.currentContext != null) {
        Scrollable.ensureVisible(k!.currentContext!, alignment: 0.08, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
      } else if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(_scrollCtrl.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_activeIdx != null) {
        _pausedByLifecycle = true;
        _callGeneration++;
        _cancelActiveStream();
        _speechEndTimer?.cancel();
        if (mounted) {
          setState(() {
            _listening = false;
            _thinking = false;
            _speaking = false;
          });
        }
        SpeechService().stopListening();
        TtsService().stop();
      }
    } else if (state == AppLifecycleState.resumed && _pausedByLifecycle) {
      _pausedByLifecycle = false;
      if (mounted && _activeIdx != null && _handsFree && !_thinking && !_speaking) {
        Future.delayed(const Duration(milliseconds: 250), () {
          if (mounted && _activeIdx != null && _handsFree && !_thinking && !_speaking && !_listening) {
            _startMic();
          }
        });
      }
    }
  }

  Future<void> _startCall(int idx) async {
    if (_starting || _activeIdx != null) return;
    _starting = true;
    try {
      await _requestCall(idx);
    } finally {
      _starting = false;
    }
  }

  Future<void> _requestCall(int idx) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    var allow = prefs.getBool(_kDeviceConsentPref) ?? false;
    if (!allow) {
      if (!mounted) return;
      final res = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(trUi('خصوصية المكالمة')),
        content:Text(trUi('وضع الجهاز يحوّل الكلام لنص وقد يستخدم خدمة النظام الإنترنت. يرسل التطبيق النص وسياق الدرس ونقطة ضعف للمزوّد المختار أو البديل في الوضع التلقائي.')),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(trUi('إلغاء'))),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(trUi('التعرف بالجهاز'))),
        ]));
      if (!mounted || res != true) return;
      allow = true;
      await prefs.setBool(_kDeviceConsentPref, true);
    }
    if (!mounted) return;
    _timer?.cancel();
    HapticFeedback.mediumImpact();
    final sc = _scenarios[idx];
    final opening = sc['opening'] as String;
    final gen = ++_callGeneration;
    setState(() {
      _activeIdx = idx;
      _slowMode = false;
      _pausedByLifecycle = false;
      _callSecs = 0;
      _emptyRestartCount = 0;
      _liveSpoken = '';
      _showHints = false;
      _speaking = true;
      _thinking = false;
      _listening = false;
      _msgs.clear();
      _msgKeys.clear();
      _msgs.add(ChatMessage(role: 'model', text: opening, timestamp: DateTime.now()));
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _callSecs++);
    });

    await TtsService().speak(
      opening,
      playbackRate: _rate,
      forceDeviceVoice: true,
      awaitCompletion: true,
    );
    if (!mounted || _activeIdx != idx || gen != _callGeneration) return;
    setState(() => _speaking = false);
    if (_handsFree && !_pausedByLifecycle) {
      await Future.delayed(const Duration(milliseconds: 250));
      if (mounted && _activeIdx == idx && gen == _callGeneration && _handsFree && !_pausedByLifecycle && !_thinking && !_speaking) {
        await _startMic();
      }
    }
  }

  void _endCall() {
    final idx = _activeIdx;
    if (idx == null) return;
    _callGeneration++;
    _cancelActiveStream();
    _pausedByLifecycle = false;
    _emptyRestartCount = 0;
    final learner = _msgs.where((m) => m.role == 'user').map((m)=>m.text).toList();
    callReview(context, widget.appState, _callSecs, learner.length,
      _msgs.where((m)=>m.role == 'model').map((m)=>m.text).toList(), learner,
      practice: (_scenarios[idx]['hints'] as List).cast<String>(),
      level:_scenarios[idx]['level'] as String, goal: trUi(_scenarios[idx]['goal'] as String));
    HapticFeedback.mediumImpact();
    _timer?.cancel();
    _speechEndTimer?.cancel();
    SpeechService().stopListening();
    TtsService().stop();
    if (_msgs.length >= 3) widget.appState.addXp(40, addMinutes: 3);
    setState(() {
      _activeIdx = null;
      _listening = false;
      _thinking = false;
      _speaking = false;
      _liveSpoken = '';
    });
  }

  Future<void> _sendReply(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || _activeIdx == null || _thinking) return;
    if (!widget.appState.hasAnyAiKey) {
      showAutoSnack(context, trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات.'), seconds: 3);
      return;
    }
    _speechEndTimer?.cancel();
    await SpeechService().stopListening();
    if (!mounted) return;
    HapticFeedback.lightImpact();

    final generation = _callGeneration;
    final sc = _scenarios[_activeIdx!];
    setState(() {
      _msgs.add(ChatMessage(role: 'user', text: clean, timestamp: DateTime.now()));
      _liveSpoken = '';
      _listening = false;
      _thinking = true;
      _showHints = false;
    });
    _scrollToMessageStart(_msgs.length - 1);

    try {
      _cancelActiveStream();
      final buf = StringBuffer();
      final done = Completer<void>();
      _streamDone = done;
      _streamSub = widget.appState
          .streamAi(
            mode: GeminiTutorMode.liveCall,
            levelOverride: sc['level'] as String,
            lessonContext:
                'Realistisches deutsches Telefonat (${sc['title']} — Gesprächspartner: ${sc['caller']}). Ziel: ${trUi(sc['goal'] as String)}. ${CallPractice.instruction(sc['level'] as String, _msgs.where((m) => m.role == 'user').length)} Bleib konsequent in deiner Rolle am Telefon. Reagiere direkt auf den Anrufer mit 1 bis 2 natürlichen deutschen Sätzen.',
            history: _msgs.length > 1 ? _msgs.sublist(0, _msgs.length - 1) : const [],
            userText: clean,
          )
          .listen(
            (chunk) {
              if (!mounted || _activeIdx == null || generation != _callGeneration) return;
              buf.write(chunk);
            },
            onError: (e) {
              if (!done.isCompleted) done.completeError(e);
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      await done.future;
      if (identical(_streamDone, done)) {
        _streamDone = null;
        _streamSub = null;
      }
      final reply = buf.toString().trim();
      if (reply.isEmpty || !mounted || _activeIdx == null || generation != _callGeneration) {
        if (mounted && _thinking && generation == _callGeneration) {
          setState(() => _thinking = false);
        }
        return;
      }
      setState(() {
        _msgs.add(ChatMessage(role: 'model', text: reply, timestamp: DateTime.now()));
        _thinking = false;
        _speaking = true;
      });
      _scrollToMessageStart(_msgs.length - 1);

      await TtsService().speak(
        reply,
        playbackRate: _rate,
        forceDeviceVoice: true,
        awaitCompletion: true,
      );
      if (!mounted || _activeIdx == null || generation != _callGeneration) return;
      setState(() => _speaking = false);

      if (_handsFree && !_pausedByLifecycle) {
        await Future.delayed(const Duration(milliseconds: 250));
        if (mounted && _activeIdx != null && generation == _callGeneration && _handsFree && !_pausedByLifecycle && !_thinking && !_speaking) {
          await _startMic();
        }
      }
    } catch (e) {
      if (mounted && generation == _callGeneration) {
        setState(() {
          _thinking = false;
          _speaking = false;
        });
        showAutoSnack(context, '⚠️ ${e.toString().replaceFirst('Exception: ', '')}', seconds: 3);
      }
    }
  }

  Future<void> _startMic() async {
    if (_activeIdx == null || _thinking || _pausedByLifecycle) return;
    _speechEndTimer?.cancel();
    await TtsService().stop();
    final ok = await SpeechService().init();
    if (!ok || !mounted || _activeIdx == null || _thinking || _pausedByLifecycle) return;
    HapticFeedback.lightImpact();
    setState(() {
      _speaking = false;
      _listening = true;
      _liveSpoken = '';
    });
    final generation = _callGeneration;
    String lastSpoken = '';
    await SpeechService().startListening(
      localeId: 'de_DE',
      listenFor: const Duration(seconds: 45),
      pauseFor: const Duration(seconds: 3),
      onError: (errMsg, permanent) {
        if (!mounted || generation != _callGeneration || _activeIdx == null || !permanent) return;
        _speechEndTimer?.cancel();
        setState(() {
          _listening = false;
          _handsFree = false;
        });
        showAutoSnack(context, trUi('تأكد من صلاحية الميكروفون للتحدث مع المدرس.'), seconds: 3);
      },
      onResult: (txt, isFinal) {
        if (!mounted || !_listening || generation != _callGeneration || _activeIdx == null) return;
        final trimmed = txt.trim();
        if (trimmed.isNotEmpty) _emptyRestartCount = 0;
        setState(() => _liveSpoken = txt);
        if (isFinal) {
          _speechEndTimer?.cancel();
          setState(() => _listening = false);
          if (trimmed.isNotEmpty) {
            _sendReply(trimmed);
          } else if (_handsFree && !_pausedByLifecycle && !_thinking && !_speaking) {
            _emptyRestartCount++;
            if (_emptyRestartCount >= 3) {
              setState(() => _handsFree = false);
              return;
            }
            Future.delayed(const Duration(milliseconds: 350), () {
              if (mounted && _activeIdx != null && generation == _callGeneration && _handsFree && !_pausedByLifecycle && !_thinking && !_speaking && !_listening) {
                _startMic();
              }
            });
          }
          return;
        }
        if (trimmed.isNotEmpty && trimmed != lastSpoken) {
          lastSpoken = trimmed;
          _speechEndTimer?.cancel();
          _speechEndTimer = Timer(const Duration(milliseconds: _silenceAutoSendMs), () {
            if (!mounted || !_listening || generation != _callGeneration || _activeIdx == null || _thinking) return;
            if (lastSpoken.isNotEmpty) {
              setState(() => _listening = false);
              _sendReply(lastSpoken);
            }
          });
        }
      },
    );
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      _speechEndTimer?.cancel();
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listening = false);
      if (_liveSpoken.trim().isNotEmpty) {
        await _sendReply(_liveSpoken);
      }
      return;
    }
    _emptyRestartCount = 0;
    await _startMic();
  }

  Future<void> _repeatLast({bool slow = false}) async {
    if (_msgs.isEmpty || _thinking || _activeIdx == null) return;
    _speechEndTimer?.cancel();
    final gen = _callGeneration;
    final last = _msgs.lastWhere((m) => m.role != 'user', orElse: () => _msgs.last);
    await SpeechService().stopListening();
    if (!mounted || gen != _callGeneration || _activeIdx == null) return;
    setState(() {
      _listening = false;
      _speaking = true;
    });
    await TtsService().speak(
      last.text,
      playbackRate: slow ? _rate.clamp(0.65, 0.74) : _rate,
      forceDeviceVoice: true,
      awaitCompletion: true,
    );
    if (!mounted || gen != _callGeneration || _activeIdx == null) return;
    setState(() => _speaking = false);
    if (_handsFree && !_pausedByLifecycle) {
      await Future.delayed(const Duration(milliseconds: 250));
      if (mounted && gen == _callGeneration && _activeIdx != null && _handsFree && !_pausedByLifecycle && !_thinking && !_speaking) {
        await _startMic();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdPassGateWidget(
      appState: widget.appState,
      sectionKey: AdService.passPhoneCall,
      sectionTitleAr: trUi('محاكي المكالمات الألمانية'),
      benefitDescriptionAr: trUi('افتح جميع سيناريوهات المكالمات الألمانية الواقعية لمدة 3 ساعات كاملة بدون أي مقاطعة أثناء المكالمة.'),
      icon: Icons.phone_in_talk_rounded,
      child: _buildUnlockedContent(context),
    );
  }

  Widget _buildUnlockedContent(BuildContext context) {
    if (_activeIdx == null) {
      return Scaffold(
        appBar: AppBar(title: Text(trUi('محاكي المكالمات الألمانية 📞'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF0F172A), Color(0xFF1E293B)]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Color(0xFF0E9F6E),
                    child: Icon(Icons.phone_in_talk_rounded, color: Colors.white, size: 26),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(trUi('اكسر رهبة التليفون بالألماني!'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15.5)),
                        SizedBox(height: 3),
                        Text(trUi('مكالمات واقعية 100% بالألماني مع مايك حر تلقائي وتلميحات إنقاذ لو وقفت.'), style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.35)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(spacing: 6, children: [
              for (final level in <String?>[null, ...CallPractice.levels])
                ChoiceChip(
                  key: ValueKey('calls-$level'),
                  label: Text(level ?? trUi('الكل')),
                  selected: _filter == level,
                  onSelected: (_) => setState(() => _filter = level),
                ),
            ]),
            const SizedBox(height: 10),
            ..._scenarios.asMap().entries.where((e) =>
                _filter == null || e.value['level'] == _filter).map((e) {
              final sc = e.value;
              final col = Color(sc['color'] as int);
              return Card(
                margin: const EdgeInsets.only(bottom: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _startCall(e.key),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(color: col.withOpacity(0.16), borderRadius: BorderRadius.circular(14)),
                          child: Icon(_iconFor(sc['icon'] as String), color: col, size: 26),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(trUi(sc['title'] as String), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5))),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(color: col.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                                    child: Text(sc['level'] as String, style: TextStyle(color: col, fontWeight: FontWeight.bold, fontSize: 11)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(sc['caller'] as String, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                              const SizedBox(height: 4),
                              Text('🎯 ${trUi(sc['goal'] as String)}', style: TextStyle(fontSize: 12, color: col, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: col,
                          child: const Icon(Icons.call_rounded, color: Colors.white, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      );
    }

    final sc = _scenarios[_activeIdx!];
    final accent = Color(sc['color'] as int);
    final hints = (sc['hints'] as List<dynamic>).cast<String>();
    final m = (_callSecs ~/ 60).toString().padLeft(2, '0');
    final s = (_callSecs % 60).toString().padLeft(2, '0');

    final stateColor = _listening
        ? const Color(0xFF10B981)
        : (_thinking ? Colors.amber : (_speaking ? Colors.lightBlueAccent : accent));
    final stateLabel = _listening
        ? trUi('🎙️ دورك الآن — اتكلم ألماني...')
        : (_thinking ? trUi('🤔 المتصل بيفكر...') : (_speaking ? trUi('🔊 المتصل بيتكلم...') : trUi('مكالمة نشطة')));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endCall();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF070C18),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [accent.withOpacity(0.24), const Color(0xFF070C18), const Color(0xFF040710)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(12)),
                      child: Text('$m:$s', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: accent.withOpacity(0.25), borderRadius: BorderRadius.circular(12)),
                      child: Text(sc['level'] as String, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                    IconButton(
                      tooltip: trUi('إبلاغ عن هذا الرد'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.flag_outlined, color: Colors.white60, size: 19),
                      onPressed: () {
                        final lastAi = _msgs.lastWhere((m) => m.role != 'user', orElse: () => ChatMessage(role: 'model', text: '', timestamp: DateTime.now()));
                        AiReport.report(context, aiText: lastAi.text);
                      },
                    ),
                  ],
                ),
              ),
              Text(sc['caller'] as String, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(stateLabel, style: TextStyle(color: stateColor, fontSize: 13.5, fontWeight: FontWeight.w600)),

              Expanded(
                child: _hideTranscript
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseCtrl,
                              builder: (_, __) {
                                final scale = (_listening || _speaking) ? (1.0 + _pulseCtrl.value * 0.16) : 1.0;
                                return Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: 148,
                                        height: 148,
                                        decoration: BoxDecoration(shape: BoxShape.circle, color: stateColor.withOpacity(0.16)),
                                      ),
                                    ),
                                    Container(
                                      width: 112,
                                      height: 112,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(colors: [accent, accent.withOpacity(0.7)]),
                                        boxShadow: [BoxShadow(color: stateColor.withOpacity(0.45), blurRadius: 18)],
                                      ),
                                      child: Icon(_iconFor(sc['icon'] as String), color: Colors.white, size: 50),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 18),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24),
                              child: Text(
                                _liveSpoken.isNotEmpty ? '«$_liveSpoken»' : '🎯 ${trUi(sc['goal'] as String)}',
                                textAlign: TextAlign.center,
                                textDirection: _liveSpoken.isNotEmpty ? TextDirection.ltr : AppStrings.textDirection(AppStrings.currentLang),
                                style: TextStyle(
                                  color: _liveSpoken.isNotEmpty ? Colors.white : Colors.white60,
                                  fontSize: _liveSpoken.isNotEmpty ? 15.5 : 13.5,
                                  fontWeight: _liveSpoken.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        itemCount: _msgs.length,
                        itemBuilder: (_, i) {
                          final msg = _msgs[i];
                          final isUser = msg.role == 'user';
                          _msgKeys[i] ??= GlobalKey();
                          return Align(
                            key: _msgKeys[i],
                            alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                              decoration: BoxDecoration(
                                color: isUser ? accent.withOpacity(0.85) : Colors.white.withOpacity(0.10),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(msg.text, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.45)),
                                  if (!isUser)
                                    Theme(
                                      data: ThemeData.dark(),
                                      child: AiReportButton(text: msg.text),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),

              if (_showHints)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.amber.withOpacity(0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trUi('💡 جمل إنقاذ سريعة (اضغط للإرسال أو انطقها):'), style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      ...hints.map((h) => InkWell(
                            onTap: _thinking ? null : () => _sendReply(h),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
                              child: Text(h, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 13)),
                            ),
                          )),
                    ],
                  ),
                ),

              Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _glassAction(
                          icon: _hideTranscript ? Icons.subtitles_outlined : Icons.subtitles_rounded,
                          label: _hideTranscript ? trUi('النص') : trUi('إخفاء'),
                          active: !_hideTranscript,
                          onTap: () => setState(() => _hideTranscript = !_hideTranscript),
                        ),
                        _glassAction(
                          icon: Icons.lightbulb_outline_rounded,
                          label: trUi('تلميح'),
                          active: _showHints,
                          onTap: () => setState(() => _showHints = !_showHints),
                        ),
                        _glassAction(
                          icon: Icons.slow_motion_video_rounded,
                          label: trUi('ببطء 🐢'),
                          active: false,
                          onTap: () => _repeatLast(slow: true),
                        ),
                        _glassAction(
                          icon: _handsFree ? Icons.hearing_rounded : Icons.touch_app_rounded,
                          label: _handsFree ? trUi('تلقائي') : trUi('يدوي'),
                          active: _handsFree,
                          onTap: () => setState(() => _handsFree = !_handsFree),
                        ),
                        _glassAction(
                          icon: Icons.speed_rounded,
                          label: '${_rate.toStringAsFixed(2)}x',
                          active: _slowMode,
                          onTap: () => setState(() => _slowMode = !_slowMode),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        FloatingActionButton(
                          heroTag: 'repeatCall',
                          backgroundColor: Colors.white12,
                          onPressed: () => _repeatLast(slow: false),
                          child: const Icon(Icons.replay_rounded, color: Colors.white),
                        ),
                        FloatingActionButton.large(
                          heroTag: 'micCall',
                          backgroundColor: _listening ? const Color(0xFF10B981) : Colors.white,
                          onPressed: _thinking ? null : _toggleMic,
                          child: Icon(
                            _listening ? Icons.stop_rounded : Icons.mic_rounded,
                            color: _listening ? Colors.white : const Color(0xFF070C18),
                            size: 36,
                          ),
                        ),
                        FloatingActionButton(
                          heroTag: 'endCall',
                          backgroundColor: Colors.redAccent,
                          onPressed: _endCall,
                          child: const Icon(Icons.call_end_rounded, color: Colors.white),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _glassAction({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? const Color(0xFF0E9F6E).withOpacity(0.35) : Colors.white12,
              border: active ? Border.all(color: const Color(0xFF34D399)) : null,
            ),
            child: Icon(icon, color: Colors.white, size: 21),
          ),
          const SizedBox(height: 5),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      ),
    );
  }
}
