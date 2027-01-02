import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';

class ArticleColors {
  static Color colorFor(String article) {
    switch (article.toLowerCase().trim()) {
      case 'der':
        return const Color(0xFF2563EB); // Blue = Maskulin
      case 'die':
        return const Color(0xFFDC2626); // Red = Feminin
      case 'das':
        return const Color(0xFF16A34A); // Green = Neutrum
      default:
        return const Color(0xFF6B7280); // Neutral for verbs/phrases
    }
  }

  static Color levelColor(String level) {
    switch (level.toUpperCase()) {
      case 'A1':
        return const Color(0xFF16A34A);
      case 'A2':
        return const Color(0xFF2563EB);
      case 'B1':
        return const Color(0xFF7C3AED);
      case 'C1': return const Color(0xFF036B70);
      case 'C2': return const Color(0xFF673AB7);
      case 'B2':
        return const Color(0xFFD97706);
      default:
        return const Color(0xFF1A237E);
    }
  }
}

class ArticleBadge extends StatelessWidget {
  final String article;
  final double fontSize;

  const ArticleBadge({super.key, required this.article, this.fontSize = 13});

  @override
  Widget build(BuildContext context) {
    if (article.isEmpty) return const SizedBox.shrink();
    final color = ArticleColors.colorFor(article);
    final fg = DmTheme.contrastText(context, color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        article,
        textDirection: TextDirection.ltr,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
        ),
      ),
    );
  }
}

class GermanText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  const GermanText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.left,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        text,
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}
