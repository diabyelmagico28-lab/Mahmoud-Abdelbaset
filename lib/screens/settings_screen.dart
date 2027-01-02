import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/ad_service.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';
import '../services/gemini_service.dart';
import '../services/edge_tts_service.dart';
import '../services/notification_service.dart';
import '../services/tts_service.dart';
import 'incoming_teacher_call_screen.dart';
import '../state/app_state.dart';
import '../services/curriculum_repository.dart';

class SettingsScreen extends StatefulWidget {
  final AppState appState;

  const SettingsScreen({super.key, required this.appState});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _apiKeyController;
  late String _selectedModel;
  late String _selectedCallModel;
  bool _obscureKey = true;
  bool _testing = false;
  late TextEditingController _groqKeyController;
  late String _selectedGroqModel;
  bool _obscureGroqKey = true;
  bool _testingGroq = false;

  late TextEditingController _openRouterKeyController;
  late String _selectedOpenRouterModel;
  bool _obscureOpenRouterKey = true;
  bool _testingOpenRouter = false;
  final TextEditingController _devPassCtrl = TextEditingController();

  List<Map<String, String>> _germanVoices = [];
  Map<String, dynamic> _ttsCacheStats = {'count': 0, 'mb': '0.00'};
  bool _packBusy = false;
  bool _packCancelled = false;
  String _packLabel = '';
  int _packDone = 0;
  int _packTotal = 0;
  String _voiceTestStatus = '';
  int _devTapCount = 0;
  bool _devFieldVisible = false;
  late final Future<bool> _privacyOptionsFuture;

  static const List<String> _models = ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite', 'gemini-4-hydrogen', 'gemini-4-neon'];
  static const List<String> _groqModels = ['openai/gpt-oss-120b', 'openai/gpt-oss-20b', 'qwen/qwen3-32b'];
  static const List<String> _openRouterModels = ['openrouter/free', 'google/gemma-3-27b-it:free', 'meta-llama/llama-3.3-70b-instruct:free'];
  static const List<String> _geminiTtsVoices = ['Kore', 'Puck', 'Aoede', 'Charon'];

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController(text: widget.appState.geminiApiKey);
    _selectedModel = _models.contains(widget.appState.geminiModel) ? widget.appState.geminiModel : 'gemini-3.8-flash';
    _selectedCallModel = _models.contains(widget.appState.geminiCallModel) ? widget.appState.geminiCallModel : 'gemini-3.5-flash-lite';
    _groqKeyController = TextEditingController(text: widget.appState.groqApiKey);
    _selectedGroqModel = _groqModels.contains(widget.appState.groqModel) ? widget.appState.groqModel : _groqModels.first;
    _openRouterKeyController = TextEditingController(text: widget.appState.openRouterApiKey);
    _selectedOpenRouterModel = _openRouterModels.contains(widget.appState.openRouterModel) ? widget.appState.openRouterModel : _openRouterModels.first;
    _privacyOptionsFuture = AdService().isPrivacyOptionsRequired();
    widget.appState.addListener(_syncModelsFromAppState);
    _loadVoiceAndCache();
  }

  void _syncModelsFromAppState() {
    if (!mounted) return;
    final nextModel = _models.contains(widget.appState.geminiModel) ? widget.appState.geminiModel : 'gemini-3.8-flash';
    final nextCall = _models.contains(widget.appState.geminiCallModel) ? widget.appState.geminiCallModel : 'gemini-3.5-flash-lite';
    if (nextModel != _selectedModel || nextCall != _selectedCallModel) {
      setState(() {
        _selectedModel = nextModel;
        _selectedCallModel = nextCall;
      });
    }
  }

  Future<void> _downloadOfflineAudioPack(String label, List<String> phrases) async {
    final cleanList = phrases.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
    if (_packBusy || cleanList.isEmpty) return;
    setState(() {
      _packBusy = true;
      _packCancelled = false;
      _packLabel = label;
      _packDone = 0;
      _packTotal = cleanList.length;
    });
    int okCount = 0;
    for (int i = 0; i < cleanList.length; i++) {
      if (_packCancelled || !mounted) break;
      final ok = await TtsService().preCacheGermanPhrase(cleanList[i]);
      if (ok) okCount++;
      if (mounted) setState(() => _packDone = i + 1);
      await Future.delayed(const Duration(milliseconds: 110));
    }
    if (!mounted) return;
    setState(() => _packBusy = false);
    await _loadVoiceAndCache();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_packCancelled
            ? trUi('تم إيقاف التحميل مؤقتاً (يمكنك الاستكمال لاحقاً بدون إعادة تحميل ما نزل).')
            : trUiFmt('✅ تم تحميل {0} من {1} صوت في حزمة "{2}" للأوفلاين!', [okCount, cleanList.length, label])),
      ),
    );
  }

  Future<List<String>> _collectPackPhrases(String packKey) async {
    if (packKey == 'street') {
      try {
        final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_v52.json', lang: AppStrings.currentLang);
        final d = jsonDecode(raw) as Map<String, dynamic>;
        return (d['streetGerman'] as List<dynamic>).map((e) => (e['street'] ?? '').toString()).toList();
      } catch (_) {
        return [];
      }
    }
    if (packKey == 'verbs') {
      final verbs = widget.appState.extraData?.verbsWithPrepositions ?? [];
      return verbs.map((v) => v.exDe.isNotEmpty ? v.exDe : '${v.verb} ${v.prep}').toList();
    }
    final lvl = widget.appState.levels.where((l) => l.level == packKey).toList();
    if (lvl.isEmpty) return [];
    final out = <String>[];
    for (final u in lvl.first.units) {
      for (final v in u.vocabulary) {
        out.add('${v.article} ${v.word}'.trim());
        if (v.exampleDe.isNotEmpty) out.add(v.exampleDe);
      }
    }
    return out;
  }

  Future<void> _loadVoiceAndCache() async {
    await TtsService().init();
    final voices = await TtsService().loadGermanVoices();
    final stats = await TtsService().getCacheStats();
    if (mounted) {
      setState(() {
        _germanVoices = voices;
        _ttsCacheStats = stats;
      });
    }
  }

  @override
  void dispose() {
    widget.appState.removeListener(_syncModelsFromAppState);
    _apiKeyController.dispose();
    _groqKeyController.dispose();
    _openRouterKeyController.dispose();
    _devPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest({bool test = false}) async {
    try {
      await widget.appState.updateGeminiSettings(
        apiKey: _apiKeyController.text,
        model: _selectedModel,
        callModel: _selectedCallModel,
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر حفظ المفتاح بأمان'))));
      return;
    }
    if (!mounted) return;
    if (!test) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم حفظ إعدادات Gemini بنجاح.'))));
      return;
    }
    setState(() => _testing = true);
    try {
      final ok = await GeminiService.testApiKey(_apiKeyController.text, _selectedModel);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? trUi('✅ الاتصال بـ Gemini يعمل بنجاح!') : trUi('فشل الاتصال.')), backgroundColor: ok ? Colors.green : Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('⚠️ ${e.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _saveAndTestGroq({bool test = false}) async {
    try {
      await widget.appState.setGroqConfig(_groqKeyController.text, _selectedGroqModel);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر حفظ المفتاح بأمان'))));
      return;
    }
    if (!mounted) return;
    if (!test) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم حفظ مفتاح Groq المجاني بنجاح.'))));
      return;
    }
    setState(() => _testingGroq = true);
    try {
      final ok = await GeminiService.testGroqKey(_groqKeyController.text, _selectedGroqModel);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? trUi('✅ الاتصال بـ Groq يعمل بنجاح!') : trUi('فشل الاتصال.')), backgroundColor: ok ? Colors.green : Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('⚠️ ${e.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _testingGroq = false);
    }
  }

  Future<void> _saveAndTestOpenRouter({bool test = false}) async {
    try {
      await widget.appState.setOpenRouterConfig(_openRouterKeyController.text, _selectedOpenRouterModel);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر حفظ المفتاح بأمان'))));
      return;
    }
    if (!mounted) return;
    if (!test) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم حفظ مفتاح OpenRouter المجاني بنجاح.'))));
      return;
    }
    setState(() => _testingOpenRouter = true);
    try {
      final ok = await GeminiService.testOpenRouterKey(_openRouterKeyController.text, _selectedOpenRouterModel);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? trUi('✅ الاتصال بـ OpenRouter يعمل بنجاح!') : trUi('فشل الاتصال.')), backgroundColor: ok ? Colors.green : Colors.red),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('⚠️ ${e.toString().replaceFirst('Exception: ', '')}'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _testingOpenRouter = false);
    }
  }

  Future<void> _exportBackup() async {
    final jsonStr = widget.appState.exportBackupJson();
    if (!mounted) return;

    final choice = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(trUi('فين تحب تحفظ النسخة الاحتياطية؟'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFF0E9F6E), child: Icon(Icons.cloud_upload_rounded, color: Colors.white)),
                title: Text(trUi('Google Drive (مشاركة ملف النسخة)')),
                subtitle: Text(trUi('يجهّز ملف deutschmeister_backup.json وتختار Drive ← حفظ')),
                onTap: () => Navigator.pop(ctx, 'drive'),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Colors.indigo, child: Icon(Icons.phone_android_rounded, color: Colors.white)),
                title: Text(trUi('ذاكرة الهاتف (الملفات / Downloads)')),
                subtitle: Text(trUi('حفظ ملف deutschmeister_backup.json مباشرة على جهازك')),
                onTap: () => Navigator.pop(ctx, 'phone'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    try {
      if (choice == 'drive') {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/deutschmeister_backup.json');
        await file.writeAsString(jsonStr, flush: true);
        final box = context.findRenderObject() as RenderBox?;
        final origin = box != null ? (box.localToGlobal(Offset.zero) & box.size) : const Rect.fromLTWH(0, 0, 100, 100);
        final result = await Share.shareXFiles(
          [XFile(file.path, mimeType: 'application/json')],
          subject: 'DeutschMeister Ultimate Backup',
          text: trUi('النسخة الاحتياطية لتقدمك في DeutschMeister Ultimate — اختر حفظ في Google Drive.'),
          sharePositionOrigin: origin,
        );
        if (result.status != ShareResultStatus.success) return;
      } else {
        final bytes = Uint8List.fromList(utf8.encode(jsonStr));
        final saved = await FilePicker.platform.saveFile(
          dialogTitle: trUi('حفظ النسخة الاحتياطية على الهاتف'),
          fileName: 'deutschmeister_backup.json',
          type: FileType.custom,
          allowedExtensions: ['json'],
          bytes: bytes,
        );
        if (saved == null || saved.isEmpty) return;
      }
      await widget.appState.markBackupExportedNow();
    } catch (e) {
      debugPrint('Backup export error: $e');
    }
  }

  Future<void> _restoreBackup() async {
    if (!mounted) return;
    final source = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(trUi('منين تحب تستعيد النسخة الاحتياطية؟'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFF0E9F6E), child: Icon(Icons.add_to_drive_rounded, color: Colors.white)),
                title: Text(trUi('من Google Drive')),
                subtitle: Text(trUi('اختر ملف deutschmeister_backup.json من Google Drive')),
                onTap: () => Navigator.pop(ctx, 'file'),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Colors.indigo, child: Icon(Icons.folder_open_rounded, color: Colors.white)),
                title: Text(trUi('من ذاكرة الهاتف')),
                subtitle: Text(trUi('اختر ملف النسخة الاحتياطية (.json) من جهازك')),
                onTap: () => Navigator.pop(ctx, 'file'),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Colors.teal, child: Icon(Icons.content_paste_rounded, color: Colors.white)),
                title: Text(trUi('لصق نص النسخة الاحتياطية (JSON)')),
                onTap: () => Navigator.pop(ctx, 'paste'),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    bool? ok;
    if (source == 'file') {
      try {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json', 'txt'],
          withData: false,
          withReadStream: true,
        );
        if (picked != null && picked.files.isNotEmpty) {
          final f = picked.files.first;
          if (f.size > AppState.maxBackupBytes) {
            throw const FormatException('Oversize backup');
          }
          final stream = f.readStream ?? (f.path != null
              ? File(f.path!).openRead()
              : Stream<List<int>>.value(f.bytes ?? const <int>[]));
          final bytes = BytesBuilder(copy: false);
          await for (final chunk in stream) {
            if (bytes.length + chunk.length > AppState.maxBackupBytes) {
              throw const FormatException('Oversize backup');
            }
            bytes.add(chunk);
          }
          ok = await widget.appState.importBackupJson(utf8.decode(bytes.takeBytes()));
        }
      } catch (e) {
        debugPrint('Restore file error: $e');
        ok = false;
      }
    } else {
      final ctrl = TextEditingController();
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      if (clip?.text != null && clip!.text!.contains('DeutschMeisterUltimate')) {
        ctrl.text = clip.text!;
      }
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(trUi('استعادة النسخة الاحتياطية')),
          content: TextField(
            controller: ctrl,
            maxLines: 5,
            decoration: InputDecoration(hintText: trUi('الصق نص النسخة الاحتياطية (JSON) هنا...'), border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('إلغاء'))),
            FilledButton(
              onPressed: () async {
                final res = await widget.appState.importBackupJson(ctrl.text);
                if (ctx.mounted) Navigator.pop(ctx, res);
              },
              child: Text(trUi('استعادة الآن')),
            ),
          ],
        ),
      );
      ctrl.dispose();
    }

    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('✅ تمت استعادة كل تقدمك بنجاح!')), backgroundColor: Colors.green, duration: Duration(seconds: 3)),
      );
    } else if (ok == false && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('⚠️ ملف أو نص النسخة الاحتياطية غير صالح.')), backgroundColor: Colors.red, duration: Duration(seconds: 3)),
      );
    }
  }

  Future<void> _openDevUnlockDialog() async {
    HapticFeedback.mediumImpact();
    _devPassCtrl.clear();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trUi('🔐 رمز المطور السري')),
        content: Directionality(
          textDirection: TextDirection.ltr,
          child: TextField(
            controller: _devPassCtrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: trUi('أدخل الرمز السري'),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('إلغاء'))),
          FilledButton(
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              final lockUntil = prefs.getInt('dm_dev_lock_until') ?? 0;
              if (nowMs < lockUntil) {
                final mins = ((lockUntil - nowMs) / 60000).ceil();
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(trUiFmt('⏳ تم قفل المحاولات مؤقتاً — حاول بعد {0} دقيقة.', [mins])), backgroundColor: Colors.orange),
                  );
                }
                return;
              }
              final candidate = EdgeTtsService.sha256HexUpper('DM_DEV_SALT_2026|${_devPassCtrl.text.trim()}');
              if (candidate == '8D47BEC2678156681CEDDAD8264592CE8400813A36A8407CDC08E4FB0D86AB0D') {
                await prefs.remove('dm_dev_fail_count');
                await prefs.remove('dm_dev_lock_until');
                widget.appState.setDevUnlockAll(true);
                _devPassCtrl.clear();
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(trUi('🔓 تم تفعيل وضع الاختبار!')), backgroundColor: Colors.green),
                  );
                }
              } else {
                final fails = (prefs.getInt('dm_dev_fail_count') ?? 0) + 1;
                await prefs.setInt('dm_dev_fail_count', fails);
                if (fails >= 5) {
                  await prefs.setInt('dm_dev_lock_until', nowMs + const Duration(minutes: 10).inMilliseconds);
                  await prefs.setInt('dm_dev_fail_count', 0);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(trUi('❌ الرمز غير صحيح.')), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: Text(trUi('فتح')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(trUi('الإعدادات والنسخ الاحتياطي'))),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          // Quick 1-Tap Controls Bar (Dark Mode + Edge Human Voice)
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => widget.appState.toggleDarkMode(!widget.appState.isDarkMode),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(widget.appState.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded, size: 19, color: Colors.amber),
                            const SizedBox(width: 6),
                            Text(widget.appState.isDarkMode ? trUi('داكن') : trUi('فاتح'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Container(width: 1, height: 24, color: Colors.grey.withOpacity(0.3)),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: !EdgeTtsService.available ? null : () => widget.appState.setUseEdgeTts(!widget.appState.useEdgeTts),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.record_voice_over_rounded, size: 19, color: widget.appState.useEdgeTts ? const Color(0xFF0E9F6E) : Colors.grey),
                            const SizedBox(width: 6),
                            Text(widget.appState.useEdgeTts ? trUi('صوت Edge (تجريبي)') : trUi('صوت الجهاز'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(trUi('1. اللغة والتعلّم'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
          ),
          const SizedBox(height: 4),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.appState.tr('settings_lang_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(widget.appState.tr('settings_lang_sub'), style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AppStrings.supportedCodes.map((code) {
                      final selected = widget.appState.nativeLanguage == code;
                      return ChoiceChip(
                        label: Text(AppStrings.languageLabel(code), style: TextStyle(fontWeight: selected ? FontWeight.bold : FontWeight.w500)),
                        selected: selected,
                        onSelected: (_) => widget.appState.setNativeLanguage(code),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(trUi('2. الذكاء الاصطناعي والصوت'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
          ),
          const SizedBox(height: 4),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ExpansionTile(
              leading: const Icon(Icons.hub_rounded, color: Colors.indigo),
              title: Text(trUi('🤖 تفعيل المدرس الذكي (مجاناً في 30 ثانية)'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              subtitle: Text(
                'Gemini ${widget.appState.geminiApiKey.isNotEmpty ? "✅" : "○"}  •  Groq ${widget.appState.groqApiKey.isNotEmpty ? "✅" : "○"}  •  OpenRouter ${widget.appState.openRouterApiKey.isNotEmpty ? "✅" : "○"}',
                style: const TextStyle(fontSize: 12),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(trUi('وضع التبديل التلقائي (مجاني 100% بدون فيزا):'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(trUi('تلقائي (Gemini ← Groq ← OpenRouter)')),
                      selected: widget.appState.aiProviderMode == 'auto',
                      onSelected: (_) => widget.appState.setAiProviderMode('auto'),
                    ),
                    ChoiceChip(
                      label: Text(trUi('Gemini فقط')),
                      selected: widget.appState.aiProviderMode == 'gemini',
                      onSelected: (_) => widget.appState.setAiProviderMode('gemini'),
                    ),
                    ChoiceChip(
                      label: Text(trUi('Groq فقط')),
                      selected: widget.appState.aiProviderMode == 'groq',
                      onSelected: (_) => widget.appState.setAiProviderMode('groq'),
                    ),
                    ChoiceChip(
                      label: Text(trUi('OpenRouter فقط')),
                      selected: widget.appState.aiProviderMode == 'openrouter',
                      onSelected: (_) => widget.appState.setAiProviderMode('openrouter'),
                    ),
                  ],
                ),
                const Divider(height: 22),

                // 1. GEMINI
                Row(
                  children: [
                    Text(trUi('1) Google Gemini (مجاني)'), style: TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(trUi('جلب المفتاح')),
                    ),
                  ],
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _apiKeyController,
                    obscureText: _obscureKey,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Gemini API Key',
                      border: const OutlineInputBorder(),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: trUi('لصق'),
                            icon: const Icon(Icons.content_paste_rounded, size: 19),
                            onPressed: () async {
                              final data = await Clipboard.getData(Clipboard.kTextPlain);
                              if (!mounted) return;
                              if (data?.text != null && data!.text!.trim().isNotEmpty) {
                                setState(() => _apiKeyController.text = data.text!.trim());
                              }
                            },
                          ),
                          IconButton(
                            icon: Icon(_obscureKey ? Icons.visibility : Icons.visibility_off, size: 19),
                            onPressed: () => setState(() => _obscureKey = !_obscureKey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(trUi('موديل الشرح الذكي'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _selectedModel,
                  items: _models.map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13)))).toList(),
                  onChanged: (v) { if (v != null) setState(() => _selectedModel = v); },
                ),
                const SizedBox(height: 4),
                Text(trUi('موديل المكالمات السريع'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _selectedCallModel,
                  items: _models.map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13)))).toList(),
                  onChanged: (v) { if (v != null) setState(() => _selectedCallModel = v); },
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: FilledButton.tonal(onPressed: () => _saveAndTest(test: false), child: Text(trUi('حفظ')))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _testing ? null : () => _saveAndTest(test: true),
                        child: _testing ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : Text(trUi('اختبار')),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),

                // 2. GROQ
                Row(
                  children: [
                    Text(trUi('2) Groq السريع (مجاني 100%)'), style: TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://console.groq.com/keys'), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(trUi('جلب المفتاح')),
                    ),
                  ],
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _groqKeyController,
                    obscureText: _obscureGroqKey,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: trUi('Groq API Key (احتياطي سريع جداً)'),
                      border: const OutlineInputBorder(),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: trUi('لصق'),
                            icon: const Icon(Icons.content_paste_rounded, size: 19),
                            onPressed: () async {
                              final data = await Clipboard.getData(Clipboard.kTextPlain);
                              if (!mounted) return;
                              if (data?.text != null && data!.text!.trim().isNotEmpty) {
                                setState(() => _groqKeyController.text = data.text!.trim());
                              }
                            },
                          ),
                          IconButton(
                            icon: Icon(_obscureGroqKey ? Icons.visibility : Icons.visibility_off, size: 19),
                            onPressed: () => setState(() => _obscureGroqKey = !_obscureGroqKey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _selectedGroqModel,
                        items: _groqModels.map((m) => DropdownMenuItem(value: m, child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(),
                        onChanged: (v) { if (v != null) setState(() => _selectedGroqModel = v); },
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonal(onPressed: () => _saveAndTestGroq(test: false), child: Text(trUi('حفظ'))),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: _testingGroq ? null : () => _saveAndTestGroq(test: true),
                      child: _testingGroq ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : Text(trUi('اختبار')),
                    ),
                  ],
                ),
                const Divider(height: 22),

                // 3. OPENROUTER
                Row(
                  children: [
                    Text(trUi('3) OpenRouter (:free مجاني)'), style: TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://openrouter.ai/settings/keys'), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(trUi('جلب المفتاح')),
                    ),
                  ],
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _openRouterKeyController,
                    obscureText: _obscureOpenRouterKey,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: trUi('OpenRouter API Key (20+ موديل مجاني)'),
                      border: const OutlineInputBorder(),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: trUi('لصق'),
                            icon: const Icon(Icons.content_paste_rounded, size: 19),
                            onPressed: () async {
                              final data = await Clipboard.getData(Clipboard.kTextPlain);
                              if (!mounted) return;
                              if (data?.text != null && data!.text!.trim().isNotEmpty) {
                                setState(() => _openRouterKeyController.text = data.text!.trim());
                              }
                            },
                          ),
                          IconButton(
                            icon: Icon(_obscureOpenRouterKey ? Icons.visibility : Icons.visibility_off, size: 19),
                            onPressed: () => setState(() => _obscureOpenRouterKey = !_obscureOpenRouterKey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _selectedOpenRouterModel,
                        items: _openRouterModels.map((m) => DropdownMenuItem(value: m, child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(),
                        onChanged: (v) { if (v != null) setState(() => _selectedOpenRouterModel = v); },
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonal(onPressed: () => _saveAndTestOpenRouter(test: false), child: Text(trUi('حفظ'))),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: _testingOpenRouter ? null : () => _saveAndTestOpenRouter(test: true),
                      child: _testingOpenRouter ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : Text(trUi('اختبار')),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(trUi('3. المظهر والإشعارات والنسخ الاحتياطي'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
          ),
          const SizedBox(height: 4),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ExpansionTile(
              leading: const Icon(Icons.tune_rounded, color: Colors.indigo),
              title: Text(trUi('🎨 المظهر والهدف اليومي والنسخ الاحتياطي'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              subtitle: Text(trUiFmt('الهدف: {0} د • خط {1}%', [widget.appState.dailyGoalMinutes, (widget.appState.readingFontScale * 100).round()]), style: const TextStyle(fontSize: 12)),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
          Text(trUi('الهدف اليومي المرن (العادات الذرية)'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(
            children: [5, 10, 15].map((m) => Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Center(child: Text(trUiFmt('{0} دقائق', [m]), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      selected: widget.appState.dailyGoalMinutes == m,
                      onSelected: (_) => widget.appState.setDailyGoalMinutes(m),
                    ),
                  ),
                )).toList(),
          ),

          const Divider(height: 34),
          Text(trUi('النسخ الاحتياطي لتقدمك (Google Drive)'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _exportBackup,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(trUi('حفظ نسخة احتياطية')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _restoreBackup,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(trUi('استعادة نسخة')),
                ),
              ),
            ],
          ),

          const Divider(height: 30),
          Text(trUi('الثيمات وراحة القراءة (v7.2)'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(label: Text(trUi('كلاسيك كحلي')), selected: widget.appState.themePreset == 'navy', onSelected: (_) => widget.appState.setThemePreset('navy')),
              ChoiceChip(label: Text(trUi('ليل برلين 🌙')), selected: widget.appState.themePreset == 'berlin', onSelected: (_) => widget.appState.setThemePreset('berlin')),
              ChoiceChip(label: Text(trUi('أخضر هادئ 🌿')), selected: widget.appState.themePreset == 'emerald', onSelected: (_) => widget.appState.setThemePreset('emerald')),
              ChoiceChip(label: Text(trUi('ورق دافئ 📖')), selected: widget.appState.themePreset == 'paper', onSelected: (_) => widget.appState.setThemePreset('paper')),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(trUi('وضع التركيز الهادئ (Zen Mode)')),
            subtitle: Text(trUi('يخفي عدادات النقاط لتجربة مذاكرة هادئة'), style: TextStyle(fontSize: 12)),
            value: widget.appState.zenMode,
            onChanged: (v) => widget.appState.setZenMode(v),
          ),
          Row(
            children: [
              Text(trUi('حجم خط القراءة:')),
              Expanded(
                child: Slider(
                  value: widget.appState.readingFontScale,
                  min: 0.85,
                  max: 1.4,
                  divisions: 11,
                  onChanged: (v) => widget.appState.setReadingFontScale(v),
                ),
              ),
              Text('${(widget.appState.readingFontScale * 100).round()}%'),
            ],
          ),
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trUi('🩺 حالة التطبيق والذكاء الاصطناعي اليوم'), style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(trUiFmt('• طلبات اليوم: Gemini ({0}) | Groq ({1}) | OpenRouter ({2})', [widget.appState.aiDailyGeminiCount, widget.appState.aiDailyGroqCount, widget.appState.aiDailyOpenRouterCount])),
                  Text(trUiFmt('• حالة Gemini: {0}', [GeminiService.isGeminiInCooldown ? trUiFmt('في فترة راحة (يعود خلال {0} د)', [GeminiService.cooldownMinutesRemaining]) : trUi('نشط وجاهز ✅')])),
                  Text(trUiFmt('• الأسئلة المحفوظة: {0} | جمل الشادوينج: {1}', [widget.appState.bookmarkedQuestionIds.length, widget.appState.shadowingVault.length])),
                  Text(trUiFmt('• آخر نسخة احتياطية: {0}', [widget.appState.lastBackupIso != null ? widget.appState.lastBackupIso!.substring(0, 10) : trUi('لم يتم الحفظ بعد (يُنصح بالحفظ شهرياً)')])),
                ],
              ),
            ),
          ),

              ],
            ),
          ),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ExpansionTile(
              leading: const Icon(Icons.volume_up_rounded, color: Color(0xFF0E9F6E)),
              title: Text(trUi('🎙️ الصوت والنطق وحزم الأوفلاين'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              subtitle: Text(trUiFmt('{0} ملف أوفلاين • {1} MB', [_ttsCacheStats['count'], _ttsCacheStats['mb']]), style: const TextStyle(fontSize: 12)),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
          Text(trUi('سرعة ونبرة النطق'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
          Row(
            children: [
              Text(trUi('سرعة النطق:')),
              Expanded(
                child: Slider(
                  value: widget.appState.ttsRate,
                  min: 0.25,
                  max: 0.75,
                  divisions: 10,
                  onChanged: (val) => widget.appState.setTtsRate(val),
                ),
              ),
              IconButton(icon: const Icon(Icons.volume_up), onPressed: () => TtsService().speak('Willkommen bei DeutschMeister Ultimate.')),
            ],
          ),
          Row(
            children: [
              Text(trUi('نبرة الصوت:')),
              Expanded(
                child: Slider(
                  value: widget.appState.ttsPitch,
                  min: 0.8,
                  max: 1.25,
                  divisions: 9,
                  onChanged: (val) => widget.appState.setTtsPitch(val),
                ),
              ),
              Text(widget.appState.ttsPitch.toStringAsFixed(2)),
            ],
          ),
          if (_germanVoices.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(trUi('الصوت الأوفلاين: '), style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _germanVoices.any((v) => v['name'] == (widget.appState.ttsVoiceName ?? TtsService().selectedVoiceName))
                        ? (widget.appState.ttsVoiceName ?? TtsService().selectedVoiceName)
                        : _germanVoices.first['name'],
                    items: _germanVoices.map((v) {
                      final n = v['name'] ?? '';
                      return DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis));
                    }).toList(),
                    onChanged: (val) {
                      if (val == null) return;
                      final match = _germanVoices.cast<Map<String, String>?>().firstWhere((v) => v?['name'] == val, orElse: () => null);
                      if (match != null) {
                        widget.appState.setTtsVoice(match['name']!, match['locale']!);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
          if (!kIsWeb && Platform.isIOS)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.teal.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                trUi('💡 لأفضل صوت بشري أوفلاين على الآيفون (مجاني 100%): افتح Settings > Accessibility > Spoken Content > Voices > German وحمّل صوت Petra (Premium) أو Anna (Enhanced).'),
                style: const TextStyle(fontSize: 12.5, height: 1.45),
              ),
            ),
          Card(
            color: const Color(0xFF0E9F6E).withOpacity(0.08),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(trUi('🎙️ صوت Microsoft Edge السحابي (اختياري / تجريبي)'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text(!EdgeTtsService.available ? trUi('صوت الجهاز') : trUi('معطّل افتراضياً — الصوت الافتراضي هو صوت الجهاز الأوفلاين. فعّله فقط إذا أردت تجربة صوت سحابي.'), style: const TextStyle(fontSize: 12)),
                    value: widget.appState.useEdgeTts,
                    onChanged: !EdgeTtsService.available ? null : (v) => widget.appState.setUseEdgeTts(v),
                  ),
                  if (widget.appState.useEdgeTts) ...[
                    Row(
                      children: [
                        Text(trUi('صوت الألماني: '), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        Expanded(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: EdgeTtsService.germanVoices.containsKey(widget.appState.edgeGermanVoice)
                                ? widget.appState.edgeGermanVoice
                                : 'de-DE-KatjaNeural',
                            items: EdgeTtsService.germanVoices.entries
                                .map((e) => DropdownMenuItem(value: e.key, child: Text(trUi(e.value), style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) { if (v != null) widget.appState.setEdgeGermanVoice(v); },
                          ),
                        ),
                        IconButton(
                          tooltip: trUi('جرّب الصوت الألماني'),
                          icon: const Icon(Icons.volume_up_rounded, color: Color(0xFF0E9F6E)),
                          onPressed: () async {
                            setState(() => _voiceTestStatus = trUi('⏳ جاري تجربة الصوت الألماني...'));
                            await TtsService().speak('Hallo! Willkommen bei DeutschMeister Ultimate. Schön, dass du da bist!');
                            if (mounted) setState(() => _voiceTestStatus = TtsService().lastUsedEngine);
                          },
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(trUi('صوت المدرس (مصري): '), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        if (widget.appState.nativeLanguage == 'ar') Expanded(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: EdgeTtsService.arabicVoices.containsKey(widget.appState.edgeArabicVoice)
                                ? widget.appState.edgeArabicVoice
                                : 'ar-EG-SalmaNeural',
                            items: EdgeTtsService.arabicVoices.entries
                                .map((e) => DropdownMenuItem(value: e.key, child: Text(trUi(e.value), style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) { if (v != null) widget.appState.setEdgeArabicVoice(v); },
                          ),
                        ) else Expanded(
                          child: Text(
                            AppStrings.defaultEdgeVoiceForNative(widget.appState.nativeLanguage).replaceAll('Neural', ''),
                            style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: trUi('جرّب الصوت المصري'),
                          icon: const Icon(Icons.volume_up_rounded, color: Color(0xFF0E9F6E)),
                          onPressed: () async {
                            setState(() => _voiceTestStatus = trUi('⏳ جاري تجربة الصوت المصري...'));
                            await TtsService().speakArabic(trUi('أهلاً بك يا بطل في دويتش مايستر! جاهز نكمل مذاكرة الألماني سوا؟'));
                            if (mounted) setState(() => _voiceTestStatus = TtsService().lastUsedEngine);
                          },
                        ),
                      ],
                    ),
                  ],
                  if (_voiceTestStatus.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_voiceTestStatus, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0E9F6E))),
                    ),
                  if (widget.appState.useEdgeTts) ...[
                    const Divider(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(trUi('⬇️ تحميل الصوتيات البشرية للأوفلاين'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        ),
                        Text(trUiFmt('{0} ملف • {1} MB', [_ttsCacheStats['count'], _ttsCacheStats['mb']]), style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_packBusy) ...[
                      Row(
                        children: [
                          Expanded(child: Text(trUiFmt('جاري تحميل "{0}" ({1} / {2})...', [_packLabel, _packDone, _packTotal]), style: const TextStyle(fontSize: 12))),
                          TextButton(onPressed: () => _packCancelled = true, child: Text(trUi('إلغاء'))),
                        ],
                      ),
                      LinearProgressIndicator(value: _packTotal > 0 ? _packDone / _packTotal : null),
                      const SizedBox(height: 6),
                    ],
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final p in [
                          {'k': 'street', 't': trUi('ألماني الشارع (40)')},
                          {'k': 'A1', 't': trUi('مستوى A1')},
                          {'k': 'A2', 't': trUi('مستوى A2')},
                          {'k': 'B1', 't': trUi('مستوى B1')},
                          {'k': 'B2', 't': trUi('مستوى B2')},
                          {'k': 'C1', 't': 'C1'}, {'k': 'C2', 't': 'C2'},
                          {'k': 'verbs', 't': trUi('الأفعال وحروف الجر')},
                        ])
                          ActionChip(
                            avatar: const Icon(Icons.download_rounded, size: 16),
                            label: Text(p['t']!, style: const TextStyle(fontSize: 12)),
                            onPressed: _packBusy
                                ? null
                                : () async {
                                    final list = await _collectPackPhrases(p['k']!);
                                    await _downloadOfflineAudioPack(p['t']!, list);
                                  },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => IncomingTeacherCallScreen(appState: widget.appState, hoursAbsent: 24)),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 17, color: Color(0xFF0E9F6E)),
                        label: Text(trUi('جرّب مكالمة المدرس الواردة'), style: const TextStyle(fontSize: 12)),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          await TtsService().clearAudioCache();
                          await _loadVoiceAndCache();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم مسح الكاش الصوتي بالكامل.'))));
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 17),
                        label: Text(trUi('مسح الكاش'), style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(trUi('تفعيل صوت Gemini البشري (اختياري + كاش أوفلاين)')),
            subtitle: Text(
              trUiFmt('الافتراضي هو صوت الجهاز المحسّن (صفر استهلاك API). عند التفعيل، تُحفظ كل جملة صوتية محلياً ({0} ملف • {1} MB).', [_ttsCacheStats['count'], _ttsCacheStats['mb']]),
              style: const TextStyle(fontSize: 12),
            ),
            value: widget.appState.useGeminiTts,
            onChanged: (v) async {
              await widget.appState.setUseGeminiTts(v);
              _loadVoiceAndCache();
            },
          ),
          if (widget.appState.useGeminiTts) ...[
            Row(
              children: [
                Text(trUi('صوت Gemini: '), style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: _geminiTtsVoices.contains(widget.appState.geminiTtsVoice) ? widget.appState.geminiTtsVoice : 'Kore',
                  items: _geminiTtsVoices.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                  onChanged: (v) {
                    if (v != null) widget.appState.setGeminiTtsVoice(v);
                  },
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () async {
                    await TtsService().clearAudioCache();
                    _loadVoiceAndCache();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم مسح الكاش الصوتي.'))));
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(trUi('مسح الكاش')),
                ),
              ],
            ),
          ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ExpansionTile(
              leading: const Icon(Icons.notifications_active_rounded, color: Colors.indigo),
              title: Text(trUi('🔔 الإشعارات ومكالمة المدرس للغياب'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
              subtitle: Text(trUi('تذكيرات 10ص–10م • مكالمة غياب 24س (12ظ–10م)'), style: TextStyle(fontSize: 12)),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(trUi('إشعارات المعاتبة كل 12 ساعة'), style: TextStyle(fontSize: 13.5)),
                    subtitle: Text(trUi('تعمل فقط بين 10:00 صباحاً و10:00 مساءً لمنع الإزعاج ليلاً.'), style: TextStyle(fontSize: 11.5)),
                    value: widget.appState.notifRemindersEnabled,
                    onChanged: (v) => widget.appState.setNotifRemindersEnabled(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(trUi('مكالمة المدرس بعد غياب 24 ساعة+'), style: TextStyle(fontSize: 13.5)),
                    subtitle: Text(trUi('بين 12:00 ظهراً و10:00 مساءً (إشعار تذكيري على أندرويد وآيفون).'), style: const TextStyle(fontSize: 11.5)),
                    value: widget.appState.notifTeacherCallEnabled,
                    onChanged: (v) => widget.appState.setNotifTeacherCallEnabled(v),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          await NotificationService().scheduleTestIn5Seconds(asCall: false);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(trUi('🔔 سيصل إشعار المعاتبة التجريبي بعد 5 ثواني — اقفل التطبيق وجرّب!'))),
                            );
                          }
                        },
                        icon: const Icon(Icons.notifications_active_outlined, size: 17),
                        label: Text(trUi('جرّب إشعار (5ث)'), style: TextStyle(fontSize: 12)),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          await NotificationService().scheduleTestIn5Seconds(asCall: true);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(trUi('📞 ستصل مكالمة المدرس التجريبية بعد 5 ثواني — اقفل التطبيق وجرّب!'))),
                            );
                          }
                        },
                        icon: const Icon(Icons.call_rounded, size: 17),
                        label: Text(trUi('جرّب مكالمة خارجية (5ث)'), style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text(trUi('المؤثرات الصوتية التفاعلية')),
            value: widget.appState.soundEnabled,
            onChanged: (val) => widget.appState.toggleSound(val),
          ),
          SwitchListTile(
            title: Text(trUi('الوضع الداكن (Dark Mode)')),
            value: widget.appState.isDarkMode,
            onChanged: (val) => widget.appState.toggleDarkMode(val),
          ),

          const Divider(height: 30),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(trUi('4. الخصوصية والدعم والتواصل'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
          ),
          const SizedBox(height: 4),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: kDevToolsEnabled ? _openDevUnlockDialog : null,
                    onTap: !kDevToolsEnabled
                        ? null
                        : () {
                            _devTapCount++;
                            HapticFeedback.selectionClick();
                            if (_devTapCount >= 5) {
                              _devTapCount = 0;
                              _openDevUnlockDialog();
                            }
                          },
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          child: Icon(Icons.person_rounded, size: 26),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(trUi('عن المطور'), style: TextStyle(fontSize: 12.5, color: Colors.grey)),
                              Text('Mahmoud Habib', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    trUi('تطبيق DeutschMeister Ultimate صُمّم بحب لمساعدة متحدثي اللغة العربية على إتقان الألمانية من A1 إلى B2 بأحدث الطرق العلمية والتفاعلية.'),
                    style: TextStyle(fontSize: 13.5, height: 1.5),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => launchUrl(
                          Uri.parse('https://www.facebook.com/share/1E1MoxMoTb/?mibextid=wwXIfr'),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.facebook, size: 18),
                        label: Text(trUi('فيسبوك')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => launchUrl(
                          Uri.parse('https://www.instagram.com/magico.o?avpt=aTFjb2pidG05b3lt&utm_source=qr'),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: Text(trUi('إنستجرام')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(const ClipboardData(text: '@MahmoudHabib2'));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(trUi('تم نسخ حساب واتساب: @MahmoudHabib2'))),
                            );
                          }
                        },
                        icon: const Icon(Icons.chat_rounded, size: 18),
                        label: Text(trUi('واتساب: @MahmoudHabib2')),
                      ),
                    ],
                  ),
                  if (widget.appState.devUnlockAll) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(trUi('🔓 وضع الاختبار مفعّل (كل المستويات والـ 48 درس مفتوحة وبدون إعلانات)'), style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            widget.appState.setDevUnlockAll(false);
                            setState(() => _devFieldVisible = false);
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('🔒 تم إغلاق وضع الاختبار والعودة للوضع العادي.'))));
                          },
                          icon: const Icon(Icons.lock_rounded, size: 16),
                          label: Text(trUi('إغلاق')),
                        ),
                      ],
                    ),
                  ] else if (kDevToolsEnabled && _devFieldVisible) ...[
                    const Divider(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: TextField(
                              controller: _devPassCtrl,
                              obscureText: true,
                              decoration: InputDecoration(
                                isDense: true,
                                labelText: trUi('رمز المطور السري'),
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () async {
                            final prefs = await SharedPreferences.getInstance();
                            final nowMs = DateTime.now().millisecondsSinceEpoch;
                            final lockUntil = prefs.getInt('dm_dev_lock_until') ?? 0;
                            if (nowMs < lockUntil) {
                              final mins = ((lockUntil - nowMs) / 60000).ceil();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(trUiFmt('⏳ تم قفل المحاولات مؤقتاً — حاول بعد {0} دقيقة.', [mins])), backgroundColor: Colors.orange),
                                );
                              }
                              return;
                            }
                            final candidate = EdgeTtsService.sha256HexUpper('DM_DEV_SALT_2026|${_devPassCtrl.text.trim()}');
                            if (candidate == '8D47BEC2678156681CEDDAD8264592CE8400813A36A8407CDC08E4FB0D86AB0D') {
                              await prefs.remove('dm_dev_fail_count');
                              await prefs.remove('dm_dev_lock_until');
                              widget.appState.setDevUnlockAll(true);
                              _devPassCtrl.clear();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(trUi('🔓 تم تفعيل وضع الاختبار!')), backgroundColor: Colors.green),
                                );
                              }
                            } else {
                              final fails = (prefs.getInt('dm_dev_fail_count') ?? 0) + 1;
                              await prefs.setInt('dm_dev_fail_count', fails);
                              if (fails >= 5) {
                                await prefs.setInt('dm_dev_lock_until', nowMs + const Duration(minutes: 10).inMilliseconds);
                                await prefs.setInt('dm_dev_fail_count', 0);
                              }
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(trUi('❌ الرمز غير صحيح.')), backgroundColor: Colors.red),
                                );
                              }
                            }
                          },
                          child: Text(trUi('فتح')),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                if (!kIsWeb && Platform.isIOS)
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: Text(trUi('خصوصية النسخة التجريبية')),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (ctx) => ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(20),
                        children: [
                          Text(trUi('المكالمات والذكاء الاصطناعي'), style: Theme.of(ctx).textTheme.titleMedium),
                          const SizedBox(height: 12),
                          Text(trUi('التسجيل الثنائي اختياري. نرسل مقطع كل دور إلى Google Gemini ونحذف الملف المؤقت بعد المعالجة أو الإلغاء. قد تستخدم إملاءات الجهاز الإنترنت. يرسل المساعد النص وسياق الدرس وقد يرسل ملخص التقدم والأخطاء إلى Gemini أو Groq أو OpenRouter حسب الإعدادات. في الوضع التلقائي قد يتغير المزوّد. تنطبق سياسات المزوّد على البيانات المرسلة.')),
                          const SizedBox(height: 12),
                          Text(trUi('تقرير المكالمة والبلاغات'), style: Theme.of(ctx).textTheme.titleMedium),
                          const SizedBox(height: 12),
                          Text(trUi('راجع النص المتعرّف عليه قبل طلب التصحيح الاختياري. لا يرسل هذا الطلب ملف التقدم. البلاغ عبر بريد iOS يعرض عنوانك للمستلم. آخر مسودة متعذرة الإرسال محفوظة بأمان وتُحذف عند فتح التطبيق أو البلاغ بعد أسبوع. يمكنك حذفها من شاشة الإبلاغ. للتواصل أو طلب حذف بريدك تواصل مع الدعم.')),
                          const SizedBox(height: 12),
                          Text(trUi('التخزين والتحكم'), style: Theme.of(ctx).textTheme.titleMedium),
                          const SizedBox(height: 12),
                          Text(trUi('تُحفظ المفاتيح في مخزن النظام الآمن. امسح المفتاح واحفظ الإعدادات لإزالته. التنزيلات في مساحة التطبيق ويمكن حذفها من مدير التنزيلات. التقدم محلي ويمكن تصفيره من الإعدادات. لإيقاف الذكاء السحابي أزل المفاتيح. لا توجد إعلانات مفعلة في نسخة iOS.')),
                          const SizedBox(height: 12),
                          const SelectableText('deutschmeistersupport@gmail.com'),
                          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(MaterialLocalizations.of(ctx).closeButtonLabel)),
                        ],
                      ),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined, color: Colors.redAccent),
                  title: Text(trUi('تصفير التقدم بالكامل'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                  onTap: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(trUi('تصفير التقدم بالكامل')),
                        content: Text(trUi('هل أنت متأكد من حذف كل التقدم والعودة للبداية؟')),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('إلغاء'))),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(trUi('تصفير')),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await widget.appState.resetProgress();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(trUi('تم تصفير التقدم بنجاح.'))),
                        );
                      }
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined, color: Color(0xFF0E9F6E)),
                  title: Text(trUi('سياسة الخصوصية (Privacy Policy)'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(trUi('عرض كيف يحمي التطبيق بياناتك وأذوناتك'), style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse('https://diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset/privacy_policy.html'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                FutureBuilder<bool>(
                  future: _privacyOptionsFuture,
                  builder: (context, snap) {
                    if (snap.data != true) return const SizedBox.shrink();
                    return Column(
                      children: [
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.ads_click_rounded, color: Color(0xFF0E9F6E)),
                          title: Text(trUi('خيارات الخصوصية والإعلانات'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          subtitle: Text(trUi('تعديل موافقتك على الإعلانات المخصصة (GDPR)'), style: TextStyle(fontSize: 12)),
                          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                          onTap: () => AdService().showPrivacyOptions(),
                        ),
                      ],
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.flag_outlined, color: Colors.deepOrange),
                  title: Text(trUi('الإبلاغ عن محتوى ذكاء اصطناعي غير مناسب'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(trUi('ابعتلنا ملاحظتك على أي رد غير دقيق أو غير مناسب'), style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                  onTap: () => AiReport.report(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.share_rounded, color: Colors.indigo),
                  title: Text(trUi('شارك التطبيق مع أصدقائك'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(trUi('ساعد غيرك يتعلم ألماني مجاناً 🇩🇪'), style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                  onTap: () {
                    Rect origin = const Rect.fromLTWH(0, 0, 100, 100);
                    final box = context.findRenderObject() as RenderBox?;
                    if (box != null && box.hasSize) {
                      origin = box.localToGlobal(Offset.zero) & box.size;
                    }
                    Share.share(
                      AppStrings.shareAppText(widget.appState.nativeLanguage),
                      sharePositionOrigin: origin,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text('DeutschMeister Ultimate • v7.6.0', style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              trUi('تدريب مستقل. النتائج تقديرية وليست شهادة.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.grey, height: 1.4),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
