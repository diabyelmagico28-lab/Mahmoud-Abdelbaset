import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Top-level runtime UI string translator (Arabic source -> EN/TR/FR via assets/data/ui_<lang>.json).
String trUi(String ar) => AppStrings.translateUi(ar);

/// Top-level runtime UI string translator with {0}, {1}, ... placeholder substitution.
String trUiFmt(String template, List<Object?> args) => AppStrings.translateUiFmt(template, args);

/// Centralized 4-language localization helper (AR, EN, TR, FR) for teaching German (DE).
class AppStrings {
  static const List<String> supportedCodes = ['ar', 'en', 'tr', 'fr'];

  static String currentLang = 'ar';
  static Map<String, String> _uiMap = {};

  static int _loadEpoch = 0;
  static Future<void> loadUiTranslations(String lang) async {
    final epoch = ++_loadEpoch;
    _uiMap = {};
    currentLang = supportedCodes.contains(lang) ? lang : 'ar';
    if (currentLang == 'ar') return;
    try {
      final raw = await rootBundle.loadString('assets/data/ui_$currentLang.json');
      if (epoch != _loadEpoch) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _uiMap = decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      if (epoch == _loadEpoch) _uiMap = {};
    }
  }

  static String translateUi(String ar) {
    if (currentLang == 'ar') return ar;
    return _uiMap[ar] ?? ar;
  }

  static String translateUiFmt(String template, List<Object?> args) {
    var out = translateUi(template);
    for (int i = 0; i < args.length; i++) {
      out = out.replaceAll('{$i}', args[i]?.toString() ?? '');
    }
    return out;
  }

  static String speechLocaleForNative(String lang) {
    switch (lang) {
      case 'en':
        return 'en_US';
      case 'tr':
        return 'tr_TR';
      case 'fr':
        return 'fr_FR';
      default:
        return 'ar_EG';
    }
  }

  static String ttsLocaleForNative(String lang) {
    switch (lang) {
      case 'en':
        return 'en-US';
      case 'tr':
        return 'tr-TR';
      case 'fr':
        return 'fr-FR';
      default:
        return 'ar-SA';
    }
  }

  static String nativeFlagLabel(String lang) {
    switch (lang) {
      case 'en':
        return '🇬🇧 EN';
      case 'tr':
        return '🇹🇷 TR';
      case 'fr':
        return '🇫🇷 FR';
      default:
        return '🇪🇬 عربي';
    }
  }

  static String monthName(String lang, int month1to12) {
    final idx = (month1to12 - 1).clamp(0, 11);
    switch (lang) {
      case 'en':
        const m = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
        return m[idx];
      case 'tr':
        const m = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
        return m[idx];
      case 'fr':
        const m = ['Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin', 'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre'];
        return m[idx];
      default:
        const m = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
        return m[idx];
    }
  }

  static String incomingCallGreeting(String lang, int hrs) {
    switch (lang) {
      case 'en':
        return 'Hey champ! We missed you — it has been $hrs hours since your last German session. "Kein Problem!" Let\'s do a quick 3-minute refresh together!';
      case 'tr':
        return 'Selam şampiyon! Seni özledik, son Almanca dersinden bu yana $hrs saat geçti. "Kein Problem!" Hadi 3 dakikalık hızlı bir tekrar yapalım!';
      case 'fr':
        return 'Salut champion ! Tu nous as manqué — ça fait $hrs heures que tu n\'as pas pratiqué l\'allemand. "Kein Problem!" Faisons 3 minutes rapides ensemble !';
      default:
        return 'أهلاً يا بطل! وحشتنا والله، بقى لك $hrs ساعة ما فتحتش الألماني. "Kein Problem!" يلا نعمل 3 دقايق سريعة مع بعض في الدرس!';
    }
  }

  static String shareAppText(String lang) {
    const url = 'https://diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset/';
    switch (lang) {
      case 'en':
        return 'I\'m using DeutschMeister Ultimate to learn German A1–B2 for free (lessons, stories, human-voice shadowing & AI voice tutor) in EN/AR/TR/FR! Website: $url';
      case 'tr':
        return 'Almancayı A1\'den B2\'ye ücretsiz öğrenmek için DeutschMeister Ultimate kullanıyorum (dersler, hikayeler, shadowing ve AI öğretmen)! Site: $url';
      case 'fr':
        return 'J\'utilise DeutschMeister Ultimate pour apprendre l\'allemand A1–B2 gratuitement (leçons, histoires, shadowing & tuteur IA) ! Site : $url';
      default:
        return 'بستخدم تطبيق DeutschMeister Ultimate لتعليم الألمانية من A1 لحد B2 مجاناً (دروس + قصص + شادوينج + مدرس AI صوتي) بـ 4 لغات! الموقع الرسمي: $url';
    }
  }

  static String passRemainingLabel(String lang, Duration rem) {
    final safe = rem.isNegative ? Duration.zero : rem;
    final hh = safe.inHours.toString().padLeft(2, '0');
    final mm = (safe.inMinutes % 60).toString().padLeft(2, '0');
    final timeStr = '$hh:$mm';
    switch (lang) {
      case 'en':
        return '⏳ $timeStr left';
      case 'tr':
        return '⏳ $timeStr kaldı';
      case 'fr':
        return '⏳ $timeStr restant';
      default:
        return '⏳ متبقي $timeStr';
    }
  }

  static bool isRtl(String lang) => lang == 'ar';
  static TextDirection textDirection(String lang) =>
      isRtl(lang) ? TextDirection.rtl : TextDirection.ltr;

  static String languageLabel(String code) {
    switch (code) {
      case 'en':
        return '🇬🇧 English';
      case 'tr':
        return '🇹🇷 Türkçe';
      case 'fr':
        return '🇫🇷 Français';
      default:
        return '🇪🇬 العربية';
    }
  }

  static String languageEnglishName(String code) {
    switch (code) {
      case 'en':
        return 'English';
      case 'tr':
        return 'Turkish';
      case 'fr':
        return 'French';
      default:
        return 'Arabic';
    }
  }

  static String defaultEdgeVoiceForNative(String lang) {
    switch (lang) {
      case 'en':
        return 'en-US-JennyNeural';
      case 'tr':
        return 'tr-TR-EmelNeural';
      case 'fr':
        return 'fr-FR-DeniseNeural';
      default:
        return 'ar-EG-SalmaNeural';
    }
  }

  static String rankTitle(String lang, int xp) {
    if (xp >= 4000) return t(lang, 'rank_master');
    if (xp >= 2000) return t(lang, 'rank_fluent');
    if (xp >= 900) return t(lang, 'rank_advanced');
    if (xp >= 300) return t(lang, 'rank_explorer');
    return t(lang, 'rank_starter');
  }

  static List<String> onboardingGoals(String lang) {
    switch (lang) {
      case 'en':
        return const [
          'Travel & work in Germany 🇩🇪',
          'DeutschMeister exam prep 🎓',
          'Nursing / Medical recognition 🏥',
          'University study or self-growth ✨',
        ];
      case 'tr':
        return const [
          'Almanya\'da seyahat ve çalışma 🇩🇪',
          'DeutschMeister sınav hazırlığı 🎓',
          'Hemşirelik / Tıp denkliği 🏥',
          'Üniversite veya kişisel gelişim ✨',
        ];
      case 'fr':
        return const [
          'Voyager et travailler en Allemagne 🇩🇪',
          'Préparation examens DeutschMeister 🎓',
          'Équivalence médicale / infirmière 🏥',
          'Études universitaires ou progrès perso ✨',
        ];
      default:
        return const [
          'السفر والعمل في ألمانيا 🇩🇪',
          'امتحان DeutschMeister 🎓',
          'معادلة التمريض / الطب 🏥',
          'الدراسة الجامعية أو التطوير ✨',
        ];
    }
  }

  static String localizeOnboardingGoal(String savedGoal, String targetLang) {
    final trimmed = savedGoal.trim();
    if (trimmed.isEmpty) return '';
    for (final code in supportedCodes) {
      final list = onboardingGoals(code);
      final idx = list.indexOf(trimmed);
      if (idx != -1) {
        final targetList = onboardingGoals(targetLang);
        if (idx < targetList.length) return targetList[idx];
      }
    }
    return savedGoal;
  }

  static List<Map<String, String>> guiltReminders(String lang) {
    switch (lang) {
      case 'en':
        return const [
          {'title': 'We miss you, champ! 🥺🇩🇪', 'body': 'Just 3 minutes to review a couple of German words together!'},
          {'title': 'Your personal tutor is waiting 👨‍🏫', 'body': 'Today\'s lesson is quick and easy — don\'t lose your 🔥 streak!'},
          {'title': 'Time for a quick German boost 👀', 'body': 'Refresh your vocabulary before it fades — open DeutschMeister now.'},
          {'title': 'Your German exam goal is calling 🎓', 'body': '5 minutes a day makes a huge difference! Continue right where you left off.'},
          {'title': 'Your flashcards miss you ⭐', 'body': 'Quick review cards are ready to lock words into long-term memory.'},
          {'title': 'Come back stronger! 💪🇩🇪', 'body': 'A 2-minute voice call with your tutor will get you right back on track.'},
        ];
      case 'tr':
        return const [
          {'title': 'Seni özledik şampiyon! 🥺🇩🇪', 'body': 'Sadece 3 dakika ayırıp birkaç Almanca kelime tekrar edelim!'},
          {'title': 'Kişisel öğretmenin seni bekliyor 👨‍🏫', 'body': 'Bugünkü ders çok kolay — 🔥 serini kaybetme!'},
          {'title': 'Hızlı bir Almanca tekrarı zamanı 👀', 'body': 'Unutmadan kelimeleri tazele — DeutschMeister\'ı şimdi aç.'},
          {'title': 'Almanca sınav hedefin seni çağırıyor 🎓', 'body': 'Günde 5 dakika büyük fark yaratır! Kaldığın yerden devam et.'},
          {'title': 'Tekrar kartların seni bekliyor ⭐', 'body': 'Kelimeleri kalıcı hafızaya almak için hızlı kartlar hazır.'},
          {'title': 'Güçlü bir dönüş yap! 💪🇩🇪', 'body': 'Öğretmenle 2 dakikalık sesli görüşme ile hemen ritmini yakala.'},
        ];
      case 'fr':
        return const [
          {'title': 'Tu nous manques, champion ! 🥺🇩🇪', 'body': 'Juste 3 minutes pour réviser quelques mots d\'allemand ensemble !'},
          {'title': 'Ton tuteur personnel t\'attend 👨‍🏫', 'body': 'La leçon du jour est rapide — ne perds pas ta série 🔥 !'},
          {'title': 'Petite pause d\'allemand 👀', 'body': 'Révise vite tes mots avant de les oublier — ouvre DeutschMeister.'},
          {'title': 'Ton objectif d\'allemand t\'appelle 🎓', 'body': '5 minutes par jour font toute la différence ! Reprends où tu t\'es arrêté.'},
          {'title': 'Tes cartes de révision t\'attendent ⭐', 'body': 'Quelques cartes rapides pour ancrer le vocabulaire durablement.'},
          {'title': 'Reviens encore plus fort ! 💪🇩🇪', 'body': 'Un appel vocal de 2 minutes avec le tuteur pour te remettre dans le bain.'},
        ];
      default:
        return const [
          {'title': 'وحشتنا يا بطل! 🥺🇩🇪', 'body': 'ألماني إيه اللي سبتني ومشيت؟ 3 دقايق بس نراجع كلمتين سوا!'},
          {'title': 'المدرس الشخصي مستنيك 👨‍🏫', 'body': 'الدرس جاهز وسهل جداً النهارده — بلاش نخلي السلسلة 🔥 تضيع!'},
          {'title': 'إنت فينك؟ غيابك طال 👀', 'body': 'كلمتين ألماني في السريع قبل ما تنساهم — افتح دويتش مايستر دلوقتي.'},
          {'title': 'هدفك في الألمانية بينادي 🎓', 'body': 'كل يوم 5 دقايق بيفرقوا جداً! تعال نكمل من مكان ما وقفنا.'},
          {'title': 'كلماتك في المراجعة بتسأل عليك ⭐', 'body': 'شوية بطاقات سريعة جاهزين للمراجعة عشان يثبتوا في ذاكرتك للأبد.'},
          {'title': 'يلا نرجع بقوة! 💪🇩🇪', 'body': 'مكالمة صوتية دقيقتين مع المدرس وهترجع لمستواك فوراً.'},
        ];
    }
  }

  static Map<String, String> incomingCallNotif(String lang) {
    switch (lang) {
      case 'en':
        return const {
          'title': '📞 Incoming call from your German Tutor...',
          'body': 'We missed you! Answer for a quick 3-minute German refresh 🇩🇪',
        };
      case 'tr':
        return const {
          'title': '📞 Almanca Öğretmeninden Gelen Arama...',
          'body': 'Seni özledik! 3 dakikalık hızlı Almanca pratiği için cevapla 🇩🇪',
        };
      case 'fr':
        return const {
          'title': '📞 Appel entrant de ton tuteur d\'allemand...',
          'body': 'Tu nous as manqué ! Réponds pour 3 minutes d\'allemand 🇩🇪',
        };
      default:
        return const {
          'title': '📞 مكالمة واردة من المدرس الشخصي...',
          'body': 'وحشتنا يا بطل! غبت أكتر من 24 ساعة — رد على المدرس وابدأ 3 دقايق ألماني 🇩🇪',
        };
    }
  }

  static String t(String lang, String key) {
    final map = _strings[lang] ?? _strings['ar']!;
    return map[key] ?? _strings['ar']![key] ?? key;
  }

  static const Map<String, Map<String, String>> _strings = {
    'ar': {
      'loading_app': 'جاري تحميل DeutschMeister Ultimate (v7.3)...',
      'tab_path': 'المسار',
      'tab_practice': 'التفاعل',
      'tab_review': 'المراجعة',
      'tab_ai': 'Gemini',
      'tab_settings': 'الإعدادات',
      'rank_master': 'مايستر الألمانية 👑',
      'rank_fluent': 'متحدث طليق 🔥',
      'rank_advanced': 'متعلم متقدم ⭐',
      'rank_explorer': 'مستكشف نشيط 🚀',
      'rank_starter': 'بداية قوية 🌱',
      'ob_welcome': 'أهلاً بك في DeutschMeister Ultimate',
      'ob_subtitle': 'اختار لغتك وخطتك اليومية في 10 ثواني عشان تبدأ من غير تشتت.',
      'ob_lang_q': '1) اختر لغة الشرح (لغتك الأم):',
      'ob_goal_q': '2) إيه هدفك الأساسي من الألماني؟',
      'ob_min_q': '3) كام دقيقة يومياً تقدر تلتزم بيهم؟',
      'ob_min_unit': 'دقائق',
      'ob_start_a1': 'ابدأ من A1 فوراً',
      'ob_placement': 'عندي خلفية في الألماني — اعمل اختبار تحديد مستوى 🧭',
      'home_search_tip': 'بحث شامل في التطبيق',
      'home_stats_tip': 'إحصائيات التقدم',
      'home_readiness': 'جاهزية',
      'home_goal_prefix': 'هدفك:',
      'home_curriculum_sub': 'منهج A1–B2 الشامل (48 وحدة • 960 كلمة)',
      'home_min_short': 'د',
      'home_welcome_back': 'أهلاً بعودتك! تنشيط سريع في 3 دقائق 🌟',
      'home_welcome_sub': '6 كلمات خفيفة ترجّع بيها حماسك من غير ضغط وتكسب +30 XP.',
      'home_welcome_btn': 'ابدأ جلسة التنشيط (3 دقائق)',
      'settings_lang_title': '🌍 لغة التطبيق والشرح (App Language)',
      'settings_lang_sub': 'اختر لغتك الأم للشرح والواجهة والمدرس الذكي (يتبدل الاتجاه تلقائياً).',
      'ad_unlock_title_prefix': 'فتح',
      'ad_unlock_title_mid': 'لمدة',
      'ad_unlock_title_suffix': 'ساعات مجاناً',
      'ad_loading': 'جاري تحميل الإعلان...',
      'ad_watch_btn_prefix': 'شاهد إعلان قصير لفتح',
      'ad_watch_btn_suffix': 'ساعات بدون مقاطعة',
      'ad_blocker_err': 'يبدو أن هناك مانع إعلانات (AdGuard / Private DNS) مفعّل على جهازك. أوقفه مؤقتاً لفتح القسم مجاناً.',
      'ad_skip_err': 'كمّل مشاهدة الإعلان لحد الآخر عشان يتفتح القسم مجاناً.',
      'ad_fail_err': 'تعذّر تحميل الإعلان حالياً. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.',
      'ad_timeout_err': 'انتهت مهلة تحميل الإعلان. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.',
      'ad_no_fill_err': 'لا توجد إعلانات متاحة حالياً. حاول بعد قليل.',
      'ad_load_err': 'تعذّر تحميل الإعلان حالياً. تأكد من الإنترنت وحاول مرة أخرى.',
      'ad_show_err': 'تعذّر عرض الإعلان حالياً. حاول مرة أخرى بعد لحظات.',
      'ad_unavailable_err': 'تعذّر تشغيل خدمة الإعلانات على هذا الجهاز حالياً. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.',
    },
    'en': {
      'loading_app': 'Loading DeutschMeister Ultimate (v7.3)...',
      'tab_path': 'Path',
      'tab_practice': 'Practice',
      'tab_review': 'Review',
      'tab_ai': 'AI Tutor',
      'tab_settings': 'Settings',
      'rank_master': 'German Master 👑',
      'rank_fluent': 'Fluent Speaker 🔥',
      'rank_advanced': 'Advanced Learner ⭐',
      'rank_explorer': 'Active Explorer 🚀',
      'rank_starter': 'Strong Start 🌱',
      'ob_welcome': 'Welcome to DeutschMeister Ultimate',
      'ob_subtitle': 'Pick your native language and daily plan in 10 seconds to start smoothly.',
      'ob_lang_q': '1) Choose your explanation language:',
      'ob_goal_q': '2) What is your main goal with German?',
      'ob_min_q': '3) How many minutes per day can you commit?',
      'ob_min_unit': 'min',
      'ob_start_a1': 'Start from A1 Now',
      'ob_placement': 'I know some German — Take Placement Test 🧭',
      'home_search_tip': 'Global Search',
      'home_stats_tip': 'Progress Analytics',
      'home_readiness': 'Readiness',
      'home_goal_prefix': 'Goal:',
      'home_curriculum_sub': 'Complete A1–B2 Curriculum (48 Units • 960 Words)',
      'home_min_short': 'm',
      'home_welcome_back': 'Welcome back! 3-Minute Quick Refresh 🌟',
      'home_welcome_sub': '6 light words to get your momentum back with zero stress (+30 XP).',
      'home_welcome_btn': 'Start 3-Minute Refresh',
      'settings_lang_title': '🌍 App & Explanation Language',
      'settings_lang_sub': 'Choose your native language for UI, AI Tutor, and audio explanations.',
      'ad_unlock_title_prefix': 'Unlock',
      'ad_unlock_title_mid': 'for',
      'ad_unlock_title_suffix': 'hours free',
      'ad_loading': 'Loading ad...',
      'ad_watch_btn_prefix': 'Watch a short ad to unlock',
      'ad_watch_btn_suffix': 'hours uninterrupted',
      'ad_blocker_err': 'An ad blocker (AdGuard / Private DNS) appears to be active. Please pause it briefly to unlock this section for free.',
      'ad_skip_err': 'Please watch the ad until the end to unlock this section for free.',
      'ad_fail_err': 'Could not load an ad right now. Please check your internet connection and try again.',
      'ad_timeout_err': 'Ad loading timed out. Please check your internet connection and try again.',
      'ad_no_fill_err': 'No ads are available right now. Please try again shortly.',
      'ad_load_err': 'Could not load the ad right now. Please check your internet connection and try again.',
      'ad_show_err': 'Could not display the ad right now. Please try again in a moment.',
      'ad_unavailable_err': 'Ad service is currently unavailable on this device. Please check your connection and try again.',
    },
    'tr': {
      'loading_app': 'DeutschMeister Ultimate (v7.3) yükleniyor...',
      'tab_path': 'Yol',
      'tab_practice': 'Pratik',
      'tab_review': 'Tekrar',
      'tab_ai': 'AI Öğretmen',
      'tab_settings': 'Ayarlar',
      'rank_master': 'Almanca Ustası 👑',
      'rank_fluent': 'Akıcı Konuşmacı 🔥',
      'rank_advanced': 'İleri Öğrenci ⭐',
      'rank_explorer': 'Aktif Kaşif 🚀',
      'rank_starter': 'Güçlü Başlangıç 🌱',
      'ob_welcome': 'DeutschMeister Ultimate\'a Hoş Geldin',
      'ob_subtitle': 'Ana dilini ve günlük planını 10 saniyede seç, hemen başla.',
      'ob_lang_q': '1) Açıklama dilini (ana dilini) seç:',
      'ob_goal_q': '2) Almanca öğrenmedeki ana hedefin nedir?',
      'ob_min_q': '3) Günde kaç dakika ayırabilirsin?',
      'ob_min_unit': 'dk',
      'ob_start_a1': 'Hemen A1\'den Başla',
      'ob_placement': 'Biraz Almancam var — Seviye Testi Yap 🧭',
      'home_search_tip': 'Genel Arama',
      'home_stats_tip': 'İlerleme İstatistikleri',
      'home_readiness': 'Hazırlık',
      'home_goal_prefix': 'Hedef:',
      'home_curriculum_sub': 'Kapsamlı A1–B2 Müfredatı (48 Ünite • 960 Kelime)',
      'home_min_short': 'dk',
      'home_welcome_back': 'Tekrar hoş geldin! 3 Dakikalık Hızlı Tazeleme 🌟',
      'home_welcome_sub': 'Baskı olmadan 6 kolay kelimeyle ritmini yakala (+30 XP).',
      'home_welcome_btn': '3 Dakikalık Tazelemeye Başla',
      'settings_lang_title': '🌍 Uygulama ve Açıklama Dili',
      'settings_lang_sub': 'Arayüz, AI Öğretmen ve sesli açıklamalar için ana dilini seç.',
      'ad_unlock_title_prefix': 'Aç:',
      'ad_unlock_title_mid': '—',
      'ad_unlock_title_suffix': 'saat ücretsiz',
      'ad_loading': 'Reklam yükleniyor...',
      'ad_watch_btn_prefix': 'Kısa reklam izleyip',
      'ad_watch_btn_suffix': 'saat kesintisiz aç',
      'ad_blocker_err': 'Cihazında reklam engelleyici (AdGuard / Özel DNS) aktif görünüyor. Bölümü ücretsiz açmak için geçici olarak kapat.',
      'ad_skip_err': 'Bölümü ücretsiz açmak için lütfen reklamı sonuna kadar izle.',
      'ad_fail_err': 'Şu anda reklam yüklenemedi. İnternet bağlantını kontrol edip tekrar dene.',
      'ad_timeout_err': 'Reklam yükleme süresi doldu. İnternet bağlantını kontrol edip tekrar dene.',
      'ad_no_fill_err': 'Şu anda uygun reklam bulunmuyor. Lütfen biraz sonra tekrar dene.',
      'ad_load_err': 'Reklam yüklenemedi. İnternet bağlantını kontrol edip tekrar dene.',
      'ad_show_err': 'Reklam şu anda gösterilemiyor. Biraz sonra tekrar dene.',
      'ad_unavailable_err': 'Bu cihazda reklam hizmeti şu anda kullanılamıyor. Bağlantını kontrol edip tekrar dene.',
    },
    'fr': {
      'loading_app': 'Chargement de DeutschMeister Ultimate (v7.3)...',
      'tab_path': 'Parcours',
      'tab_practice': 'Pratique',
      'tab_review': 'Révision',
      'tab_ai': 'Tuteur IA',
      'tab_settings': 'Paramètres',
      'rank_master': 'Maître d\'Allemand 👑',
      'rank_fluent': 'Orateur Courant 🔥',
      'rank_advanced': 'Apprenant Avancé ⭐',
      'rank_explorer': 'Explorateur Actif 🚀',
      'rank_starter': 'Bon Départ 🌱',
      'ob_welcome': 'Bienvenue sur DeutschMeister Ultimate',
      'ob_subtitle': 'Choisis ta langue et ton rythme quotidien en 10 secondes pour bien démarrer.',
      'ob_lang_q': '1) Choisis ta langue d\'explication :',
      'ob_goal_q': '2) Quel est ton objectif principal en allemand ?',
      'ob_min_q': '3) Combien de minutes par jour peux-tu consacrer ?',
      'ob_min_unit': 'min',
      'ob_start_a1': 'Commencer au niveau A1',
      'ob_placement': 'J\'ai déjà des bases — Passer le test de niveau 🧭',
      'home_search_tip': 'Recherche globale',
      'home_stats_tip': 'Statistiques de progrès',
      'home_readiness': 'Préparation',
      'home_goal_prefix': 'Objectif :',
      'home_curriculum_sub': 'Programme complet A1–B2 (48 unités • 960 mots)',
      'home_min_short': 'min',
      'home_welcome_back': 'Bon retour ! Révision éclair de 3 minutes 🌟',
      'home_welcome_sub': '6 mots simples pour reprendre le rythme sans pression (+30 XP).',
      'home_welcome_btn': 'Démarrer la session (3 min)',
      'settings_lang_title': '🌍 Langue de l\'application',
      'settings_lang_sub': 'Choisis ta langue maternelle pour l\'interface, le tuteur IA et les explications.',
      'ad_unlock_title_prefix': 'Débloquer',
      'ad_unlock_title_mid': 'pendant',
      'ad_unlock_title_suffix': 'heures gratuitement',
      'ad_loading': 'Chargement de la pub...',
      'ad_watch_btn_prefix': 'Regarder une courte pub pour débloquer',
      'ad_watch_btn_suffix': 'heures sans interruption',
      'ad_blocker_err': 'Un bloqueur de publicités (AdGuard / DNS privé) semble actif. Désactive-le brièvement pour débloquer cette section.',
      'ad_skip_err': 'Merci de regarder la publicité jusqu\'à la fin pour débloquer cette section.',
      'ad_fail_err': 'Impossible de charger la publicité pour le moment. Vérifie ta connexion et réessaie.',
      'ad_timeout_err': 'Délai de chargement dépassé. Vérifie ta connexion Internet et réessaie.',
      'ad_no_fill_err': 'Aucune publicité disponible pour le moment. Réessaie bientôt.',
      'ad_load_err': 'Impossible de charger la publicité. Vérifie ta connexion Internet et réessaie.',
      'ad_show_err': 'Impossible d\'afficher la publicité pour le moment. Réessaie dans un instant.',
      'ad_unavailable_err': 'Le service publicitaire est indisponible sur cet appareil. Vérifie ta connexion et réessaie.',
    },
  };
}
