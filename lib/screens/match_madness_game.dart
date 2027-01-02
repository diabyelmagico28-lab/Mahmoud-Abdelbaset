import 'dart:math';
import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class MatchMadnessGame extends StatefulWidget {
  final AppState appState;

  const MatchMadnessGame({super.key, required this.appState});

  @override
  State<MatchMadnessGame> createState() => _MatchMadnessGameState();
}

class _MatchMadnessGameState extends State<MatchMadnessGame> {
  final Random _rng = Random();
  List<VocabItem> _leftItems = [];
  List<VocabItem> _rightItems = [];
  final Set<String> _matchedIds = {};
  String? _selectedLeftId;
  String? _selectedRightId;
  int _roundsCompleted = 0;
  late String _selectedLevel;

  @override
  void initState() {
    super.initState();
    _selectedLevel = widget.appState.activeLevel;
    _loadRound();
  }

  void _loadRound() {
    final filtered = _selectedLevel == 'ALL'
        ? widget.appState.allVocab
        : widget.appState.allVocab.where((v) => v.level == _selectedLevel).toList();
    final pool = List<VocabItem>.from(filtered.isNotEmpty ? filtered : widget.appState.allVocab)..shuffle(_rng);
    final chosen = pool.take(5).toList();
    setState(() {
      _leftItems = List<VocabItem>.from(chosen);
      _rightItems = List<VocabItem>.from(chosen)..shuffle(_rng);
      _matchedIds.clear();
      _selectedLeftId = null;
      _selectedRightId = null;
    });
  }

  void _tryMatch() {
    if (_selectedLeftId == null || _selectedRightId == null) return;
    if (_selectedLeftId == _selectedRightId) {
      SoundService().playCorrect();
      setState(() {
        _matchedIds.add(_selectedLeftId!);
        _selectedLeftId = null;
        _selectedRightId = null;
      });
      if (_matchedIds.length == _leftItems.length) {
        SoundService().playLevelUp();
        widget.appState.addXp(25);
        setState(() => _roundsCompleted++);
        Future.delayed(const Duration(milliseconds: 650), () {
          if (mounted) _loadRound();
        });
      }
    } else {
      SoundService().playWrong();
      setState(() {
        _selectedLeftId = null;
        _selectedRightId = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('لعبة توصيل الأزواج')),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(child: Text(trUiFmt('الجولات: {0}', [_roundsCompleted]), style: const TextStyle(fontWeight: FontWeight.bold))),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2', 'ALL'].map((lvl) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(lvl == 'ALL' ? trUi('الكل') : lvl),
                      selected: _selectedLevel == lvl,
                      onSelected: (_) {
                        setState(() => _selectedLevel = lvl);
                        _loadRound();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            Text(trUi('وصّل كل كلمة ألمانية بمعناها العربي الصحيح (+25 XP لكل جولة)'),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
            const SizedBox(height: 16),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: ListView(
                      children: _leftItems.map((item) {
                        final matched = _matchedIds.contains(item.id);
                        final selected = _selectedLeftId == item.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: matched
                                ? null
                                : () {
                                    TtsService().speak(item.fullGerman);
                                    setState(() => _selectedLeftId = item.id);
                                    _tryMatch();
                                  },
                            child: AnimatedOpacity(
                              opacity: matched ? 0.28 : 1.0,
                              duration: const Duration(milliseconds: 220),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Theme.of(context).colorScheme.primaryContainer
                                      : Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected ? Theme.of(context).colorScheme.primary : Colors.grey.shade400,
                                    width: selected ? 2 : 1,
                                  ),
                                ),
                                child: GermanText(
                                  item.fullGerman,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ListView(
                      children: _rightItems.map((item) {
                        final matched = _matchedIds.contains(item.id);
                        final selected = _selectedRightId == item.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: matched
                                ? null
                                : () {
                                    setState(() => _selectedRightId = item.id);
                                    _tryMatch();
                                  },
                            child: AnimatedOpacity(
                              opacity: matched ? 0.28 : 1.0,
                              duration: const Duration(milliseconds: 220),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.amber.withOpacity(0.25)
                                      : Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected ? Colors.amber.shade700 : Colors.grey.shade400,
                                    width: selected ? 2 : 1,
                                  ),
                                ),
                                child: Text(
                                  item.arabic,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: _loadRound,
              icon: const Icon(Icons.shuffle),
              label: Text(trUi('جولة جديدة')),
            ),
          ],
        ),
      ),
    );
  }
}
