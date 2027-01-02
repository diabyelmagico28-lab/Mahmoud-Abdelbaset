import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../services/app_strings.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart';
import 'ai_report.dart';

/// Clean ChatGPT-style Markdown & Arabic/German bidirectional text renderer.
/// No external packages required.
class DmMarkdownText extends StatelessWidget {
  final String text;
  final TextStyle? baseStyle;
  final Color? boldColor;
  final bool selectable;

  const DmMarkdownText({
    super.key,
    required this.text,
    this.baseStyle,
    this.boldColor,
    this.selectable = true,
  });

  static final RegExp _arabicRe = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _latinRunRe = RegExp(
    r'[A-Za-zÄÖÜäöüß][A-Za-zÄÖÜäöüß0-9\s,.;:!?\-\(\)\/\+]*[A-Za-zÄÖÜäöüß0-9\.\!\?]|[A-Za-zÄÖÜäöüß0-9]{2,}',
  );
  static final RegExp _inlineRe = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');

  /// Isolates Latin/German spans inside Arabic lines so punctuation like `A1.` or `=` never flips.
  static String _isolateBidi(String line) {
    if (!_arabicRe.hasMatch(line)) return line;
    return line.replaceAllMapped(_latinRunRe, (m) => '\u2066${m.group(0)}\u2069');
  }

  TextDirection _lineDirection(String line) {
    final arCount = _arabicRe.allMatches(line).length;
    if (arCount > 0) return TextDirection.rtl;
    if (RegExp(r'[A-Za-zÄÖÜäöüß]').hasMatch(line)) return TextDirection.ltr;
    return AppStrings.textDirection(AppStrings.currentLang);
  }

  List<InlineSpan> _parseInline(String raw, TextStyle style, Color boldClr, Color codeBg) {
    final spans = <InlineSpan>[];
    int last = 0;
    for (final m in _inlineRe.allMatches(raw)) {
      if (m.start > last) {
        spans.add(TextSpan(text: _isolateBidi(raw.substring(last, m.start)), style: style));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('**') && tok.endsWith('**') && tok.length > 4) {
        final inner = tok.substring(2, tok.length - 2);
        spans.add(TextSpan(
          text: _isolateBidi(inner),
          style: style.copyWith(fontWeight: FontWeight.w700, color: boldClr),
        ));
      } else if (tok.startsWith('`') && tok.endsWith('`') && tok.length > 2) {
        final inner = tok.substring(1, tok.length - 1);
        spans.add(TextSpan(
          text: '\u2066$inner\u2069',
          style: style.copyWith(
            fontFamily: 'monospace',
            fontSize: (style.fontSize ?? 16.2) - 1,
            backgroundColor: codeBg,
            fontWeight: FontWeight.w600,
          ),
        ));
      }
      last = m.end;
    }
    if (last < raw.length) {
      spans.add(TextSpan(text: _isolateBidi(raw.substring(last)), style: style));
    }
    return spans;
  }

  Widget _buildRichText(String content, TextStyle style, Color boldClr, Color codeBg, TextDirection dir) {
    final span = TextSpan(children: _parseInline(content, style, boldClr, codeBg));
    if (selectable) {
      return SelectableText.rich(span, textDirection: dir);
    }
    return RichText(text: span, textDirection: dir);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultBase = baseStyle ??
        TextStyle(
          fontSize: 16.2,
          height: 1.65,
          color: isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827),
        );
    final bColor = boldColor ?? (isDark ? Colors.white : const Color(0xFF0A0F1A));
    final codeBg = isDark ? Colors.white.withOpacity(0.12) : const Color(0xFFE5E7EB);

    final rawLines = text.replaceAll('\r\n', '\n').split('\n');
    final children = <Widget>[];

    for (int i = 0; i < rawLines.length; i++) {
      final line = rawLines[i].trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        if (children.isNotEmpty) children.add(const SizedBox(height: 10));
        continue;
      }

      // Heading (#, ##, ###)
      final hMatch = RegExp(r'^(#{1,3})\s+(.+)$').firstMatch(trimmed);
      if (hMatch != null) {
        final level = hMatch.group(1)!.length;
        final content = hMatch.group(2)!.trim();
        final hStyle = defaultBase.copyWith(
          fontSize: level == 1 ? 18.5 : (level == 2 ? 18.0 : 17.5),
          fontWeight: FontWeight.w700,
          color: bColor,
          height: 1.45,
        );
        children.add(Padding(
          padding: EdgeInsets.only(top: children.isEmpty ? 0 : 14, bottom: 6),
          child: _buildRichText(content, hStyle, bColor, codeBg, _lineDirection(content)),
        ));
        continue;
      }

      // Divider (---)
      if (RegExp(r'^-{3,}$').hasMatch(trimmed)) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Divider(
            height: 1,
            color: isDark ? Colors.white12 : Colors.black12,
          ),
        ));
        continue;
      }

      // Bullet list (- , * , • )
      final bMatch = RegExp(r'^[-*•]\s+(.+)$').firstMatch(trimmed);
      if (bMatch != null) {
        final content = bMatch.group(1)!.trim();
        final dir = _lineDirection(content);
        children.add(Padding(
          padding: const EdgeInsets.only(top: 3.5, bottom: 3.5),
          child: Directionality(
            textDirection: dir,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, left: 7, right: 7),
                  child: Container(
                    width: 5.5,
                    height: 5.5,
                    decoration: BoxDecoration(
                      color: bColor.withOpacity(0.85),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(child: _buildRichText(content, defaultBase, bColor, codeBg, dir)),
              ],
            ),
          ),
        ));
        continue;
      }

      // Numbered list (1. , 2) )
      final nMatch = RegExp(r'^(\d+[.)])\s+(.+)$').firstMatch(trimmed);
      if (nMatch != null) {
        final numLabel = nMatch.group(1)!;
        final content = nMatch.group(2)!.trim();
        final dir = _lineDirection(content);
        final looksHeading = content.length <= 65 && !content.contains('=') && !content.contains(':');
        final itemStyle = looksHeading
            ? defaultBase.copyWith(fontWeight: FontWeight.w700, fontSize: 17.2, color: bColor)
            : defaultBase;
        children.add(Padding(
          padding: EdgeInsets.only(top: looksHeading && children.isNotEmpty ? 14 : 3.5, bottom: looksHeading ? 5 : 3.5),
          child: Directionality(
            textDirection: dir,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 5, right: 5),
                  child: Text(
                    numLabel,
                    style: itemStyle.copyWith(fontWeight: FontWeight.w700, color: bColor),
                  ),
                ),
                Expanded(child: _buildRichText(content, itemStyle, bColor, codeBg, dir)),
              ],
            ),
          ),
        ));
        continue;
      }

      // Normal paragraph line
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: _buildRichText(trimmed, defaultBase, bColor, codeBg, _lineDirection(trimmed)),
      ));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

/// ChatGPT-style message widget matching both Light (#FFFFFF) and Dark (#000000) reference designs:
/// - User: compact rounded pill bubble aligned trailing.
/// - Assistant: full-width clean formatted text directly on the canvas with opposite-side icon-only action bar.
class DmChatMessageView extends StatelessWidget {
  final String text;
  final bool isUser;
  final bool showListenButton;
  final bool isStreaming;
  final String? nativeLanguage;
  final bool forceDeviceVoice;
  final VoidCallback? onSaveToSrs;

  const DmChatMessageView({
    super.key,
    required this.text,
    required this.isUser,
    this.showListenButton = true,
    this.isStreaming = false,
    this.nativeLanguage,
    this.forceDeviceVoice = false,
    this.onSaveToSrs,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isUser) {
      final bubbleColor = isDark ? const Color(0xFF0E3A4A) : const Color(0xFFEDF6FA);
      final textColor = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF0F172A);
      final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 16),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10.5),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Text(
            text,
            textDirection: hasArabic ? TextDirection.rtl : TextDirection.ltr,
            style: TextStyle(color: textColor, fontSize: 16.0, height: 1.48),
          ),
        ),
      );
    }

    final iconColor = isDark ? Colors.white54 : Colors.black45;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DmMarkdownText(text: text, selectable: !isStreaming),
          if (!isStreaming && text.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _iconAction(
                    icon: Icons.copy_outlined,
                    tooltip: trUi('نسخ الرد'),
                    color: iconColor,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(duration: const Duration(seconds: 1), content: Text(trUi('تم نسخ الرد!'))),
                        );
                      }
                    },
                  ),
                  if (showListenButton)
                    _iconAction(
                      icon: Icons.volume_up_outlined,
                      tooltip: trUi('استمع للنطق'),
                      color: iconColor,
                      onTap: () {
                        final deOnly = GeminiService.extractGermanOnly(text, nativeLanguage: nativeLanguage);
                        TtsService().speak(
                          deOnly.isNotEmpty ? deOnly : text,
                          forceDeviceVoice: forceDeviceVoice,
                        );
                      },
                    ),
                  _iconAction(
                    icon: Icons.ios_share_rounded,
                    tooltip: trUi('مشاركة الرد'),
                    color: iconColor,
                    onTap: () => Share.share(text),
                  ),
                  PopupMenuButton<String>(
                    tooltip: trUi('خيارات إضافية'),
                    icon: Icon(Icons.more_horiz_rounded, size: 19, color: iconColor),
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onSelected: (value) {
                      if (value == 'report') {
                        AiReport.report(context, aiText: text);
                      } else if (value == 'save') {
                        onSaveToSrs?.call();
                      }
                    },
                    itemBuilder: (_) => [
                      if (onSaveToSrs != null)
                        PopupMenuItem(
                          value: 'save',
                          child: Row(
                            children: [
                              const Icon(Icons.star_border_rounded, size: 18, color: Colors.amber),
                              const SizedBox(width: 8),
                              Text(trUi('احفظ في جُمَلي المحفوظة')),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: 'report',
                        child: Row(
                          children: [
                            const Icon(Icons.flag_outlined, size: 18),
                            const SizedBox(width: 8),
                            Text(trUi('إبلاغ عن هذا الرد')),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _iconAction({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Center(
            child: Icon(icon, size: 18, color: color),
          ),
        ),
      ),
    );
  }
}

/// Floating pill-shaped chat composer matching the ChatGPT reference design,
/// with an automatic hide-keyboard icon whenever the soft keyboard is visible.
class DmChatComposer extends StatelessWidget {
  final TextEditingController controller;
  final String? hintText;
  final bool isSending;
  final bool isListening;
  final VoidCallback onSend;
  final VoidCallback? onToggleVoice;
  final VoidCallback? onLeadingPlus;

  const DmChatComposer({
    super.key,
    required this.controller,
    this.hintText,
    required this.isSending,
    required this.onSend,
    this.isListening = false,
    this.onToggleVoice,
    this.onLeadingPlus,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pillBg = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF7F7F8);
    final borderCol = isDark ? Colors.white10 : Colors.black.withOpacity(0.06);
    final iconCol = isDark ? Colors.white70 : Colors.black54;
    final sendBg = isSending
        ? (isDark ? Colors.white24 : Colors.black26)
        : (isDark ? const Color(0xFF2D9CDB) : const Color(0xFF111827));

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: borderCol),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (keyboardOpen)
                IconButton(
                  tooltip: trUi('إخفاء الكيبورد'),
                  onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
                  icon: Icon(Icons.keyboard_hide_rounded, color: iconCol, size: 22),
                )
              else if (onLeadingPlus != null)
                IconButton(
                  tooltip: trUi('خيارات إضافية'),
                  onPressed: onLeadingPlus,
                  icon: Icon(Icons.add_rounded, color: iconCol, size: 24),
                ),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                  style: TextStyle(
                    fontSize: 15.8,
                    color: isDark ? Colors.white : const Color(0xFF111827),
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: hintText ?? trUi('أرسل رسالة'),
                    hintStyle: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                ),
              ),
              if (onToggleVoice != null)
                IconButton(
                  tooltip: isListening ? trUi('إيقاف') : trUi('إدخال صوتي'),
                  onPressed: onToggleVoice,
                  icon: Icon(
                    isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                    color: isListening ? Colors.redAccent : iconCol,
                    size: 22,
                  ),
                ),
              IconButton(
                tooltip: trUi('إرسال الرسالة'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: EdgeInsets.zero,
                onPressed: isSending ? null : onSend,
                icon: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: sendBg, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: isSending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.arrow_upward_rounded, size: 19, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
