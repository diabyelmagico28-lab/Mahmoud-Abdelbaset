import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';
import '../state/app_state.dart';
import 'app_strings.dart';
import 'edge_tts_service.dart';

/// Centralized, Tamper-Resistant Google AdMob & Rewarded-Pass Manager for DeutschMeister Ultimate.
/// Configured with real Android AdMob Unit IDs, 3-hour passes, strict no-bypass gating, and preloading.
class AdService {
  final _consent = AdConsentWindow();
  bool _canPresent(int epoch) => _adsAllowed && !isAdFree && _consent.allows(epoch);
  static final AdService _instance = AdService._internal();
  factory AdService() => _instance;
  AdService._internal();

  // Pass keys & durations (all 3 hours)
  static const String passShadowing = 'shadowing';
  static const String passPhoneCall = 'phone_call';
  static const String passExams = 'exams';

  static const Map<String, int> passHours = {
    passShadowing: 3,
    passPhoneCall: 3,
    passExams: 3,
  };

  static const int interstitialCooldownMinutes = 6;
  static const int newUserGraceHours = 24;

  /// Live Google AdMob enabled for Android release build.
  static const bool adsLiveEnabled = true;

  // Real Google AdMob Android IDs (DeutschMeister Ultimate)
  static const String androidAppId = 'ca-app-pub-6070741886134693~3474448677';
  static const String androidBannerUnitId = 'ca-app-pub-6070741886134693/8152060287';
  static const String androidInterstitialUnitId = 'ca-app-pub-6070741886134693/9059460619';
  static const String androidRewardedUnitId = 'ca-app-pub-6070741886134693/2027148400';

  // Real Unity Ads Android IDs (Smart Fallback for Huawei HMS & AdMob No-Fill)
  static const String unityAndroidGameId = '800547873';
  static const String unityBannerPlacementId = 'BP_Banner_Android';
  static const String unityInterstitialPlacementId = 'BP_Interstitial_Android';
  static const String unityRewardedPlacementId = 'BP_Rewarded_Android';

  static bool get _isAndroidSupported => !kIsWeb && Platform.isAndroid;

  static const String _kInstallSalt = 'dm_ad_install_salt_v1';
  static const String _kFirstInstallMs = 'dm_ad_first_install_ms';
  static const String _kLastInterstitialMs = 'dm_ad_last_interstitial_ms';
  static const String _kAdFreeFlag = 'dm_ad_free_signed_v1';

  bool _initialized = false;
  Future<void>? _initFuture;
  bool _sdkReady = false;
  bool _unityReady = false;
  bool _unityInterstitialReady = false;
  bool _unityRewardedReady = false;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;
  String _installSalt = '';
  int _firstInstallMs = 0;
  int _lastInterstitialMs = 0;
  bool isAdFree = false;

  /// True when the last rewarded-ad attempt ended because the user closed/skipped the ad early
  /// (so no grace pass must be granted). False when ads were simply unavailable.
  bool lastRewardSkipped = false;

  /// Short pass granted when NO ad network can serve an ad (no fill / no Google services / offline),
  /// so store reviewers and users on devices without ads are never locked out of core features.
  static const Duration adUnavailableGrace = Duration(minutes: 30);

  /// null = GDPR not applicable; true = EEA user consented to personalized ads; false = non-personalized ads only.
  bool? _unityGdprConsent;
  bool _gdprApplies = true;
  bool _adsAllowed = false;
  final ValueNotifier<bool> adsAllowedNotifier = ValueNotifier<bool>(false);
  static bool mayRequest(ConsentStatus status, bool canRequest) =>
      canRequest && (status == ConsentStatus.obtained || status == ConsentStatus.notRequired);
  static bool canInitUnity({
    required bool adsAllowed,
    required bool isAndroid,
    required bool adsLive,
  }) =>
      adsAllowed && isAndroid && adsLive;
  InterstitialAd? _cachedInterstitial;
  RewardedAd? _cachedRewarded;

  void _setAdsAllowed(bool allowed) {
    _consent.update(allowed);
    _adsAllowed = allowed;
    if (!allowed) {
      _unityRewardedReady = false;
      _unityInterstitialReady = false;
      _cachedInterstitial?.dispose();
      _cachedInterstitial = null;
      _cachedRewarded?.dispose();
      _cachedRewarded = null;
    }
    if (adsAllowedNotifier.value != allowed) {
      adsAllowedNotifier.value = allowed;
    }
  }

  /// Resolves the GDPR privacy flag for Unity Ads from the UMP status and IAB TCF v2 purpose consents.
  /// - Non-EEA (`gdprApplies == false`): returns `null`.
  /// - EEA (`gdprApplies == true`): returns `true` only when Purposes 1, 3, and 4 are granted; otherwise `false`.
  static bool? resolveUnityGdprConsent({
    required bool gdprApplies,
    required String? iabPurposeConsents,
  }) {
    if (!gdprApplies) return null;
    if (iabPurposeConsents == null || iabPurposeConsents.length < 4) return false;
    return iabPurposeConsents[0] == '1' &&
        iabPurposeConsents[2] == '1' &&
        iabPurposeConsents[3] == '1';
  }

  bool get isSdkReady => _adsAllowed && _sdkReady && _isAndroidSupported && adsLiveEnabled;
  bool get isUnityReady => _adsAllowed && _unityReady && _isAndroidSupported && adsLiveEnabled;
  bool get hasAnyAdNetworkReady => isSdkReady || isUnityReady;

  Future<void> init() async {
    if (_initialized) return;
    if (_initFuture != null) return _initFuture!;
    _initFuture = _doInit();
    try {
      await _initFuture;
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _doInit() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      var salt = prefs.getString(_kInstallSalt);
      if (salt == null || salt.length < 16) {
        final rng = Random.secure();
        salt = List.generate(24, (_) => rng.nextInt(16).toRadixString(16)).join();
        await prefs.setString(_kInstallSalt, salt);
      }
      _installSalt = salt;

      var firstMs = prefs.getInt(_kFirstInstallMs);
      if (firstMs == null || firstMs <= 0 || firstMs > nowMs) {
        firstMs = nowMs;
        await prefs.setInt(_kFirstInstallMs, firstMs);
      }
      _firstInstallMs = firstMs;
      _lastInterstitialMs = prefs.getInt(_kLastInterstitialMs) ?? 0;

      final signedAdFree = prefs.getString(_kAdFreeFlag);
      isAdFree = signedAdFree != null &&
          signedAdFree == EdgeTtsService.sha256HexUpper('DM_ADFREE_V1|$_installSalt|true');

      if (_isAndroidSupported && adsLiveEnabled) {
        // Google UMP consent (GDPR / EEA / UK) MUST be gathered before any ad SDK request.
        final canRequestGoogleAds = await _gatherConsent();
        if (canRequestGoogleAds) {
          try {
            await MobileAds.instance.initialize();
            _sdkReady = true;
            _preloadInterstitial();
            _preloadRewarded();
          } catch (e) {
            debugPrint('MobileAds init skipped/failed: $e');
            _sdkReady = false;
          }
        } else {
          debugPrint('AdMob disabled: user consent not available.');
        }
        // Only initialize Unity Ads when ads are legally permitted (or outside EEA when UMP does not apply).
        if (canRequestGoogleAds) {
          await _initUnityAds();
        } else {
          debugPrint('Unity Ads disabled: GDPR applies and user consent is not available.');
        }
      }

      _initialized = true;
    } catch (e) {
      debugPrint('AdService init error: $e');
    }
  }

  /// Runs Google's User Messaging Platform (UMP) flow. Returns `canRequestAds`.
  /// Also derives the privacy flag handed to Unity Ads (non-personalized unless GDPR is not applicable).
  Future<bool> _gatherConsent() async {
    _setAdsAllowed(false);
    try {
      final infoDone = Completer<bool>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          if (!infoDone.isCompleted) infoDone.complete(true);
        },
        (FormError e) {
          debugPrint('UMP consent info update failed: ${e.message}');
          if (!infoDone.isCompleted) infoDone.complete(false);
        },
      );
      final infoOk = await infoDone.future.timeout(const Duration(seconds: 12), onTimeout: () => false);
      if (infoOk) {
        await ConsentForm.loadAndShowConsentFormIfRequired((FormError? e) {
          if (e != null) debugPrint('UMP consent form error: ${e.message}');
        });
      }
    } catch (e) {
      debugPrint('UMP consent flow unavailable: $e');
    }
    return _refreshConsentStatus();
  }

  /// Reads current UMP consent state without presenting a form again.
  Future<bool> _refreshConsentStatus({bool publish = true}) async {
    var canRequest = false;
    try {
      canRequest = await ConsentInformation.instance.canRequestAds();
    } catch (_) {}
    try {
      final status = await ConsentInformation.instance.getConsentStatus();
      if (!mayRequest(status, canRequest)) {
        _gdprApplies = true;
        _unityGdprConsent = false;
        _setAdsAllowed(false);
        return false;
      }
      _gdprApplies = status != ConsentStatus.notRequired;
      final prefs = await SharedPreferences.getInstance();
      final purposeConsents = prefs.getString('IABTCF_PurposeConsents');
      _unityGdprConsent = resolveUnityGdprConsent(
        gdprApplies: _gdprApplies,
        iabPurposeConsents: purposeConsents,
      );
    } catch (_) {
      _gdprApplies = true;
      _unityGdprConsent = false;
      _setAdsAllowed(false);
      return false;
    }
    if (publish) _setAdsAllowed(canRequest);
    return canRequest;
  }

  /// Whether the "Privacy options" entry must be shown in Settings (required by UMP in the EEA/UK).
  Future<bool> isPrivacyOptionsRequired() async {
    try {
      await init();
      final s = await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
      return s == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  bool _privacyFormOpen = false;
  Future<void> showPrivacyOptions() async {
    if (_privacyFormOpen) return;
    _privacyFormOpen = true;
    _setAdsAllowed(false);
    try {
      final done = Completer<void>();
      await ConsentForm.showPrivacyOptionsForm((FormError? e) {
        if (e != null) debugPrint('UMP privacy options error: ${e.message}');
        if (!done.isCompleted) done.complete();
      });
      await done.future.timeout(const Duration(seconds: 60));
      // Refresh consent state WITHOUT re-showing loadAndShowConsentFormIfRequired.
      final canRequest = await _refreshConsentStatus(publish: false);
      final gdpr = _unityGdprConsent;
      if (gdpr != null) {
        try {
          await UnityAds.setPrivacyConsent(PrivacyConsentType.gdpr, gdpr);
        } catch (e) {
          debugPrint('UnityAds consent update error: $e');
          if (_unityReady) return;
        }
      }
      _setAdsAllowed(canRequest);
      if (canRequest && !_sdkReady && _isAndroidSupported && adsLiveEnabled) {
        try {
          await MobileAds.instance.initialize();
          _sdkReady = true;
          _preloadInterstitial();
          _preloadRewarded();
        } catch (e) {
          debugPrint('MobileAds re-init error: $e');
        }
      }
      if (canRequest && !_unityReady && _isAndroidSupported && adsLiveEnabled) {
        await _initUnityAds();
      }
    } catch (e) {
      debugPrint('UMP privacy options unavailable: $e');
    } finally {
      _privacyFormOpen = false;
    }
  }

  Future<void> _initUnityAds() async {
    if (_unityReady || !canInitUnity(adsAllowed: _adsAllowed, isAndroid: _isAndroidSupported, adsLive: adsLiveEnabled)) {
      return;
    }
    try {
      final gdpr = _unityGdprConsent;
      if (gdpr != null) {
        await UnityAds.setPrivacyConsent(PrivacyConsentType.gdpr, gdpr);
      }
      final completer = Completer<bool>();
      await UnityAds.init(
        gameId: unityAndroidGameId,
        testMode: false,
        onComplete: () {
          _unityReady = true;
          _preloadUnityInterstitial();
          _preloadUnityRewarded();
          if (!completer.isCompleted) completer.complete(true);
        },
        onFailed: (error, message) {
          debugPrint('UnityAds init failed ($error): $message');
          _unityReady = false;
          if (!completer.isCompleted) completer.complete(false);
        },
      );
      await completer.future.timeout(const Duration(seconds: 10), onTimeout: () => false);
    } catch (e) {
      debugPrint('UnityAds init exception: $e');
      _unityReady = false;
    }
  }

  void _preloadUnityInterstitial() {
    final epoch = _consent.epoch;
    if (!isUnityReady || isAdFree) return;
    try {
      UnityAds.load(
        placementId: unityInterstitialPlacementId,
        onComplete: (_) => _unityInterstitialReady = _canPresent(epoch),
        onFailed: (_, __, ___) => _unityInterstitialReady = false,
      );
    } catch (_) {
      _unityInterstitialReady = false;
    }
  }

  void _preloadUnityRewarded() {
    final epoch = _consent.epoch;
    if (!isUnityReady || isAdFree) return;
    try {
      UnityAds.load(
        placementId: unityRewardedPlacementId,
        onComplete: (_) => _unityRewardedReady = _canPresent(epoch),
        onFailed: (_, __, ___) => _unityRewardedReady = false,
      );
    } catch (_) {
      _unityRewardedReady = false;
    }
  }

  void _preloadInterstitial() {
    if (!isSdkReady || _loadingInterstitial || _cachedInterstitial != null || isAdFree) return;
    final epoch = _consent.epoch;
    _loadingInterstitial = true;
    try {
      InterstitialAd.load(
        adUnitId: androidInterstitialUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingInterstitial = false;
            if (!_canPresent(epoch)) { ad.dispose(); return; }
            _cachedInterstitial = ad;
          },
          onAdFailedToLoad: (_) {
            _loadingInterstitial = false;
            _cachedInterstitial = null;
          },
        ),
      );
    } catch (_) {
      _loadingInterstitial = false;
    }
  }

  void _preloadRewarded() {
    if (!isSdkReady || _loadingRewarded || _cachedRewarded != null || isAdFree) return;
    final epoch = _consent.epoch;
    _loadingRewarded = true;
    try {
      RewardedAd.load(
        adUnitId: androidRewardedUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _loadingRewarded = false;
            if (!_canPresent(epoch)) { ad.dispose(); return; }
            _cachedRewarded = ad;
          },
          onAdFailedToLoad: (_) {
            _loadingRewarded = false;
            _cachedRewarded = null;
          },
        ),
      );
    } catch (_) {
      _loadingRewarded = false;
    }
  }

  /// Pure deterministic SHA-256 signature for a time-limited section pass.
  static String computePassSignature({
    required String installSalt,
    required String section,
    required int expMs,
    required int grantedAtMs,
  }) {
    return EdgeTtsService.sha256HexUpper('DM_PASS_V1|$installSalt|$section|$expMs|$grantedAtMs');
  }

  /// Verifies a signed pass record and rejects tampered storage OR clock rollback!
  static Duration? verifySignedPass({
    required String? rawRecord,
    required String installSalt,
    required String section,
    required int maxHours,
    required int nowMs,
  }) {
    if (rawRecord == null || rawRecord.isEmpty) return null;
    final parts = rawRecord.split('|');
    if (parts.length != 3) return null;
    final expMs = int.tryParse(parts[0]);
    final grantedAtMs = int.tryParse(parts[1]);
    final sig = parts[2];
    if (expMs == null || grantedAtMs == null) return null;

    final expected = computePassSignature(
      installSalt: installSalt,
      section: section,
      expMs: expMs,
      grantedAtMs: grantedAtMs,
    );
    if (sig != expected) return null;

    if (nowMs + const Duration(minutes: 2).inMilliseconds < grantedAtMs) return null;
    final remainingMs = expMs - nowMs;
    if (remainingMs <= 0) return null;
    final maxAllowedMs = Duration(hours: maxHours, minutes: 5).inMilliseconds;
    if (remainingMs > maxAllowedMs) return null;

    return Duration(milliseconds: remainingMs);
  }

  Future<bool> hasUsedFreeTrial(String section) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('dm_ad_trial_$section') ?? false;
  }

  Future<void> markFreeTrialUsed(String section) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dm_ad_trial_$section', true);
  }

  Future<Duration?> getRemainingPass(String section, AppState appState) async {
    await init();
    if (appState.devUnlockAll || isAdFree) {
      return Duration(hours: passHours[section] ?? 3);
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('dm_ad_pass_$section');
    return verifySignedPass(
      rawRecord: raw,
      installSalt: _installSalt,
      section: section,
      maxHours: passHours[section] ?? 3,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> grantSectionPass(String section, {Duration? duration}) async {
    await init();
    final hours = passHours[section] ?? 3;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expMs = nowMs + (duration ?? Duration(hours: hours)).inMilliseconds;
    final sig = computePassSignature(
      installSalt: _installSalt,
      section: section,
      expMs: expMs,
      grantedAtMs: nowMs,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('dm_ad_pass_$section', '$expMs|$nowMs|$sig');
    await prefs.setBool('dm_ad_trial_$section', true);
  }

  static bool _isSinkholeAddress(List<InternetAddress> addrs) {
    if (addrs.isEmpty) return true;
    for (final addr in addrs) {
      if (addr.address == '0.0.0.0' ||
          addr.address == '127.0.0.1' ||
          addr.address == '::' ||
          addr.address == '::1') {
        return true;
      }
    }
    return false;
  }

  Future<bool> _isHostReachableForAds(String host) async {
    try {
      final res = await InternetAddress.lookup(host).timeout(const Duration(seconds: 4));
      return !_isSinkholeAddress(res);
    } catch (_) {
      return false;
    }
  }

  /// Detects DNS-level ad blockers (AdGuard, Private DNS, Blokada) without punishing offline
  /// or Huawei HMS / Google-restricted users where Unity Ads is still reachable.
  Future<bool> detectAdBlocker() async {
    bool hasInternet = false;
    try {
      final g = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 4));
      if (g.isNotEmpty) hasInternet = true;
    } catch (_) {}
    if (!hasInternet) {
      try {
        final cf = await InternetAddress.lookup('one.one.one.one').timeout(const Duration(seconds: 4));
        if (cf.isNotEmpty) hasInternet = true;
      } catch (_) {}
    }
    if (!hasInternet) return false;

    final googleAdsOk = await _isHostReachableForAds('googleads.g.doubleclick.net');
    if (googleAdsOk) return false;

    final unityAdsOk = await _isHostReachableForAds('config.unityads.unity3d.com');
    return !unityAdsOk;
  }

  /// Interstitial Ad trigger with 24h new-user grace period + 6-minute cooldown + dev exemption.
  /// Tries AdMob first, then falls back to Unity Ads (Huawei HMS / AdMob No-Fill).
  Future<void> maybeShowInterstitial(AppState appState) async {
    await init();
    if (appState.devUnlockAll || isAdFree || !hasAnyAdNetworkReady) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _firstInstallMs < const Duration(hours: newUserGraceHours).inMilliseconds) return;
    if (nowMs - _lastInterstitialMs < const Duration(minutes: interstitialCooldownMinutes).inMilliseconds) return;

    final epoch = _consent.epoch;
    final ad = isSdkReady ? _cachedInterstitial : null;
    if (ad != null) {
      _cachedInterstitial = null;
      _lastInterstitialMs = nowMs;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLastInterstitialMs, nowMs);

      try {
        ad.fullScreenContentCallback = FullScreenContentCallback(
          onAdDismissedFullScreenContent: (a) {
            a.dispose();
            _preloadInterstitial();
          },
          onAdFailedToShowFullScreenContent: (a, _) {
            a.dispose();
            _preloadInterstitial();
          },
        );
        if (!_canPresent(epoch)) { ad.dispose(); return; }
        await ad.show();
        return;
      } catch (_) {
        ad.dispose();
        _preloadInterstitial();
      }
    } else if (isSdkReady) {
      _preloadInterstitial();
    }

    // Unity Ads Interstitial fallback (HMS Huawei or AdMob cache miss)
    if (isUnityReady && _unityInterstitialReady) {
      _unityInterstitialReady = false;
      _lastInterstitialMs = nowMs;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLastInterstitialMs, nowMs);
      try {
        if (!_canPresent(epoch)) return;
        await UnityAds.showVideoAd(
          placementId: unityInterstitialPlacementId,
          onComplete: (_) => _preloadUnityInterstitial(),
          onSkipped: (_) => _preloadUnityInterstitial(),
          onFailed: (_, __, ___) => _preloadUnityInterstitial(),
        );
      } catch (_) {
        _preloadUnityInterstitial();
      }
    } else if (isUnityReady) {
      _preloadUnityInterstitial();
    }
  }

  /// Shows a Unity Ads Rewarded Video (used as automatic fallback when AdMob is unavailable or fails).
  Future<({bool earned, String? errorMsg})> _showUnityRewardedFallback() async {
    if (!isUnityReady) {
      await _initUnityAds();
    }
    if (!isUnityReady) {
      return (
        earned: false,
        errorMsg: trUi('تعذّر تشغيل خدمة الإعلانات على هذا الجهاز حالياً. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.'),
      );
    }

    final epoch = _consent.epoch;
    if (!_unityRewardedReady) {
      final loadCompleter = Completer<({bool ok, String? errorMsg})>();
      try {
        await UnityAds.load(
          placementId: unityRewardedPlacementId,
          onComplete: (_) {
            _unityRewardedReady = _canPresent(epoch);
            if (!loadCompleter.isCompleted) loadCompleter.complete((ok: true, errorMsg: null));
          },
          onFailed: (_, err, msg) {
            _unityRewardedReady = false;
            if (!loadCompleter.isCompleted) {
              loadCompleter.complete((
                ok: false,
                errorMsg: trUiFmt('تعذّر تحميل الإعلان حالياً ({0}). تأكد من الإنترنت وحاول بعد قليل.', [err]),
              ));
            }
          },
        );
      } catch (_) {
        if (!loadCompleter.isCompleted) {
          loadCompleter.complete((ok: false, errorMsg: trUi('تعذّر تحميل الإعلان حالياً، حاول مرة أخرى.')));
        }
      }
      final loaded = await loadCompleter.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => (ok: false, errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_timeout_err')),
      );
      if (!loaded.ok) {
        return (earned: false, errorMsg: loaded.errorMsg);
      }
    }

    _unityRewardedReady = false;
    final showCompleter = Completer<({bool earned, String? errorMsg})>();
    try {
      if (!_canPresent(epoch)) return (earned: false, errorMsg: null);
      await UnityAds.showVideoAd(
        placementId: unityRewardedPlacementId,
        onComplete: (_) {
          _preloadUnityRewarded();
          if (!showCompleter.isCompleted) {
            showCompleter.complete((earned: true, errorMsg: null));
          }
        },
        onSkipped: (_) {
          lastRewardSkipped = true;
          _preloadUnityRewarded();
          if (!showCompleter.isCompleted) {
            showCompleter.complete((
              earned: false,
              errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_skip_err'),
            ));
          }
        },
        onFailed: (_, err, __) {
          _preloadUnityRewarded();
          if (!showCompleter.isCompleted) {
            showCompleter.complete((
              earned: false,
              errorMsg: '${AppStrings.t(AppStrings.currentLang, 'ad_show_err')} ($err)',
            ));
          }
        },
      );
    } catch (_) {
      _preloadUnityRewarded();
      if (!showCompleter.isCompleted) {
        showCompleter.complete((earned: false, errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_show_err')));
      }
    }
    return showCompleter.future.timeout(
      const Duration(seconds: 120),
      onTimeout: () => (
        earned: false,
        errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_show_err'),
      ),
    );
  }

  /// Shows a Rewarded Ad on Android strictly (NO fail-open bypass on Android!).
  /// Tries Google AdMob first; automatically falls back to Unity Ads on Huawei HMS or AdMob load failure.
  /// Returns `(earned: true)` ONLY when the user finishes watching the ad (or on non-Android platforms).
  Future<({bool earned, String? errorMsg})> showRewardedAdForPass() async {
    lastRewardSkipped = false;
    await init();
    if (!_isAndroidSupported) {
      return (earned: true, errorMsg: null);
    }
    if (!_adsAllowed) {
      return (
        earned: false,
        errorMsg: trUi('تعذّر تشغيل خدمة الإعلانات على هذا الجهاز حالياً. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.'),
      );
    }
    if (!isSdkReady) {
      return _showUnityRewardedFallback();
    }

    // Step 1: Obtain a loaded AdMob RewardedAd (15s timeout applies ONLY to loading, never to watching!)
    final epoch = _consent.epoch;
    RewardedAd? adToShow = _cachedRewarded;
    _cachedRewarded = null;

    if (adToShow == null) {
      final loadCompleter = Completer<({RewardedAd? ad, String? errorMsg})>();
      try {
        RewardedAd.load(
          adUnitId: androidRewardedUnitId,
          request: const AdRequest(),
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: (ad) {
              if (!loadCompleter.isCompleted) {
                loadCompleter.complete((ad: ad, errorMsg: null));
              } else {
                ad.dispose();
              }
            },
            onAdFailedToLoad: (err) {
              if (!loadCompleter.isCompleted) {
                final hint = err.code == 3
                    ? AppStrings.t(AppStrings.currentLang, 'ad_no_fill_err')
                    : '${AppStrings.t(AppStrings.currentLang, 'ad_load_err')} (${err.code})';
                loadCompleter.complete((ad: null, errorMsg: hint));
              }
            },
          ),
        );
      } catch (_) {
        if (!loadCompleter.isCompleted) {
          loadCompleter.complete((ad: null, errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_load_err')));
        }
      }

      final loaded = await loadCompleter.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          final result = (ad: null, errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_timeout_err'));
          if (!loadCompleter.isCompleted) loadCompleter.complete(result);
          return result;
        },
      );
      final loadedAd = loaded.ad;
      if (!_canPresent(epoch)) {
        loadedAd?.dispose();
        return (earned: false, errorMsg: null);
      }
      if (loadedAd == null) {
        // Automatic Unity Ads fallback on AdMob No-Fill / timeout / failure
        if (isUnityReady) {
          return _showUnityRewardedFallback();
        }
        return (earned: false, errorMsg: loaded.errorMsg ?? AppStrings.t(AppStrings.currentLang, 'ad_load_err'));
      }
      adToShow = loadedAd;
    }

    final RewardedAd readyAd = adToShow;

    // Step 2: Show the loaded ad with NO playback timeout (supports 30-60s multi-ad rewarded chains!)
    final showCompleter = Completer<({bool earned, String? errorMsg})>();
    bool rewarded = false;

    readyAd.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) async {
        a.dispose();
        _preloadRewarded();
        if (!rewarded) {
          // Small grace window in case Android fires onUserEarnedReward right after dismiss
          await Future.delayed(const Duration(milliseconds: 250));
          if (!rewarded) lastRewardSkipped = true;
        }
        if (!showCompleter.isCompleted) {
          showCompleter.complete((
            earned: rewarded,
            errorMsg: rewarded ? null : AppStrings.t(AppStrings.currentLang, 'ad_skip_err'),
          ));
        }
      },
      onAdFailedToShowFullScreenContent: (a, err) async {
        a.dispose();
        _preloadRewarded();
        if (!showCompleter.isCompleted) {
          if (isUnityReady) {
            final fallbackRes = await _showUnityRewardedFallback();
            if (!showCompleter.isCompleted) showCompleter.complete(fallbackRes);
            return;
          }
          showCompleter.complete((
            earned: false,
            errorMsg: '${AppStrings.t(AppStrings.currentLang, 'ad_show_err')} (${err.code})',
          ));
        }
      },
    );

    try {
      if (!_canPresent(epoch)) {
        readyAd.dispose();
        return (earned: false, errorMsg: null);
      }
      await readyAd.show(
        onUserEarnedReward: (_, __) {
          rewarded = true;
        },
      );
    } catch (_) {
      readyAd.dispose();
      _preloadRewarded();
      if (!showCompleter.isCompleted) {
        if (isUnityReady) {
          return _showUnityRewardedFallback();
        }
        showCompleter.complete((earned: false, errorMsg: AppStrings.t(AppStrings.currentLang, 'ad_show_err')));
      }
    }

    return showCompleter.future;
  }
}

/// Non-intrusive Banner Ad slot (waits for AdService.init(), hidden in dev/ad-free mode or iOS).
class AdBannerSlot extends StatefulWidget {
  final AppState appState;
  final bool useBottomSafeArea;

  const AdBannerSlot({super.key, required this.appState, this.useBottomSafeArea = true});

  @override
  State<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends State<AdBannerSlot> {
  BannerAd? _bannerAd;
  bool _loaded = false;
  bool _useUnityFallback = false;
  bool _unityFailed = false;

  @override
  void initState() {
    super.initState();
    AdService().adsAllowedNotifier.addListener(_onConsentChanged);
    _loadBanner();
  }

  void _onConsentChanged() {
    if (!mounted) return;
    if (!AdService().adsAllowedNotifier.value) {
      _bannerAd?.dispose();
      _bannerAd = null;
      setState(() {
        _loaded = false;
        _useUnityFallback = false;
      });
    } else if (_bannerAd == null && !_useUnityFallback) {
      _loadBanner();
    }
  }

  Future<void> _loadBanner() async {
    if (widget.appState.devUnlockAll || AdService().isAdFree || !AdService.adsLiveEnabled) return;
    if (kIsWeb || !Platform.isAndroid) return;
    await AdService().init();
    if (!mounted || _bannerAd != null || _useUnityFallback) return;
    if (!AdService().isSdkReady) {
      if (AdService().isUnityReady) {
        setState(() => _useUnityFallback = true);
      }
      return;
    }
    try {
      final ad = BannerAd(
        adUnitId: AdService.androidBannerUnitId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (loadedAd) {
            if (!mounted || !identical(_bannerAd, loadedAd) || !AdService().isSdkReady) return;
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (failedAd, _) {
            if (!mounted || !identical(_bannerAd, failedAd)) return;
            failedAd.dispose();
            if (mounted) {
              setState(() {
                _bannerAd = null;
                _loaded = false;
                if (AdService().isUnityReady) _useUnityFallback = true;
              });
            }
          },
        ),
      );
      _bannerAd = ad;
      ad.load();
    } catch (_) {
      _bannerAd = null;
      if (mounted && AdService().isUnityReady) {
        setState(() => _useUnityFallback = true);
      }
    }
  }

  @override
  void dispose() {
    AdService().adsAllowedNotifier.removeListener(_onConsentChanged);
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.appState.devUnlockAll ||
        AdService().isAdFree ||
        !AdService.adsLiveEnabled ||
        !AdService().adsAllowedNotifier.value) {
      return const SizedBox.shrink();
    }
    if (_loaded && _bannerAd != null && AdService().isSdkReady) {
      final adBox = Container(
        alignment: Alignment.center,
        width: double.infinity,
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!),
      );
      return widget.useBottomSafeArea ? SafeArea(top: false, child: adBox) : adBox;
    }
    if (_useUnityFallback && !_unityFailed && AdService().isUnityReady) {
      final unityBox = Container(
        alignment: Alignment.center,
        width: double.infinity,
        child: UnityBannerAd(
          placementId: AdService.unityBannerPlacementId,
          size: BannerSize.standard,
          onFailed: (_, __, ___) {
            if (mounted) setState(() => _unityFailed = true);
          },
        ),
      );
      return widget.useBottomSafeArea ? SafeArea(top: false, child: unityBox) : unityBox;
    }
    return const SizedBox.shrink();
  }
}

/// Clean Rewarded-Pass Gate for high-value sections (Shadowing 3h, Phone Call 3h, Exams 3h).
/// - First visit is automatically FREE!
/// - Subsequent visits require watching 1 Rewarded Ad (strictly enforced on Android, with Ad-Blocker check).
class AdPassGateWidget extends StatefulWidget {
  final AppState appState;
  final String sectionKey;
  final String sectionTitleAr;
  final String benefitDescriptionAr;
  final IconData icon;
  final Widget child;

  const AdPassGateWidget({
    super.key,
    required this.appState,
    required this.sectionKey,
    required this.sectionTitleAr,
    required this.benefitDescriptionAr,
    required this.icon,
    required this.child,
  });

  @override
  State<AdPassGateWidget> createState() => _AdPassGateWidgetState();
}

class _AdPassGateWidgetState extends State<AdPassGateWidget> with WidgetsBindingObserver {
  bool _checking = true;
  bool _unlocked = false;
  bool _loadingAd = false;
  String? _errorMsg;
  Duration? _remaining;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _unlocked) {
      _refreshRemainingFromClock();
    }
  }

  Future<void> _refreshRemainingFromClock() async {
    if (!mounted || widget.appState.devUnlockAll || AdService().isAdFree) return;
    final rem = await AdService().getRemainingPass(widget.sectionKey, widget.appState);
    if (!mounted) return;
    if (rem == null || rem.inSeconds <= 0) {
      _countdownTimer?.cancel();
      setState(() {
        _remaining = null;
        _unlocked = false;
      });
    } else {
      setState(() => _remaining = rem);
    }
  }

  void _startCountdownTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _refreshRemainingFromClock();
    });
  }

  Future<void> _checkAccess() async {
    final ad = AdService();
    if (widget.appState.devUnlockAll || ad.isAdFree) {
      if (mounted) setState(() { _unlocked = true; _checking = false; });
      return;
    }
    final rem = await ad.getRemainingPass(widget.sectionKey, widget.appState);
    if (rem != null && rem.inSeconds > 0) {
      if (mounted) {
        setState(() { _unlocked = true; _remaining = rem; _checking = false; });
        _startCountdownTimer();
      }
      return;
    }
    final usedTrial = await ad.hasUsedFreeTrial(widget.sectionKey);
    if (!usedTrial) {
      await ad.markFreeTrialUsed(widget.sectionKey);
      if (mounted) setState(() { _unlocked = true; _checking = false; });
      return;
    }
    if (mounted) setState(() { _unlocked = false; _checking = false; });
  }

  Future<void> _watchAdToUnlock() async {
    if (_loadingAd) return;
    setState(() {
      _loadingAd = true;
      _errorMsg = null;
    });

    final blocked = await AdService().detectAdBlocker();
    if (blocked) {
      if (mounted) {
        setState(() {
          _loadingAd = false;
          _errorMsg = AppStrings.t(widget.appState.nativeLanguage, 'ad_blocker_err');
        });
      }
      return;
    }

    final result = await AdService().showRewardedAdForPass();
    // If NO ad could be served (no fill / no Google services / offline) do not lock the user out:
    // grant a short grace pass. Closing/skipping an ad on purpose never earns the grace pass.
    final adUnavailable = !result.earned && !AdService().lastRewardSkipped;
    if (!result.earned && !adUnavailable) {
      if (mounted) {
        setState(() {
          _loadingAd = false;
          _errorMsg = result.errorMsg ?? AppStrings.t(widget.appState.nativeLanguage, 'ad_load_err');
        });
      }
      return;
    }

    await AdService().grantSectionPass(
      widget.sectionKey,
      duration: adUnavailable ? AdService.adUnavailableGrace : null,
    );
    final rem = await AdService().getRemainingPass(widget.sectionKey, widget.appState);
    if (!mounted) return;
    setState(() {
      _loadingAd = false;
      _unlocked = true;
      _remaining = rem;
    });
    if (rem != null && rem.inSeconds > 0) {
      _startCountdownTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final hrs = AdService.passHours[widget.sectionKey] ?? 3;
    if (_unlocked) {
      final rem = _remaining;
      if (rem == null || widget.appState.devUnlockAll || AdService().isAdFree) {
        return widget.child;
      }
      final totalSec = hrs * 3600;
      final ratio = (rem.inSeconds / totalSec).clamp(0.0, 1.0);
      final barColor = rem.inMinutes < 10
          ? Colors.redAccent
          : (rem.inMinutes < 30 ? Colors.amber : const Color(0xFF0E9F6E));
      return Column(
        children: [
          Expanded(child: widget.child),
          Material(
            elevation: 2,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            widget.sectionTitleAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          AppStrings.passRemainingLabel(widget.appState.nativeLanguage, rem),
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: barColor),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 4,
                        color: barColor,
                        backgroundColor: barColor.withValues(alpha: 0.2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.sectionTitleAr)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: const Color(0xFF0E9F6E).withValues(alpha: 0.15),
                    child: Icon(widget.icon, size: 36, color: const Color(0xFF0E9F6E)),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${AppStrings.t(widget.appState.nativeLanguage, 'ad_unlock_title_prefix')} ${widget.sectionTitleAr} ${AppStrings.t(widget.appState.nativeLanguage, 'ad_unlock_title_mid')} $hrs ${AppStrings.t(widget.appState.nativeLanguage, 'ad_unlock_title_suffix')}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(widget.benefitDescriptionAr, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600, height: 1.45)),
                  if (_errorMsg != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                      child: Text(_errorMsg!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5, height: 1.4)),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0E9F6E),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _loadingAd ? null : _watchAdToUnlock,
                      icon: _loadingAd
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.play_circle_fill_rounded),
                      label: Text(
                        _loadingAd
                            ? AppStrings.t(widget.appState.nativeLanguage, 'ad_loading')
                            : '${AppStrings.t(widget.appState.nativeLanguage, 'ad_watch_btn_prefix')} $hrs ${AppStrings.t(widget.appState.nativeLanguage, 'ad_watch_btn_suffix')}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  if (_remaining != null) ...[
                    const SizedBox(height: 8),
                    Text(trUiFmt('المتبقي: {0} س', [_remaining!.inHours]), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdConsentWindow {
  int _epoch = 0;
  bool _allowed = false;
  int get epoch => _epoch;
  void update(bool allowed) {
    if (_allowed != allowed) _epoch++;
    _allowed = allowed;
  }
  bool allows(int started) => _allowed && started == _epoch;
}
