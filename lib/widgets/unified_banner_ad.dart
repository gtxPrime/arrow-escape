import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:provider/provider.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

import '../ads/ad_manager.dart';
import '../core/constants.dart';

/// Anchored adaptive banner (AdMob first, Unity as backup).
///
/// Waits for [AdManager.ready] (consent + SDK init) before requesting, sizes
/// itself to the full screen width, and retries a failed load once after a
/// short delay. Reserves its height while loading so the board never jumps.
class UnifiedBannerAd extends StatefulWidget {
  final String admobUnitId;
  final String unityPlacementId;

  const UnifiedBannerAd({
    super.key,
    required this.admobUnitId,
    required this.unityPlacementId,
  });

  @override
  State<UnifiedBannerAd> createState() => _UnifiedBannerAdState();
}

class _UnifiedBannerAdState extends State<UnifiedBannerAd> {
  BannerAd? _admobBanner;
  AdSize? _size;
  bool _admobLoaded = false;
  bool _admobFailed = false;
  bool _retried = false;
  AdManager? _adManager;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_adManager == null) {
      _adManager = context.read<AdManager>();
      _adManager!.ready.addListener(_onReady);
      if (!AppConstants.enableAdMob) _admobFailed = true;
      _onReady();
    }
  }

  void _onReady() {
    if (!mounted || !AppConstants.enableAdMob) return;
    if (_adManager!.ready.value && _admobBanner == null) _loadAdmobBanner();
  }

  Future<void> _loadAdmobBanner() async {
    final width = MediaQuery.of(context).size.width.truncate();
    final size =
        await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width) ??
            AdSize.banner;
    if (!mounted) return;
    setState(() => _size = size);

    _admobBanner = BannerAd(
      adUnitId: widget.admobUnitId,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          AdManager.logLoad('Banner');
          if (mounted) {
            setState(() {
              _admobLoaded = true;
              _admobFailed = false;
            });
          }
        },
        onAdFailedToLoad: (ad, error) {
          AdManager.logLoad('Banner', error);
          ad.dispose();
          _admobBanner = null;
          if (!mounted) return;
          setState(() {
            _admobLoaded = false;
            _admobFailed = true;
          });
          if (!_retried) {
            _retried = true;
            Future.delayed(const Duration(seconds: 30), () {
              if (mounted && _admobBanner == null) {
                setState(() => _admobFailed = false);
                _loadAdmobBanner();
              }
            });
          }
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _adManager?.ready.removeListener(_onReady);
    _admobBanner?.dispose();
    super.dispose();
  }

  double get _height => (_size?.height ?? 50).toDouble();

  @override
  Widget build(BuildContext context) {
    if (AppConstants.enableAdMob) {
      if (_admobLoaded && _admobBanner != null) {
        return SizedBox(
          width: _size!.width.toDouble(),
          height: _height,
          child: AdWidget(ad: _admobBanner!),
        );
      } else if (!_admobFailed) {
        return SizedBox(height: _height); // Reserve space while loading.
      }
    }

    if (AppConstants.enableUnityAds) {
      return SizedBox(
        width: 320,
        height: 50,
        child: UnityBannerAd(
          placementId: widget.unityPlacementId,
          onFailed: (placementId, error, message) {
            debugPrint('Unity Banner failed: $error - $message');
          },
        ),
      );
    }

    return const SizedBox(height: 50);
  }
}
