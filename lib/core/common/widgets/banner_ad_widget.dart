import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:smart_money_tracker/core/constants/app_strings.dart';
import 'package:smart_money_tracker/core/services/update_service.dart';

class BannerAdWidget extends ConsumerStatefulWidget {
  final bool forceBanner;
  const BannerAdWidget({super.key, this.forceBanner = false});

  @override
  ConsumerState<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends ConsumerState<BannerAdWidget>
    with WidgetsBindingObserver {
  static const int _maxRetries = 2;

  BannerAd? _bannerAd;
  AdSize? _adSize;
  bool _bannerAdIsLoaded = false;
  bool _isLoading = false;
  bool _isPaused = false;
  int? _loadedWidth;
  bool? _loadedTestMode;
  int _retryCount = 0;
  Timer? _retryTimer;

  // Google Test Banner Ad Unit IDs
  final String _testAdUnitId = Platform.isAndroid
      ? 'ca-app-pub-3940256099942544/6300978111'
      : 'ca-app-pub-3940256099942544/2934735716';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.paused) {
      _isPaused = true;
      // Release ads instantly when the device locks or the app goes to background
      // This prevents suspicious ghost ad refreshes when the user is inactive!
      _disposeAds();
    } else if (state == AppLifecycleState.resumed) {
      _isPaused = false;
      // Trigger a state rebuild to safely reload fresh ads when the user returns
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadBannerAd(
    bool isTestMode,
    int targetWidth, {
    bool isRetry = false,
  }) async {
    if (_isLoading || _isPaused || targetWidth <= 0) return;

    final bool configChanged =
        _loadedWidth != targetWidth || _loadedTestMode != isTestMode;
    if (!isRetry && _bannerAd != null && !configChanged) {
      return;
    }
    if (!isRetry && configChanged) {
      _retryCount = 0;
      _retryTimer?.cancel();
    }

    _isLoading = true;
    _loadedWidth = targetWidth;
    _loadedTestMode = isTestMode;

    // Dispose any stale ad when width or mode changed
    final oldAd = _bannerAd;
    _bannerAd = null;
    _bannerAdIsLoaded = false;
    await oldAd?.dispose();

    AdSize adSize = AdSize.banner;
    try {
      final adaptiveSize =
          await AdSize.getLargeAnchoredAdaptiveBannerAdSize(targetWidth);
      if (adaptiveSize != null) {
        adSize = adaptiveSize;
      }
    } catch (_) {}

    if (!mounted || _isPaused) {
      _isLoading = false;
      return;
    }

    final String prodAdUnitId = Platform.isAndroid
        ? AppStrings.androidBannerAdUnitId
        : 'ca-app-pub-3940256099942544/2934735716';

    final adUnitToUse = isTestMode ? _testAdUnitId : prodAdUnitId;

    final ad = BannerAd(
      adUnitId: adUnitToUse,
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (Ad loadedAd) async {
          debugPrint('$BannerAd loaded.');
          _retryTimer?.cancel();
          _retryCount = 0;
          final platformSize =
              await (loadedAd as BannerAd).getPlatformAdSize();
          if (!mounted || _isPaused) {
            loadedAd.dispose();
            return;
          }
          setState(() {
            _bannerAd = loadedAd;
            _adSize = platformSize ?? adSize;
            _bannerAdIsLoaded = true;
            _isLoading = false;
          });
        },
        onAdFailedToLoad: (Ad failedAd, LoadAdError error) {
          debugPrint('$BannerAd failedToLoad: $error');
          failedAd.dispose();
          if (!mounted) return;
          setState(() {
            _bannerAdIsLoaded = false;
            _bannerAd = null;
            _adSize = null;
            _isLoading = false;
          });
          _scheduleRetry(isTestMode, targetWidth);
        },
      ),
    );

    _bannerAd = ad;
    ad.load();
  }

  void _scheduleRetry(bool isTestMode, int targetWidth) {
    if (_isPaused || !mounted || _retryCount >= _maxRetries) return;
    _retryCount++;
    _retryTimer?.cancel();
    // Politeness backoff (25s, then 50s) avoids AdMob request spam while recovering from No Fill / startup races
    final delay = Duration(seconds: 25 * _retryCount);
    _retryTimer = Timer(delay, () {
      if (!mounted || _isPaused || _bannerAdIsLoaded) return;
      _loadBannerAd(isTestMode, targetWidth, isRetry: true);
    });
  }

  void _disposeAds() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryCount = 0;
    _bannerAd?.dispose();
    _bannerAd = null;
    _adSize = null;
    _bannerAdIsLoaded = false;
    _isLoading = false;
    _loadedWidth = null;
    _loadedTestMode = null;
  }

  @override
  Widget build(BuildContext context) {
    final updateStateAsync = ref.watch(updateProvider);

    return updateStateAsync.when(
      data: (state) {
        final config = state.config;
        if (config == null || !config.showAds) {
          _disposeAds();
          return const SizedBox.shrink();
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final double availableWidth = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            // Subtract 2px for the 1px left/right border so the ad fits edge-to-edge cleanly
            final int targetWidth = (availableWidth - 2).floor();

            if (targetWidth <= 0) {
              return const SizedBox.shrink();
            }

            final bool needsLoad =
                !_isLoading &&
                !_isPaused &&
                (_loadedWidth != targetWidth ||
                    _loadedTestMode != config.testAds);

            if (needsLoad) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  _loadBannerAd(config.testAds, targetWidth);
                }
              });
            }

            if (_bannerAdIsLoaded && _bannerAd != null) {
              final AdSize effectiveSize = _adSize ?? _bannerAd!.size;
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .outline
                        .withOpacity(0.15),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: SizedBox(
                    width: double.infinity,
                    height: effectiveSize.height.toDouble(),
                    child: Center(
                      child: SizedBox(
                        width: effectiveSize.width.toDouble(),
                        height: effectiveSize.height.toDouble(),
                        child: AdWidget(ad: _bannerAd!),
                      ),
                    ),
                  ),
                ),
              );
            }

            return const SizedBox.shrink();
          },
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _bannerAd?.dispose();
    super.dispose();
  }
}
