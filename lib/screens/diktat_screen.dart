import 'package:flutter/material.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';

class DiktatScreen extends StatefulWidget {
  final AppState appState;

  const DiktatScreen({super.key, required this.appState});

  @override
  State<DiktatScreen> createState() => _DiktatScreenState();
}

class _DiktatScreenState extends State<DiktatScreen> {
  late String _level;
  int _idx = 0;
  final TextEditingController _ctrl = TextEditingController();
  bool _checked = false;
  List<Map<String, dynamic>> _diff = [];
  bool _allRight = false;
  bool _rewardedCurrent = false;

  @override
  void initState() {
    super.initState();
    _level = widget.appState.activeLevel;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  List<DiktatSentence> get _items {
    final all = widget.appState.extraData?.diktatSentences ?? [];
    final filt = all.where((e) => e.level == _level).toList();
    return filt.isNotEmpty ? filt : all;
  }

  String _stripPunct(String s) => s.replaceAll(RegExp(r'[.,!?;:„“"()]'), '').trim();

  void _check(DiktatSentence item) {
    final expected = item.de.split(RegExp(r'\s+')).map(_stripPunct).where((e) => e.isNotEmpty).toList();
    final typed = _ctrl.text.trim().split(RegExp(r'\s+')).map(_stripPunct).where((e) => e.isNotEmpty).toList();

    final results = <Map<String, dynamic>>[];
    int exactMatches = 0;
    for (int i = 0; i < expected.length; i++) {
      final exp = expected[i];
      final got = i < typed.length ? typed[i] : '';
      final exact = exp == got;
      final caseOnly = !exact && exp.toLowerCase() == got.toLowerCase();
      if (exact) exactMatches++;
      results.add({'exp': exp, 'got': got, 'exact': exact, 'caseOnly': caseOnly});
    }

    final ok = expected.isNotEmpty && exactMatches == expected.length;
    setState(() {
      _checked = true;
      _diff = results;
      _allRight = ok;
    });
    if (ok) {
      SoundService().playCorrect();
      if (!_rewardedCurrent) {
        _rewardedCurrent = true;
        widget.appState.addXp(25, addMinutes: 1);
      }
    } else {
      SoundService().playWrong();
    }
  }

  void _insertChar(String ch) {
    final text = _ctrl.text;
    final sel = _ctrl.selection;
    final pos = sel.isValid ? sel.start : text.length;
    final newText = text.substring(0, pos) + ch + text.substring(pos);
    _ctrl.value = TextEditingValue(text: newText, selection: TextSelection.collapsed(offset: pos + ch.length));
  }

  @override
  Widget build(BuildContext context) {
    final list = _items;
    final item = list.isNotEmpty ? list[_idx % list.length] : null;

    return Scaffold(
      appBar: AppBar(title: Text(trUi('تدريب الإملاء بالاستماع (Diktat)'))),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((l) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(l),
                    selected: _level == l,
                    onSelected: (_) => setState(() {
                      _level = l;
                      _idx = 0;
                      _ctrl.clear();
                      _checked = false;
                      _diff = [];
                      _rewardedCurrent = false;
                    }),
                  ),
                )).toList(),
          ),
          const SizedBox(height: 14),
          if (item == null)
            Center(child: Text(trUi('لا توجد جمل إملاء متاحة.')))
          else ...[
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Text(trUiFmt('الجملة {0} من {1} • {2}', [(_idx % list.length) + 1, list.length, item.level]),
                        style: TextStyle(color: Colors.grey.shade600, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Chip(label: Text(trUiFmt('التركيز: {0}', [item.focusAr]))),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => TtsService().speak(item.de),
                          icon: const Icon(Icons.volume_up_rounded),
                          label: Text(trUi('استمع بسرعة عادية')),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => TtsService().speak(item.de, slow: true),
                          icon: const Icon(Icons.slow_motion_video_rounded),
                          label: Text(trUi('استمع ببطء')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _ctrl,
                      maxLines: 3,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        hintText: trUi('اكتب الجملة الألمانية التي سمعتها بدقة (انتبه للـ Umlauts والكابيتال)...'),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      alignment: WrapAlignment.center,
                      children: ['ä', 'ö', 'ü', 'ß', 'Ä', 'Ö', 'Ü'].map((ch) => ActionChip(
                            label: Text(ch, style: const TextStyle(fontWeight: FontWeight.bold)),
                            onPressed: () => _insertChar(ch),
                          )).toList(),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _check(item),
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text(trUi('صحّح الإملاء كلمة بكلمة')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_checked) ...[
              const SizedBox(height: 14),
              Card(
                color: (_allRight ? Colors.green : Colors.orange).withOpacity(0.1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _allRight ? trUi('🎉 ممتاز! إملاء صحيح 100% (+25 XP)') : trUi('🔍 راجع الكلمات المعلّمة بالأحمر أو البرتقالي (الكابيتال):'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _diff.map((d) {
                            final exact = d['exact'] as bool;
                            final caseOnly = d['caseOnly'] as bool;
                            final color = exact ? Colors.green : (caseOnly ? Colors.orange : Colors.red);
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: color),
                              ),
                              child: Text(
                                exact ? d['exp'] as String : '${d['exp']} (${(d['got'] as String).isEmpty ? trUi('ناقص') : d['got']})',
                                style: TextStyle(fontWeight: FontWeight.bold, color: color.shade800),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const Divider(height: 20),
                      Text(trUiFmt('المعنى بالعربية: {0}', [item.ar]), style: const TextStyle(fontSize: 14)),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => setState(() {
                            _idx = (_idx + 1) % list.length;
                            _ctrl.clear();
                            _checked = false;
                            _diff = [];
                            _rewardedCurrent = false;
                          }),
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: Text(trUi('الجملة التالية')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
