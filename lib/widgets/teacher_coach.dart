import 'pronunciation_drill.dart';
import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../state/app_state.dart';

class TeacherCoach extends StatelessWidget {
  final AppState state;
  final String level;
  final ValueChanged<int> onStep;
  const TeacherCoach(
      {super.key,
      required this.state,
      required this.level,
      required this.onStep});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final minutes = state.memory
            .plan(level, state.dailyGoalMinutes, state.todayMinutes);
        final titles = [
          trUi('مراجعة الكلمات'),
          trUi('دراسة الدرس'),
          trUi('تمارين الدرس'),
          trUi('تدريب النطق')
        ];
        final history = state.memory.history(level);
        final practice = state.memory.pronunciationReview(level);
        final scores = state.memory.skills(level);
        final names = {
          'vocab': trUi('المفردات'),
          'grammar': trUi('القواعد'),
          'listening': trUi('الاستماع'),
          'reading': trUi('القراءة'),
          'pronunciation': trUi('تدريب النطق'),
          'dialogue': trUi('الحوار')
        };
        final theme = Theme.of(context);
        final rule = state.grammarReview(level);
        return Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(trUi('خطة المدرس اليوم'),
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (!minutes.any((v) => v > 0))
                        Text(trUi('حققت هدف اليوم')),
                      Wrap(spacing: 6, children: [
                        for (int i = 0; i < 4; i++)
                          if (minutes[i] > 0)
                            ActionChip(
                                label: Text(trUiFmt(
                                    '{0} د · {1}', [minutes[i], titles[i]])),
                                onPressed: () => onStep(i)),
                      ]),
                      if (practice.isNotEmpty) ...[
                        Text(trUi('كلمات تحتاج تدريبًا')),
                        Wrap(spacing: 6, children: [
                          for (final word in practice.take(5))
                            ActionChip(
                                avatar: const Icon(Icons.mic),
                                label: Text(word),
                                onPressed: () => PronunciationDrill.open(
                                    context, state, level, word))
                        ]),
                      ],
                      if (rule != null)
                        TextButton.icon(
                            icon: const Icon(Icons.school_outlined),
                            label: Text(trUiFmt('راجع القاعدة · أخطأت {0} مرة',
                                [state.mistakeCounts[rule.id] ?? 1])),
                            onPressed: () {
                              String? chosen;
                              showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  builder: (ctx) => StatefulBuilder(
                                      builder: (ctx, change) =>
                                          SingleChildScrollView(
                                              padding: const EdgeInsets.all(20),
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(rule.question,
                                                        style: theme.textTheme
                                                            .titleMedium),
                                                    for (final option
                                                        in rule.options)
                                                      OutlinedButton(
                                                          onPressed:
                                                              chosen != null
                                                                  ? null
                                                                  : () {
                                                                      if (chosen !=
                                                                          null) {
                                                                        return;
                                                                      }
                                                                      change(() =>
                                                                          chosen =
                                                                              option);
                                                                      if (option ==
                                                                          rule.answer) {
                                                                        state.clearMistake(
                                                                            rule.id);
                                                                      } else {
                                                                        state.recordMistake(
                                                                            rule.id);
                                                                      }
                                                                    },
                                                          child: Text(option)),
                                                    if (chosen != null) ...[
                                                      Text(chosen == rule.answer
                                                          ? trUi('إجابة صحيحة')
                                                          : trUiFmt(
                                                              'الإجابة الصحيحة · {0}',
                                                              [rule.answer])),
                                                      Text(rule.explanation),
                                                    ],
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.pop(ctx),
                                                        child: Text(
                                                            trUi('إغلاق'))),
                                                  ]))));
                            }),
                      ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(bottom: 8),
                          title: Text(trUi('خريطة المهارات')),
                          subtitle: Text(trUi(
                              'الإجابات الصحيحة من إجمالي المحاولات خلال 14 يومًا')),
                          children: [
                            if (scores.isEmpty)
                              Text(trUi('أجب عن تمرين لتظهر نتائجك هنا')),
                            for (final row in scores.entries)
                              Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Column(children: [
                                    Row(children: [
                                      Expanded(child: Text(names[row.key]!)),
                                      Text('${row.value.$1} / ${row.value.$2}',
                                          textDirection: TextDirection.ltr)
                                    ]),
                                    const SizedBox(height: 6),
                                    LinearProgressIndicator(
                                        value: row.value.$1 / row.value.$2,
                                        minHeight: 6,
                                        borderRadius: BorderRadius.circular(5),
                                        semanticsLabel: names[row.key]),
                                  ])),
                          ]),
                      if (history.isNotEmpty)
                        ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text(trUiFmt('سجل التعلّم · {0}', [level])),
                            subtitle: Text(trUi('آخر 60 يوم نشاط على الجهاز')),
                            children: [
                              for (final d in history)
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(d.day,
                                        textDirection: TextDirection.ltr),
                                    subtitle: Text([
                                      if (d.tries > 0)
                                        trUiFmt('إجابات صحيحة {0} من {1}',
                                            [d.hits, d.tries]),
                                      if (d.calls > 0)
                                        trUiFmt('مكالمات {0} · مشاركات {1}',
                                            [d.calls, d.turns]),
                                    ].join(' · '))),
                            ]),
                    ])));
      });
}
