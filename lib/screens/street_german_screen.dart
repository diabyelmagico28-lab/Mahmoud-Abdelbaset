import '../services/ad_service.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import 'package:flutter/services.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../widgets/live_teacher_call_bar.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class StreetGermanScreen extends StatefulWidget {
  final AppState appState;

  const StreetGermanScreen({super.key, required this.appState});

  @override
  State<StreetGermanScreen> createState() => _StreetGermanScreenState();
}

class _StreetGermanScreenState extends State<StreetGermanScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  List<Map<String, dynamic>> _items = [];
  String _lvl = 'ALL';
  String _q = '';
  String? _speakingText;
  bool _downloadingPack = false;
  bool _cancelDownload = false;
  int _dlDone = 0;
  int _dlTotal = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancelDownload = true;
    _callCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_v52.json', lang: AppStrings.currentLang);
    final d = jsonDecode(raw) as Map<String, dynamic>;
    if (!mounted) return;
    setState(() => _items = (d['streetGerman'] as List<dynamic>).cast<Map<String, dynamic>>());
  }

  Future<void> _speakPhrase(String phrase, {required bool neural}) async {
    setState(() => _speakingText = phrase);
    await TtsService().speak(phrase, forceNeural: neural);
    if (mounted && _speakingText == phrase) {
      setState(() => _speakingText = null);
    }
  }

  Future<void> _downloadStreetOfflinePack() async {
    if (_downloadingPack || _items.isEmpty) return;
    setState(() {
      _downloadingPack = true;
      _cancelDownload = false;
      _dlDone = 0;
      _dlTotal = _items.length;
    });
    int okCount = 0;
    for (int i = 0; i < _items.length; i++) {
      if (_cancelDownload || !mounted) break;
      final phrase = _items[i]['street'].toString();
      final ok = await TtsService().preCacheGermanPhrase(phrase);
      if (ok) okCount++;
      if (mounted) setState(() => _dlDone = i + 1);
      await Future.delayed(const Duration(milliseconds: 120));
    }
    if (!mounted) return;
    setState(() => _downloadingPack = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_cancelDownload
            ? trUiFmt('تم إيقاف التحميل (تم حفظ {0} جملة أوفلاين).', [okCount])
            : trUiFmt('✅ تم تحميل {0} من {1} جملة من ألماني الشارع للأوفلاين!', [okCount, _items.length])),
      ),
    );
  }

  String _buildCallContext() {
    final sample = _items.take(6).map((e) => '${e['street']} (${e['book']}) = ${e['ar']}').join(' | ');
    return trUiFmt('شاشة: فك شفرة ألماني الشارع (Umgangssprache) — المستوى المختار: {0}. أمثلة ظاهرة: {1}', [_lvl, sample]);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _items.where((it) {
      if (_lvl != 'ALL' && it['level'] != _lvl) return false;
      if (_q.trim().isNotEmpty && !it.toString().toLowerCase().contains(_q.trim().toLowerCase())) return false;
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('فك شفرة ألماني الشارع 🗣️')),
        actions: [
          IconButton(
            tooltip: _downloadingPack ? trUi('إلغاء التحميل') : trUi('تحميل الـ 40 صوت للأوفلاين'),
            icon: Icon(_downloadingPack ? Icons.close_rounded : Icons.download_for_offline_rounded),
            onPressed: _downloadingPack ? () => _cancelDownload = true : _downloadStreetOfflinePack,
          ),
          LiveTeacherCallAction(controller: _callCtrl),
        ],
      ),
      bottomNavigationBar: AdBannerSlot(appState: widget.appState),
      body: LiveTeacherCallHost(
        appState: widget.appState,
        controller: _callCtrl,
        contextProvider: _buildCallContext,
        child: Column(
          children: [
            if (_downloadingPack)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                color: Colors.teal.withOpacity(0.12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.downloading_rounded, size: 18, color: Colors.teal),
                        const SizedBox(width: 8),
                        Expanded(child: Text(trUiFmt('جاري تحميل أصوات ألماني الشارع البشرية للأوفلاين ({0} / {1})...', [_dlDone, _dlTotal]), style: const TextStyle(fontSize: 12.5))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: _dlTotal > 0 ? _dlDone / _dlTotal : null, color: Colors.teal),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: trUi('ابحث في 40 اختصار وتعبيرات الشارع الألماني...'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                children: ['ALL', 'A2', 'B1', 'B2'].map((l) => Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(l == 'ALL' ? trUiFmt('الكل ({0})', [_items.length]) : l),
                        selected: _lvl == l,
                        onSelected: (_) => setState(() => _lvl = l),
                      ),
                    )).toList(),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final it = filtered[i];
                  final bookText = it['book'].toString();
                  final streetText = it['street'].toString();
                  final isSpeakingStreet = _speakingText == streetText;
                  final isSpeakingBook = _speakingText == bookText;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Chip(label: Text(it['level'].toString(), style: TextStyle(color: ArticleColors.levelColor(it['level'].toString()), fontWeight: FontWeight.bold, fontSize: 11.5))),
                              const Spacer(),
                              IconButton(
                                tooltip: trUi('أضف للـ SRS'),
                                icon: const Icon(Icons.star_border_rounded, color: Colors.amber),
                                onPressed: () {
                                  widget.appState.addSentenceToSrs(streetText, '${it['ar']} (${trUi('الأصل')}: $bookText)', level: it['level'].toString());
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('⭐ أُضيفت لبطاقات المراجعة (SRS)!'))));
                                },
                              ),
                              IconButton(
                                tooltip: trUi('اسمع نطق الشارع بالصوت البشري'),
                                icon: isSpeakingStreet
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.teal))
                                    : const Icon(Icons.volume_up_rounded, color: Colors.teal),
                                onPressed: () => _speakPhrase(streetText, neural: true),
                              ),
                            ],
                          ),
                          // Book German (tappable for comparison)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _speakPhrase(bookText, neural: true),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(trUiFmt('📖 الكتاب: {0}', [bookText]), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 14, color: Colors.grey)),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(isSpeakingBook ? Icons.graphic_eq_rounded : Icons.volume_up_outlined, size: 16, color: Colors.grey),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Street German (tappable — auto Neural TTS!)
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _speakPhrase(streetText, neural: true),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.teal.withOpacity(0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.teal.withOpacity(0.35)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(trUiFmt('🗣️ الشارع: {0}', [streetText]), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold, color: Colors.teal)),
                                  ),
                                  const SizedBox(width: 8),
                                  isSpeakingStreet
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.teal))
                                      : const Icon(Icons.record_voice_over_rounded, size: 19, color: Colors.teal),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(it['ar'].toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                          const SizedBox(height: 4),
                          Text('💡 ${it['note']}', style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context))),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
