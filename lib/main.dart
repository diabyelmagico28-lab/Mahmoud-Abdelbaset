import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'widgets/ai_report.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'screens/gemini_tutor_screen.dart';
import 'screens/home_screen.dart';
import 'screens/incoming_teacher_call_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/placement_test_screen.dart';
import 'screens/practice_hub_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/srs_review_screen.dart';
import 'services/ad_service.dart';
import 'services/app_strings.dart';
import 'services/notification_service.dart';
import 'state/app_state.dart';
import 'theme/dm_theme.dart';

Future<void> cleanVoiceFiles() async {
  try {
    final dir=await getTemporaryDirectory();
    await for(final file in dir.list(followLinks:false)) {
      if (file is File) {
        final name = file.uri.pathSegments.last;
        if (RegExp(r'^dm_call_turn(_[0-9]+)?\.m4a$').hasMatch(name) ||
            RegExp(r'^dm_shadow_rec_.*\.m4a$').hasMatch(name)) {
          await file.delete();
        }
      }
    }
  } catch (_) {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(cleanVoiceFiles());
  unawaited(AiReport.draft());
  runApp(const DeutschMeisterApp());
}

class DeutschMeisterApp extends StatefulWidget {
  const DeutschMeisterApp({super.key});

  @override
  State<DeutschMeisterApp> createState() => _DeutschMeisterAppState();
}

class _DeutschMeisterAppState extends State<DeutschMeisterApp> {
  final AppState _appState = AppState();
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  int _tabIndex = 0;
  bool _checkedIncomingCall = false;
  bool _incomingCallOpen = false;
  bool _pendingOpenPlacement = false;
  String? _cachedThemeKey;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;

  void _openIncomingCall(int hoursAbsent) {
    if (_incomingCallOpen || !mounted) return;
    _incomingCallOpen = true;
    final route = MaterialPageRoute(
      builder: (_) => IncomingTeacherCallScreen(appState: _appState, hoursAbsent: hoursAbsent),
    );
    _navKey.currentState?.push(route).whenComplete(() {
      _incomingCallOpen = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _appState.init().then((_) async {
      // Gather UMP consent before triggering notification permission dialog so modals do not collide.
      try {
        await AdService().init();
      } catch (_) {}
      await NotificationService().init(
        onTapNotification: (payload) {
          if (payload == NotificationService.payloadIncomingCall) {
            _openIncomingCall(24);
          }
        },
      );
      await NotificationService().rescheduleAll(
        remindersEnabled: _appState.notifRemindersEnabled,
        absenceCallEnabled: _appState.notifTeacherCallEnabled,
        nativeLanguage: _appState.nativeLanguage,
      );
      _maybeShowIncomingTeacherCall();
    });
  }

  void _maybeShowIncomingTeacherCall() {
    if (_checkedIncomingCall || !mounted) return;
    _checkedIncomingCall = true;
    if (_appState.shouldShowIncomingTeacherCall) {
      final hrs = _appState.hoursSinceLastVisit;
      _appState.consumeIncomingTeacherCall();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openIncomingCall(hrs);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _appState,
      builder: (context, _) {
        final themeKey = '${_appState.themePreset}_${_appState.themeSeedColor.toARGB32()}';
        if (_cachedThemeKey != themeKey || _cachedLightTheme == null || _cachedDarkTheme == null) {
          _cachedThemeKey = themeKey;
          _cachedLightTheme = DmTheme.build(seedColor: _appState.themeSeedColor, brightness: Brightness.light);
          _cachedDarkTheme = DmTheme.build(seedColor: _appState.themeSeedColor, brightness: Brightness.dark);
        }
        return MaterialApp(
          navigatorKey: _navKey,
          title: 'DeutschMeister Ultimate',
          debugShowCheckedModeBanner: false,
          themeMode: _appState.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          theme: _cachedLightTheme,
          darkTheme: _cachedDarkTheme,
          builder: (context, child) => Directionality(
            textDirection: AppStrings.textDirection(_appState.nativeLanguage),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: _appState.isLoading
              ? _buildBrandedSplash()
              : (!_appState.onboardingDone && _appState.xp == 0 && _appState.completedUnits.isEmpty)
                  ? OnboardingScreen(
                      appState: _appState,
                      onFinished: (openPlacement) {
                        if (openPlacement) {
                          _pendingOpenPlacement = true;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (_pendingOpenPlacement && mounted) {
                              _pendingOpenPlacement = false;
                              _navKey.currentState?.push(
                                MaterialPageRoute(builder: (_) => PlacementTestScreen(appState: _appState)),
                              );
                            }
                          });
                        }
                      },
                    )
                  : PopScope(
                      canPop: _tabIndex == 0,
                      onPopInvokedWithResult: (didPop, _) {
                        if (!didPop && _tabIndex != 0) {
                          setState(() => _tabIndex = 0);
                        }
                      },
                      child: Scaffold(
                  body: IndexedStack(
                    index: _tabIndex,
                    children: [
                      HomeScreen(
                        appState: _appState,
                        onJumpToSrs: () => setState(() => _tabIndex = 2),
                        onJumpToPractice: () => setState(() => _tabIndex = 1),
                        onJumpToGemini: () => setState(() => _tabIndex = 3),
                      ),
                      PracticeHubScreen(
                        appState: _appState,
                        onJumpToGemini: () => setState(() => _tabIndex = 3),
                      ),
                      SrsReviewScreen(
                        appState: _appState,
                        onJumpToGemini: () => setState(() => _tabIndex = 3),
                      ),
                      GeminiTutorScreen(
                        appState: _appState,
                        onOpenSettings: () => setState(() => _tabIndex = 4),
                      ),
                      SettingsScreen(appState: _appState),
                    ],
                  ),
                  bottomNavigationBar: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: _appState.isDarkMode
                              ? Colors.white.withValues(alpha: 0.08)
                              : DmTheme.lightBorder,
                          width: 1,
                        ),
                      ),
                    ),
                    child: NavigationBar(
                      selectedIndex: _tabIndex,
                      onDestinationSelected: (i) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _tabIndex = i);
                      },
                      destinations: [
                        NavigationDestination(icon: const Icon(Icons.school_outlined), selectedIcon: const Icon(Icons.school_rounded), label: _appState.tr('tab_path')),
                        NavigationDestination(icon: const Icon(Icons.sports_esports_outlined), selectedIcon: const Icon(Icons.sports_esports_rounded), label: _appState.tr('tab_practice')),
                        NavigationDestination(
                          icon: Badge(
                            isLabelVisible: _appState.dueUnlockedFlashcardsCount > 0,
                            label: Text(_appState.dueUnlockedFlashcardsCount > 99 ? '99+' : '${_appState.dueUnlockedFlashcardsCount}'),
                            child: const Icon(Icons.style_outlined),
                          ),
                          selectedIcon: const Icon(Icons.style_rounded),
                          label: _appState.tr('tab_review'),
                        ),
                        NavigationDestination(icon: const Icon(Icons.auto_awesome_outlined), selectedIcon: const Icon(Icons.auto_awesome_rounded), label: _appState.tr('tab_ai')),
                        NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings_rounded), label: _appState.tr('tab_settings')),
                      ],
                    ),
                  ),
                ),
                    ),
        );
      },
    );
  }

  Widget _buildBrandedSplash() {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.15),
            radius: 1.15,
            colors: [Color(0xFF0B2E26), Color(0xFF071319), Color(0xFF04080C)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: DmTheme.gold.withValues(alpha: 0.48), width: 1.4),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.28),
                        blurRadius: 34,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: Image.asset(
                      'assets/images/app_logo.png',
                      width: 112,
                      height: 112,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const CircleAvatar(
                        radius: 52,
                        backgroundColor: Color(0xFF0E9F6E),
                        child: Icon(Icons.school_rounded, color: Colors.white, size: 54),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'DeutschMeister Ultimate',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.4)),
                  ),
                  child: const Text(
                    'CEFR A1 – C2',
                    style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 28),
                const SizedBox(
                  width: 140,
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(6)),
                    child: LinearProgressIndicator(
                      minHeight: 4,
                      backgroundColor: Colors.white12,
                      color: Color(0xFF34D399),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _appState.tr('loading_app'),
                  style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
