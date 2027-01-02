import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_mailer/flutter_mailer.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/app_strings.dart';

class AiReport {
  static const String supportEmail = 'deutschmeistersupport@gmail.com';
  static const vault = FlutterSecureStorage();
  static const draftKey = 'dm_report_draft_v2';

  static Future<Map<String, dynamic>?> draft() async {
    try {
      final data = await vault.read(key: draftKey);
      if (data == null) return null;
      final row = jsonDecode(data) as Map<String, dynamic>;
      if (DateTime.now().isBefore(DateTime.parse(row['expires']))) return row;
      await vault.delete(key: draftKey);
    } catch (_) {}
    return null;
  }

  static String preview(String text) =>
      String.fromCharCodes(text.runes.take(1200)).replaceAll(
          RegExp(r'(?:AIza[\w-]{20,}|sk-[\w-]{10,}|[\w.+-]+@[\w.-]+\.\w+)'),
          '[…]');

  static Future<void> report(BuildContext context,
      {String aiText = '', VoidCallback? onHide}) async {
    final prior = await draft();
    if (!context.mounted) return;
    final input = TextEditingController(text: preview(aiText));
    var reason = 'inaccurate';
    var busy = false;
    var status = '';
    var hide = true;
    final reasons = {
      'inaccurate': trUi('معلومة أو ترجمة غير دقيقة'),
      'inappropriate': trUi('محتوى غير مناسب أو مسيء'),
      'other': trUi('مشكلة تقنية أو سبب آخر'),
    };
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              Future<void> submit() async {
                if (busy) return;
                update(() => busy = true);
                final body = preview(input.text.trim());
                var sent = false;
                var saved = false;
                final subject = 'DeutschMeister AI report · $reason';
                try {
                  if (Platform.isIOS) {
                    if (await FlutterMailer.canSendMail()) {
                      final result = await FlutterMailer.send(MailOptions(
                          recipients: [supportEmail],
                          subject: subject,
                          body: body,
                          isHTML: false));
                      sent = result == MailerResponse.sent;
                      if (result == MailerResponse.cancelled ||
                          result == MailerResponse.saved) {
                        if (ctx.mounted) {
                          update(() {
                            busy = false;
                            status = result == MailerResponse.saved
                                ? trUi('حُفظ في مسودات البريد ولم يُرسل')
                                : trUi('لم يُرسل البلاغ');
                          });
                        }
                        return;
                      }
                    }
                  } else if (Platform.isAndroid) {
                    try {
                      final result = await FlutterMailer.send(MailOptions(
                          recipients: [supportEmail],
                          subject: subject,
                          body: body,
                          isHTML: false));
                      sent = result == MailerResponse.android ||
                          result == MailerResponse.sent;
                    } catch (_) {
                      final mailUri = Uri(
                        scheme: 'mailto',
                        path: supportEmail,
                        queryParameters: {'subject': subject, 'body': body},
                      );
                      sent = await launchUrl(mailUri,
                          mode: LaunchMode.externalApplication);
                    }
                  }
                } catch (_) {}
                try {
                  if (sent) {
                    if (prior != null && prior['body'] == body)
                      await vault.delete(key: draftKey);
                  } else {
                    await vault.write(
                        key: draftKey,
                        value: jsonEncode({
                          'reason': reason,
                          'body': body,
                          'expires': DateTime.now()
                              .add(const Duration(days: 7))
                              .toIso8601String()
                        }));
                    saved = true;
                  }
                } catch (_) {}
                if (!ctx.mounted) return;
                final msg = sent
                    ? trUi('تم تسليم البلاغ لتطبيق البريد')
                    : saved
                        ? trUi(
                            'لم يُرسل. حُفظت مسودة آمنة. اضبط البريد وحاول مجددًا.')
                        : trUi('تعذر حفظ البلاغ أو إرساله');
                if (sent || saved) {
                  if (hide) onHide?.call();
                  Navigator.pop(ctx);
                  if (context.mounted)
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(msg)));
                } else {
                  update(() {
                    busy = false;
                    status = msg;
                  });
                }
              }

              return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                      18, 16, 18, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(trUi('الإبلاغ عن رد الذكاء الاصطناعي'),
                            style: Theme.of(ctx).textTheme.titleLarge),
                        Text(supportEmail),
                        Text(trUi(
                            'راجع النص واحذف أي بيانات شخصية. يظهر بريدك للمستلم. عند التعذر نحتفظ بآخر مسودة فقط لمدة ٧ أيام.')),
                        if (prior != null)
                          Wrap(children: [
                            TextButton(
                                onPressed: busy
                                    ? null
                                    : () => update(() {
                                          input.text = prior['body'];
                                          reason = prior['reason'];
                                        }),
                                child: Text(trUi('استعادة المسودة'))),
                            TextButton(
                                onPressed: busy
                                    ? null
                                    : () async {
                                        try {
                                          await vault.delete(key: draftKey);
                                          if (ctx.mounted) Navigator.pop(ctx);
                                        } catch (_) {
                                          if (ctx.mounted)
                                            update(() => status =
                                                trUi('تعذر إكمال العملية'));
                                        }
                                      },
                                child: Text(trUi('حذف المسودة'))),
                          ]),
                        Wrap(spacing: 6, children: [
                          for (final e in reasons.entries)
                            ChoiceChip(
                                label: Text(e.value),
                                selected: reason == e.key,
                                onSelected: busy
                                    ? null
                                    : (_) => update(() => reason = e.key))
                        ]),
                        TextField(
                            controller: input,
                            enabled: !busy,
                            maxLength: 1200,
                            minLines: 2,
                            maxLines: 5),
                        if (onHide != null)
                          SwitchListTile(
                              title: Text(trUi('إخفاء الرد')),
                              value: hide,
                              onChanged: (v) => update(() => hide = v)),
                        if (status.isNotEmpty) Text(status),
                        FilledButton.icon(
                            onPressed: busy ? null : submit,
                            icon: const Icon(Icons.mail_outline),
                            label: Text(trUi('معاينة في البريد'))),
                      ]));
            }));
    } finally {
      input.dispose();
    }
  }
}

class AiReportButton extends StatelessWidget {
  final String text;
  final VoidCallback? onHide;
  const AiReportButton({super.key, required this.text, this.onHide});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
          minimumSize: const Size(0, 30),
          foregroundColor: Colors.grey.shade600,
          textStyle: const TextStyle(fontSize: 11.5),
        ),
        onPressed: () => AiReport.report(context, aiText: text, onHide: onHide),
        icon: const Icon(Icons.flag_outlined, size: 15),
        label: Text(trUi('إبلاغ عن هذا الرد')),
      ),
    );
  }
}
