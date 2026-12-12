import 'dart:async';

import 'package:ads_kit/ads_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as gma;

import 'admob_banner.dart';
import 'admob_mappers.dart';

/// A loaded full-screen ad plus when it was loaded, so a stale one is never
/// reported as ready. AdMob invalidates unshown ads after a while.
final class _Loaded<T extends gma.Ad> {
  _Loaded(this.ad, this.loadedAt);

  final T ad;
  final DateTime loadedAt;
}

/// Google AdMob [AdProvider].
///
/// The AdMob app id lives in the native projects (`AndroidManifest.xml` and
/// `Info.plist`), as the SDK requires, so it is not a Dart setting. Ad unit
/// ids are per-app/per-environment values and come through
/// [AdConfig.extras]:
/// - `extras['interstitial_ad_unit_id']`
/// - `extras['rewarded_ad_unit_id']`
/// - `extras['app_open_ad_unit_id']`
/// - `extras['banner_ad_unit_id']`
/// - `extras['test_device_ids']` (optional, comma-separated)
///
/// A format with no ad unit id is simply never loaded: `preload`/`isReady`/
/// `show*` behave as "not configured", never as an exception.
final class AdMobAdProvider implements AdProvider {
  final _events = StreamController<AdEvent>.broadcast();

  /// How long a `show*` call waits for the SDK's "showed" callback before
  /// giving up. Once display is confirmed there is no timeout, the user
  /// decides how long the ad stays open.
  static const _displayTimeout = Duration(seconds: 15);

  /// How long [init] waits for the SDK to finish initializing.
  static const _initTimeout = Duration(seconds: 30);

  /// AdMob stops serving an unshown ad after about an hour. Treating it as
  /// not ready a little earlier avoids a show that fails on an expired ad.
  static const _adTtl = Duration(minutes: 55);

  /// App open ads live four hours, kept shorter for the same reason.
  static const _appOpenAdTtl = Duration(hours: 3, minutes: 55);

  AdConsent _consent = const AdConsent();
  List<String>? _testDeviceIds;
  final _adUnitIds = <AdFormat, String>{};

  _Loaded<gma.InterstitialAd>? _interstitial;
  _Loaded<gma.RewardedAd>? _rewarded;
  _Loaded<gma.AppOpenAd>? _appOpen;
  final _loading = <AdFormat>{};

  bool _disposed = false;

  @override
  String get name => 'admob';

  @override
  Future<void> init(AdConfig config) async {
    _consent = config.consent;
    _testDeviceIds = parseTestDeviceIds(config.extras['test_device_ids']);

    for (final entry in {
      AdFormat.interstitial: 'interstitial_ad_unit_id',
      AdFormat.rewarded: 'rewarded_ad_unit_id',
      AdFormat.appOpen: 'app_open_ad_unit_id',
      AdFormat.banner: 'banner_ad_unit_id',
    }.entries) {
      if (!config.formatsEnabled.contains(entry.key)) continue;
      final adUnitId = config.extras[entry.value];
      if (adUnitId != null && adUnitId.isNotEmpty) {
        _adUnitIds[entry.key] = adUnitId;
      }
    }

    // The request configuration must be in place before initialize() so the
    // very first ad request already carries the child-directed signals.
    await _applyRequestConfiguration();
    await gma.MobileAds.instance.initialize().timeout(_initTimeout);
  }

  @override
  Future<void> updateConsent(AdConsent consent) async {
    _consent = consent;
    await _applyRequestConfiguration();
  }

  Future<void> _applyRequestConfiguration() {
    return gma.MobileAds.instance.updateRequestConfiguration(
      buildRequestConfiguration(_consent, testDeviceIds: _testDeviceIds),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    unawaited(_interstitial?.ad.dispose());
    unawaited(_rewarded?.ad.dispose());
    unawaited(_appOpen?.ad.dispose());
    _interstitial = null;
    _rewarded = null;
    _appOpen = null;
    await _events.close();
  }

  void _emit(AdEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Future<void> preload(AdFormat format) async {
    if (_disposed) return;
    final adUnitId = _adUnitIds[format];
    if (adUnitId == null) return;
    if (_loading.contains(format) || _isLoaded(format)) return;

    final request = buildAdRequest(_consent);
    switch (format) {
      case AdFormat.interstitial:
        _loading.add(format);
        await gma.InterstitialAd.load(
          adUnitId: adUnitId,
          request: request,
          adLoadCallback: gma.InterstitialAdLoadCallback(
            onAdLoaded: (ad) => _onLoaded(
              format,
              ad,
              adUnitId,
              () => _interstitial = _Loaded(ad, DateTime.now()),
            ),
            onAdFailedToLoad: (error) => _onLoadFailed(format, error),
          ),
        );
      case AdFormat.rewarded:
        _loading.add(format);
        await gma.RewardedAd.load(
          adUnitId: adUnitId,
          request: request,
          rewardedAdLoadCallback: gma.RewardedAdLoadCallback(
            onAdLoaded: (ad) => _onLoaded(
              format,
              ad,
              adUnitId,
              () => _rewarded = _Loaded(ad, DateTime.now()),
            ),
            onAdFailedToLoad: (error) => _onLoadFailed(format, error),
          ),
        );
      case AdFormat.appOpen:
        _loading.add(format);
        await gma.AppOpenAd.load(
          adUnitId: adUnitId,
          request: request,
          adLoadCallback: gma.AppOpenAdLoadCallback(
            onAdLoaded: (ad) => _onLoaded(
              format,
              ad,
              adUnitId,
              () => _appOpen = _Loaded(ad, DateTime.now()),
            ),
            onAdFailedToLoad: (error) => _onLoadFailed(format, error),
          ),
        );
      case AdFormat.banner:
        // The banner widget loads its own ad once it is mounted, there is no
        // standalone preload for it.
        break;
      case AdFormat.native:
        break;
    }
  }

  void _onLoaded(
    AdFormat format,
    gma.AdWithoutView ad,
    String adUnitId,
    void Function() store,
  ) {
    _loading.remove(format);
    if (_disposed) {
      ad.dispose();
      return;
    }
    ad.onPaidEvent = (paidAd, valueMicros, precision, currencyCode) {
      _emit(
        AdEventRevenuePaid(
          format: format,
          providerName: name,
          revenue: mapRevenue(
            valueMicros: valueMicros,
            precision: precision,
            currencyCode: currencyCode,
            adUnitId: adUnitId,
            networkName: paidAd.responseInfo?.mediationAdapterClassName,
          ),
        ),
      );
    };
    store();
    _emit(AdEventLoaded(format: format, providerName: name));
  }

  void _onLoadFailed(AdFormat format, gma.LoadAdError error) {
    _loading.remove(format);
    _emit(
      AdEventFailed(
        format: format,
        providerName: name,
        error: mapLoadError(error, providerName: name),
      ),
    );
  }

  bool _isLoaded(AdFormat format) => _loaded(format) != null;

  /// The loaded ad for [format] if it is still fresh. An expired one is
  /// disposed here, so the next `preload` replaces it.
  gma.Ad? _loaded(AdFormat format) {
    final now = DateTime.now();
    switch (format) {
      case AdFormat.interstitial:
        final loaded = _interstitial;
        if (loaded == null) return null;
        if (now.difference(loaded.loadedAt) > _adTtl) {
          loaded.ad.dispose();
          _interstitial = null;
          return null;
        }
        return loaded.ad;
      case AdFormat.rewarded:
        final loaded = _rewarded;
        if (loaded == null) return null;
        if (now.difference(loaded.loadedAt) > _adTtl) {
          loaded.ad.dispose();
          _rewarded = null;
          return null;
        }
        return loaded.ad;
      case AdFormat.appOpen:
        final loaded = _appOpen;
        if (loaded == null) return null;
        if (now.difference(loaded.loadedAt) > _appOpenAdTtl) {
          loaded.ad.dispose();
          _appOpen = null;
          return null;
        }
        return loaded.ad;
      case AdFormat.banner:
      case AdFormat.native:
        return null;
    }
  }

  @override
  Future<bool> isReady(AdFormat format) async => _isLoaded(format);

  @override
  Future<AdShowResult> showInterstitial({String? placement}) async {
    if (!_adUnitIds.containsKey(AdFormat.interstitial)) {
      return _notConfigured(AdFormat.interstitial);
    }
    final ad = _loaded(AdFormat.interstitial) as gma.InterstitialAd?;
    if (ad == null) return _notReady(AdFormat.interstitial);
    _interstitial = null;

    final session = _ShowSession(AdFormat.interstitial, placement);
    ad.fullScreenContentCallback = _callbackFor<gma.InterstitialAd>(session);
    return _show(session, ad, () => ad.show());
  }

  @override
  Future<AdShowResult> showRewarded({String? placement}) async {
    if (!_adUnitIds.containsKey(AdFormat.rewarded)) {
      return _notConfigured(AdFormat.rewarded);
    }
    final ad = _loaded(AdFormat.rewarded) as gma.RewardedAd?;
    if (ad == null) return _notReady(AdFormat.rewarded);
    _rewarded = null;

    final session = _ShowSession(AdFormat.rewarded, placement);
    ad.fullScreenContentCallback = _callbackFor<gma.RewardedAd>(session);
    return _show(
      session,
      ad,
      () => ad.show(
        onUserEarnedReward: (_, reward) {
          session.rewardEarned = true;
          _emit(
            AdEventRewardEarned(
              format: AdFormat.rewarded,
              providerName: name,
              placement: placement,
              rewardType: reward.type,
              rewardAmount: reward.amount,
            ),
          );
        },
      ),
    );
  }

  @override
  Future<AdShowResult> showAppOpen({String? placement}) async {
    if (!_adUnitIds.containsKey(AdFormat.appOpen)) {
      return _notConfigured(AdFormat.appOpen);
    }
    final ad = _loaded(AdFormat.appOpen) as gma.AppOpenAd?;
    if (ad == null) return _notReady(AdFormat.appOpen);
    _appOpen = null;

    final session = _ShowSession(AdFormat.appOpen, placement);
    ad.fullScreenContentCallback = _callbackFor<gma.AppOpenAd>(session);
    return _show(session, ad, () => ad.show());
  }

  /// Shows [ad] and resolves at *dismissal*, the contract every provider in
  /// this layer shares. The ad is disposed on every path out, since an AdMob
  /// full-screen ad can only be shown once.
  Future<AdShowResult> _show(
    _ShowSession session,
    gma.Ad ad,
    Future<void> Function() showAd,
  ) {
    session.ad = ad;
    // Held back until here so a callback that fires synchronously inside
    // show() still finds the completer.
    unawaited(
      showAd().catchError((Object error) {
        _finish(
          session,
          AdShowResult.failed(
            AdError(
              code: 'show_error',
              message: 'AdMob show() threw: $error',
              providerName: name,
              cause: error,
            ),
          ),
          emitFailure: true,
        );
      }),
    );

    Timer(_displayTimeout, () {
      if (session.completer.isCompleted || session.displayed) return;
      _finish(
        session,
        AdShowResult.failed(
          AdError(
            code: 'display_timeout',
            message:
                'no ${session.format.name} display callback within '
                '${_displayTimeout.inSeconds}s of show',
            providerName: name,
          ),
        ),
        emitFailure: true,
      );
    });
    return session.completer.future;
  }

  gma.FullScreenContentCallback<T> _callbackFor<T extends gma.Ad>(
    _ShowSession session,
  ) {
    return gma.FullScreenContentCallback<T>(
      onAdShowedFullScreenContent: (_) {
        session.displayed = true;
        _emit(
          AdEventShown(
            format: session.format,
            providerName: name,
            placement: session.placement,
          ),
        );
      },
      onAdClicked: (_) => _emit(
        AdEventClicked(
          format: session.format,
          providerName: name,
          placement: session.placement,
        ),
      ),
      onAdFailedToShowFullScreenContent: (_, error) {
        _finish(
          session,
          AdShowResult.failed(mapLoadError(error, providerName: name)),
          emitFailure: true,
        );
      },
      onAdDismissedFullScreenContent: (_) {
        _emit(
          AdEventDismissed(
            format: session.format,
            providerName: name,
            placement: session.placement,
          ),
        );
        _finish(
          session,
          AdShowResult.shown(rewardEarned: session.rewardEarned),
        );
      },
    );
  }

  /// Completes [session] once, disposes its ad and, for a failure, emits the
  /// [AdEventFailed] the health monitor counts.
  void _finish(
    _ShowSession session,
    AdShowResult result, {
    bool emitFailure = false,
  }) {
    if (session.completer.isCompleted) return;
    session.ad?.dispose();
    if (emitFailure && result.error != null) {
      _emit(
        AdEventFailed(
          format: session.format,
          providerName: name,
          placement: session.placement,
          error: result.error!,
        ),
      );
    }
    session.completer.complete(result);
  }

  AdShowResult _notConfigured(AdFormat format) => AdShowResult.failed(
    AdError(
      code: 'not_configured',
      message: 'No ${format.name} ad unit configured for AdMob',
      providerName: name,
    ),
  );

  AdShowResult _notReady(AdFormat format) => AdShowResult.failed(
    AdError(
      code: 'not_ready',
      message: '${format.name} ad not loaded',
      providerName: name,
    ),
  );

  @override
  Widget banner({required AdBannerSize size, String? placement}) {
    final adUnitId = _adUnitIds[AdFormat.banner];
    if (adUnitId == null) return const SizedBox.shrink();
    return AdMobBannerHost(
      adUnitId: adUnitId,
      size: size,
      placement: placement,
      providerName: name,
      request: buildAdRequest(_consent),
      emit: _emit,
    );
  }

  @override
  Stream<AdEvent> get events => _events.stream;
}

/// The state of one `show*` call, shared by its SDK callbacks.
final class _ShowSession {
  _ShowSession(this.format, this.placement);

  final AdFormat format;
  final String? placement;
  final completer = Completer<AdShowResult>();
  gma.Ad? ad;
  bool displayed = false;
  bool rewardEarned = false;
}
