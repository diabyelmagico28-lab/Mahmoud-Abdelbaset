import '../widgets/live_teacher_call_bar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';
import '../widgets/ai_report.dart';

class ArticleReaderScreen extends StatefulWidget {
  final AppState appState;

  const ArticleReaderScreen({super.key, required this.appState});

  @override
  State<ArticleReaderScreen> createState() => _ArticleReaderScreenState();
}

class _ArticleReaderScreenState extends State<ArticleReaderScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  List<Map<String, dynamic>> _starters = [];
  String _title = '';
  String _body = '';
  String _articleUrl = '';
  bool _loadingUrl = false;
  final TextEditingController _inputCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadStarters();
  }

  @override
  void dispose() {
    TtsService().stop();
    _callCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStarters() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_v52.json', lang: AppStrings.currentLang);
    final d = jsonDecode(raw) as Map<String, dynamic>;
    final list = (d['starterArticles'] as List<dynamic>).cast<Map<String, dynamic>>();
    if (!mounted) return;
    setState(() {
      _starters = list;
      if (list.isNotEmpty) {
        _title = list.first['title'].toString();
        _body = list.first['body'].toString();
      }
    });
  }

  Future<void> _fetchLiveDwNews() async {
    setState(() => _loadingUrl = true);
    try {
      final resp = await http.get(Uri.parse('https://rss.dw.com/xml/rss-de-all')).timeout(const Duration(seconds: 15));
      if (resp.statusCode == 200) {
        final xml = utf8.decode(resp.bodyBytes, allowMalformed: true);
        final items = RegExp(r'<item>([\s\S]*?)</item>').allMatches(xml).take(6).toList();
        final fetched = <Map<String, dynamic>>[];
        for (final m in items) {
          final block = m.group(1) ?? '';
          final tM = RegExp(r'<title>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</title>').firstMatch(block);
          final dM = RegExp(r'<description>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</description>').firstMatch(block);
          final lM = RegExp(r'<link>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</link>').firstMatch(block);
          final title = (tM?.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
          final desc = (dM?.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
          final link = (lM?.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
          if (title.isNotEmpty && desc.isNotEmpty) {
            fetched.add({
              'level': 'DW',
              'title': title,
              'source': 'Deutsche Welle Live',
              'url': link,
              'body': '$title.\n\n$desc',
            });
          }
        }
        if (fetched.isNotEmpty && mounted) {
          setState(() {
            _starters = [...fetched, ..._starters.where((e) => e['level'] != 'DW')];
            _title = fetched.first['title'].toString();
            _body = fetched.first['body'].toString();
            _articleUrl = (fetched.first['url'] ?? '').toString();
          });
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUiFmt('🌐 تم تحميل {0} أخبار ألمانية حية من DW!', [fetched.length]))));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر جلب أخبار DW الآن — تأكد من الاتصال بالإنترنت.'))));
      }
    } finally {
      if (mounted) setState(() => _loadingUrl = false);
    }
  }

  Future<void> _importFromInput() async {
    final txt = _inputCtrl.text.trim();
    if (txt.isEmpty) return;
    if (txt.startsWith('http://') || txt.startsWith('https://')) {
      final secureUrl = txt.startsWith('http://') ? 'https://${txt.substring(7)}' : txt;
      setState(() => _loadingUrl = true);
      try {
        final resp = await http.get(Uri.parse(secureUrl)).timeout(const Duration(seconds: 15));
        if (resp.statusCode == 200) {
          final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
          final pMatches = RegExp(r'<p[^>]*>([\s\S]*?)</p>', caseSensitive: false).allMatches(html);
          final paragraphs = pMatches
              .map((m) => m.group(1)!.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim())
              .where((p) => p.length > 40)
              .take(18)
              .toList();
          if (paragraphs.isNotEmpty) {
            if (!mounted) return;
            setState(() {
              _title = trUi('مقال مستورد من الرابط');
              _body = paragraphs.join('\n\n');
              _articleUrl = secureUrl;
            });
          } else {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('الموقع منع سحب النص تلقائياً — انسخ نص المقال والصقه هنا مباشرة.'))));
          }
        }
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر فتح الرابط — الصق نص المقال الألماني مباشرة هنا.'))));
      } finally {
        if (mounted) setState(() => _loadingUrl = false);
      }
    } else {
      setState(() {
        _title = trUi('نص ألماني مخصص');
        _body = txt;
        _articleUrl = '';
      });
    }
  }

  void _tapWord(String rawWord) {
    final clean = rawWord.replaceAll(RegExp(r'[^A-Za-zÄÖÜäöüß-]'), '');
    if (clean.isEmpty) return;
    TtsService().speak(clean);
    final match = widget.appState.allVocab.where((v) => v.word.toLowerCase() == clean.toLowerCase()).toList();
    final arMeaning = match.isNotEmpty ? '${match.first.article} ${match.first.word} = ${match.first.arabic}'.trim() : trUi('كلمة ألمانية من المقال');

    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(clean, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(clean)),
              ],
            ),
            const SizedBox(height: 6),
            Text(arMeaning, style: const TextStyle(fontSize: 15.5)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      widget.appState.addSentenceToSrs(clean, arMeaning);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUiFmt('⭐ تم حفظ "{0}" في المراجعة اليومية (SRS)!', [clean]))));
                    },
                    icon: const Icon(Icons.star_rounded),
                    label: Text(trUi('حفظ في SRS')),
                  ),
                ),
                if (widget.appState.hasAnyAiKey) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        try {
                          final exp = await widget.appState.askAi(
                            mode: GeminiTutorMode.explain,
                            userText: trUiFmt('اشرح معنى الكلمة الألمانية "{0}" وأداتها ومثال قصير في سطرين فقط.', [clean]),
                          );
                          if (mounted) {
                            showDialog(
                              context: context,
                              builder: (dCtx) => AlertDialog(
                                title: Text(clean),
                                content: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(exp),
                                      const SizedBox(height: 6),
                                      AiReportButton(text: exp, onHide: () => Navigator.pop(dCtx)),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(trUiFmt('تعذر الاتصال بالمدرب: {0}', [e]))),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: Text(trUi('شرح بالـ AI')),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = _body.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('قارئ الأخبار والمقالات الألمانية 📰')),
        actions: [
          IconButton(
            tooltip: trUi('أخبار ألمانية حية اليوم (DW)'),
            icon: const Icon(Icons.public_rounded),
            onPressed: _loadingUrl ? null : _fetchLiveDwNews,
          ),
          IconButton(
            tooltip: trUi('قراءة المقال بالصوت'),
            icon: const Icon(Icons.volume_up_rounded),
            onPressed: () => TtsService().speak(_body),
          ),
          if (_articleUrl.startsWith('https://'))
            IconButton(
              tooltip: trUi('فتح المصدر الأصلي'),
              icon: const Icon(Icons.open_in_new_rounded),
              onPressed: () => launchUrl(Uri.parse(_articleUrl), mode: LaunchMode.externalApplication),
            ),
          LiveTeacherCallAction(controller: _callCtrl),
        ],
      ),
      body: LiveTeacherCallHost(
        appState: widget.appState,
        controller: _callCtrl,
        contextProvider: () => trUiFmt('قارئ الأخبار والمقالات الألمانية (DW). عنوان المقال: {0}. مقتطف: {1}', [_title, _body.length > 350 ? _body.substring(0, 350) : _body]),
        child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputCtrl,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: trUi('الصق رابط مقال ألماني أو نص ألماني مباشر...'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _loadingUrl ? null : _importFromInput,
                child: _loadingUrl ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(trUi('فتح')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _starters.map((a) => Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text('${a['level']}: ${a['title'].toString().split(' ').take(3).join(' ')}...'),
                      selected: _title == a['title'],
                      onSelected: (_) => setState(() {
                        _title = a['title'].toString();
                        _body = a['body'].toString();
                      }),
                    ),
                  )).toList(),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 17.5 * widget.appState.readingFontScale, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(trUi('💡 اضغط على أي كلمة ألمانية لسماعها وترجمتها وحفظها في الـ SRS'), style: TextStyle(fontSize: 12, color: Colors.teal)),
                  const Divider(height: 20),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 6,
                      children: words.map((w) => InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _tapWord(w),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                              child: Text(w, style: TextStyle(fontSize: 16.5 * widget.appState.readingFontScale, height: 1.5)),
                            ),
                          )).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
