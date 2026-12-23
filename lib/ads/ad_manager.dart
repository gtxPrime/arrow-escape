import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

import '../core/app_colors.dart';
import '../core/constants.dart';

/// Outcome of a rewarded-ad request.
enum RewardResult {
  /// The user watched to the end: grant the reward.
  rewarded,

  /// The ad showed but was closed early: no reward.
  dismissed,

  /// No ad could be shown (no fill, offline, no consent): no reward.
  unavailable,
}

/// Central ad orchestrator — consent, banner readiness, interstitial pacing
/// and rewarded ads.
///
/// Rules:
///   * Rewards are only ever granted for a completed *rewarded* ad. There is
///     no free fallback and interstitials never grant rewards (AdMob policy).
///   * Interstitials only show at a natural break (tapping "Next Level"),
///     never before level [AppConstants.interstitialFirstLevel], never in the
///     first minutes of a session, and with both a level gap and a time gap
///     since the last full-screen ad (interstitial OR rewarded).
///   * Ads are only requested after the UMP consent flow allows it.
class AdManager {
  // ── Readiness ────────────────────────────────────────────────────────────────
  /// True once consent allows requests and the SDK is initialised. Banners
  /// listen to this before loading.
  final ValueNotifier<bool> ready = ValueNotifier(false);
  bool _initStarted = false;

  // ── AdMob state ──────────────────────────────────────────────────────────────
  InterstitialAd? _admobInterstitial;
  RewardedAd? _admobRewarded;
  int _interstitialRetry = 0;
  int _rewardedRetry = 0;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;

  // ── Unity Ads state ──────────────────────────────────────────────────────────
  bool _isUnityInitialized = false;
  bool _isUnityInterstitialLoaded = false;
  bool _isUnityRewardedLoaded = false;

  // ── Pacing ───────────────────────────────────────────────────────────────────
  final DateTime _sessionStart = DateTime.now();
  DateTime? _lastFullscreenClosedAt;
  int _levelsSinceLastInterstitial = 0;
  bool _showingFullscreen = false;

  /// True while any full-screen ad is on screen.
  bool get isShowingFullscreen => _showingFullscreen;

  /// True for a few seconds after a full-screen ad closes. The game uses this
  /// to avoid treating "returned from ad" as "returned from background".
  bool get justClosedFullscreen {
    final t = _lastFullscreenClosedAt;
    return t != null && DateTime.now().difference(t).inSeconds < 3;
  }

  // ── Initialization ────────────────────────────────────────────────────────────

  /// Runs the UMP consent flow, then initialises the ad SDKs. Safe to call
  /// more than once. Call after the first frame so the consent form can show.
  Future<void> initialize() async {
    if (_initStarted) return;
    _initStarted = true;

    if (AppConstants.enableAdMob) {
      await _gatherConsent();
      // Returning users who already consented can start immediately; this
      // also covers regions where no consent is required.
      if (await _canRequestAds()) {
        try {
          await MobileAds.instance.initialize();
        } catch (e) {
          debugPrint('MobileAds init error: $e');
        }
        ready.value = true;
        _loadAdmobInterstitial();
        _loadAdmobRewarded();
      }
    }

    if (AppConstants.enableUnityAds) {
      UnityAds.init(
        gameId: AppConstants.unityGameId,
        testMode: AppConstants.unityTestMode,
        onComplete: () {
          _isUnityInitialized = true;
          ready.value = true;
          _loadUnityInterstitial();
          _loadUnityRewarded();
        },
        onFailed: (error, message) {
          _isUnityInitialized = false;
          debugPrint('Unity Ads Initialization failed: $error - $message');
        },
      );
    }
  }

  Future<void> _gatherConsent() {
    final done = Completer<void>();
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
            if (error != null) {
              debugPrint('Consent form error: ${error.message}');
            }
            if (!done.isCompleted) done.complete();
          });
        },
        (FormError error) {
          debugPrint('Consent info update failed: ${error.message}');
          if (!done.isCompleted) done.complete();
        },
      );
    } catch (e) {
      debugPrint('Consent flow error: $e');
      if (!done.isCompleted) done.complete();
    }
    // Never block ads forever on a hung consent request.
    return done.future.timeout(const Duration(seconds: 12), onTimeout: () {});
  }

  Future<bool> _canRequestAds() async {
    try {
      return await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  /// Whether the Settings screen must offer a "Privacy options" entry.
  Future<bool> isPrivacyOptionsRequired() async {
    if (!AppConstants.enableAdMob) return false;
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Re-opens the consent form so the user can change their choice.
  Future<void> showPrivacyOptions() async {
    try {
      await ConsentForm.showPrivacyOptionsForm((FormError? error) async {
        if (error != null) debugPrint('Privacy form error: ${error.message}');
        if (!ready.value && await _canRequestAds()) {
          _initStarted = false;
          await initialize();
        }
      });
    } catch (e) {
      debugPrint('Privacy options error: $e');
    }
  }

  /// One readable log line per ad request, so "no ads" can be diagnosed.
  static void logLoad(String format, [LoadAdError? error]) => debugPrint(
      error == null
          ? '[Ads] $format loaded'
          : '[Ads] $format failed: code ${error.code} (${error.message})');

  Duration _backoff(int attempt) =>
      Duration(seconds: min(300, 15 * pow(2, attempt).toInt()));

  // ── AdMob Loading ─────────────────────────────────────────────────────────────
  void _loadAdmobInterstitial() {
    if (!AppConstants.enableAdMob || !ready.value) return;
    if (_loadingInterstitial || _admobInterstitial != null) return;
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: AppConstants.admobInterstitialUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          logLoad('Interstitial');
          _loadingInterstitial = false;
          _interstitialRetry = 0;
          _admobInterstitial = ad;
          ad.setImmersiveMode(true);
        },
        onAdFailedToLoad: (error) {
          logLoad('Interstitial', error);
          _loadingInterstitial = false;
          _admobInterstitial = null;
          final delay = _backoff(_interstitialRetry++);
          Future.delayed(delay, _loadAdmobInterstitial);
        },
      ),
    );
  }

  void _loadAdmobRewarded() {
    if (!AppConstants.enableAdMob || !ready.value) return;
    if (_loadingRewarded || _admobRewarded != null) return;
    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: AppConstants.admobRewardedUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          logLoad('Rewarded');
          _loadingRewarded = false;
          _rewardedRetry = 0;
          _admobRewarded = ad;
        },
        onAdFailedToLoad: (error) {
          logLoad('Rewarded', error);
          _loadingRewarded = false;
          _admobRewarded = null;
          final delay = _backoff(_rewardedRetry++);
          Future.delayed(delay, _loadAdmobRewarded);
        },
      ),
    );
  }

  /// Waits up to [timeout] for a rewarded ad (preloaded or in flight).
  Future<RewardedAd?> _waitForRewarded(Duration timeout) async {
    if (_admobRewarded != null) return _takeRewarded();
    if (!ready.value) return null;
    _loadAdmobRewarded();
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (_admobRewarded != null) return _takeRewarded();
      if (!_loadingRewarded) break; // failed; backoff timer will retry later
    }
    return null;
  }

  RewardedAd? _takeRewarded() {
    final ad = _admobRewarded;
    _admobRewarded = null;
    return ad;
  }

  // ── Unity Ads Loading ──────────────────────────────────────────────────────────
  void _loadUnityInterstitial() {
    if (!AppConstants.enableUnityAds || !_isUnityInitialized) return;
    UnityAds.load(
      placementId: AppConstants.unityInterstitialAdId,
      onComplete: (_) => _isUnityInterstitialLoaded = true,
      onFailed: (placementId, error, message) {
        _isUnityInterstitialLoaded = false;
        Future.delayed(const Duration(seconds: 60), _loadUnityInterstitial);
      },
    );
  }

  void _loadUnityRewarded() {
    if (!AppConstants.enableUnityAds || !_isUnityInitialized) return;
    UnityAds.load(
      placementId: AppConstants.unityRewardedAdId,
      onComplete: (_) => _isUnityRewardedLoaded = true,
      onFailed: (placementId, error, message) {
        _isUnityRewardedLoaded = false;
        Future.delayed(const Duration(seconds: 60), _loadUnityRewarded);
      },
    );
  }

  /// True when a rewarded ad can be shown without waiting.
  bool get isRewardedReady =>
      _admobRewarded != null ||
      (AppConstants.enableUnityAds && _isUnityRewardedLoaded);

  /// Whether any ad network is switched on (controls showing ad buttons).
  bool get adsEnabled => AppConstants.enableAdMob || AppConstants.enableUnityAds;

  void _onFullscreenOpened() => _showingFullscreen = true;

  void _onFullscreenClosed() {
    _showingFullscreen = false;
    _lastFullscreenClosedAt = DateTime.now();
  }

  // ── Interstitial pacing ───────────────────────────────────────────────────────

  /// Counts a finished level towards the next interstitial. Never shows one.
  void onLevelComplete(int levelNumber) {
    _levelsSinceLastInterstitial++;
  }

  bool _interstitialAllowed(int levelNumber) {
    if (levelNumber < AppConstants.interstitialFirstLevel) return false;
    if (_levelsSinceLastInterstitial < AppConstants.interstitialEveryNLevels) {
      return false;
    }
    final now = DateTime.now();
    if (now.difference(_sessionStart).inSeconds <
        AppConstants.interstitialSessionGraceSeconds) {
      return false;
    }
    final last = _lastFullscreenClosedAt;
    if (last != null &&
        now.difference(last).inSeconds <
            AppConstants.interstitialMinSecondsBetween) {
      return false;
    }
    return true;
  }

  /// Shows an interstitial at a natural break if pacing allows. Completes
  /// once the ad is closed (or immediately if none is shown).
  Future<void> maybeShowInterstitial({required int levelNumber}) async {
    if (_showingFullscreen || !_interstitialAllowed(levelNumber)) return;

    final ad = _admobInterstitial;
    if (AppConstants.enableAdMob && ad != null) {
      _admobInterstitial = null;
      final done = Completer<void>();
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          _onFullscreenOpened();
          _levelsSinceLastInterstitial = 0;
        },
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          _onFullscreenClosed();
          _loadAdmobInterstitial();
          if (!done.isCompleted) done.complete();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          ad.dispose();
          _showingFullscreen = false;
          _loadAdmobInterstitial();
          if (!done.isCompleted) done.complete();
        },
      );
      try {
        await ad.show();
      } catch (_) {
        if (!done.isCompleted) done.complete();
      }
      return done.future;
    }

    if (AppConstants.enableUnityAds &&
        _isUnityInitialized &&
        _isUnityInterstitialLoaded) {
      final done = Completer<void>();
      _isUnityInterstitialLoaded = false;
      _onFullscreenOpened();
      _levelsSinceLastInterstitial = 0;
      void finish([_, __, ___]) {
        _onFullscreenClosed();
        _loadUnityInterstitial();
        if (!done.isCompleted) done.complete();
      }

      UnityAds.showVideoAd(
        placementId: AppConstants.unityInterstitialAdId,
        onComplete: (_) => finish(),
        onSkipped: (_) => finish(),
        onFailed: (p, e, m) => finish(),
      );
      return done.future;
    }
  }

  // ── Rewarded ──────────────────────────────────────────────────────────────────

  /// Shows a rewarded ad. [onShown] fires when the ad appears on screen.
  /// The result arrives only after the ad is closed, so callers can safely
  /// navigate or update UI when it completes.
  Future<RewardResult> showRewarded({VoidCallback? onShown}) async {
    if (_showingFullscreen) return RewardResult.unavailable;

    if (AppConstants.enableAdMob) {
      final ad = await _waitForRewarded(const Duration(seconds: 5));
      if (ad != null) return _presentAdmobRewarded(ad, onShown);
    }

    if (AppConstants.enableUnityAds &&
        _isUnityInitialized &&
        _isUnityRewardedLoaded) {
      return _presentUnityRewarded(onShown);
    }

    return RewardResult.unavailable;
  }

  Future<RewardResult> _presentAdmobRewarded(
      RewardedAd ad, VoidCallback? onShown) async {
    final done = Completer<RewardResult>();
    bool earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        _onFullscreenOpened();
        onShown?.call();
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _onFullscreenClosed();
        _loadAdmobRewarded();
        if (!done.isCompleted) {
          done.complete(earned ? RewardResult.rewarded : RewardResult.dismissed);
        }
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _showingFullscreen = false;
        _loadAdmobRewarded();
        if (!done.isCompleted) done.complete(RewardResult.unavailable);
      },
    );
    try {
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      if (!done.isCompleted) done.complete(RewardResult.unavailable);
    }
    return done.future;
  }

  Future<RewardResult> _presentUnityRewarded(VoidCallback? onShown) {
    final done = Completer<RewardResult>();
    _isUnityRewardedLoaded = false;
    _onFullscreenOpened();
    onShown?.call();
    void finish(RewardResult r) {
      _onFullscreenClosed();
      _loadUnityRewarded();
      if (!done.isCompleted) done.complete(r);
    }

    UnityAds.showVideoAd(
      placementId: AppConstants.unityRewardedAdId,
      onComplete: (_) => finish(RewardResult.rewarded),
      onSkipped: (_) => finish(RewardResult.dismissed),
      onFailed: (p, e, m) => finish(RewardResult.unavailable),
    );
    return done.future;
  }

  /// Shows a small "Loading ad…" overlay while a rewarded ad is fetched, then
  /// the ad. Shows a snackbar when nothing is available or it was closed
  /// early. Returns the [RewardResult].
  Future<RewardResult> showRewardedWithLoader(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    bool loaderOpen = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => const PopScope(canPop: false, child: _AdLoader()),
    );

    void closeLoader() {
      if (loaderOpen) {
        loaderOpen = false;
        navigator.pop();
      }
    }

    final result = await showRewarded(onShown: closeLoader);
    closeLoader();

    if (result != RewardResult.rewarded && messenger != null) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text(
            result == RewardResult.unavailable
                ? 'No video available right now. Please try again in a moment.'
                : 'Video closed early — no reward this time.',
            style: GoogleFonts.nunito(
                fontWeight: FontWeight.w800, color: Colors.white),
          ),
          backgroundColor: const Color(0xFFC0392B),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          duration: const Duration(seconds: 2),
        ));
    }
    return result;
  }

  void dispose() {
    _admobInterstitial?.dispose();
    _admobRewarded?.dispose();
  }
}

class _AdLoader extends StatelessWidget {
  const _AdLoader();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.surfaceLight, width: 2),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3), blurRadius: 24),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(
                  strokeWidth: 3.5,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Loading Ad...',
                style: GoogleFonts.nunito(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
