import 'package:ads_kit/ads_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as gma;

import 'admob_mappers.dart';

/// Renders an AdMob banner and reports its lifecycle as [AdEvent]s.
///
/// The ad is created and loaded in State, not in `build`, so a parent
/// rebuild keeps the same platform view. It is disposed with the widget.
final class AdMobBannerHost extends StatefulWidget {
  const AdMobBannerHost({
    super.key,
    required this.adUnitId,
    required this.size,
    required this.providerName,
    required this.request,
    required this.emit,
    this.placement,
  });

  final String adUnitId;
  final AdBannerSize size;
  final String? placement;
  final String providerName;
  final gma.AdRequest request;
  final void Function(AdEvent event) emit;

  @override
  State<AdMobBannerHost> createState() => _AdMobBannerHostState();
}

class _AdMobBannerHostState extends State<AdMobBannerHost> {
  gma.BannerAd? _banner;
  bool _loaded = false;
  bool _requested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The adaptive size needs the available width, which only the context
    // knows, so the load starts here and not in initState.
    if (_requested) return;
    _requested = true;
    _load(MediaQuery.sizeOf(context).width.truncate());
  }

  Future<void> _load(int width) async {
    final adSize = await _resolve(widget.size, width);
    if (!mounted) return;
    final banner = gma.BannerAd(
      adUnitId: widget.adUnitId,
      size: adSize,
      request: widget.request,
      listener: gma.BannerAdListener(
        onAdLoaded: (_) {
          if (!mounted) return;
          setState(() => _loaded = true);
          widget.emit(
            AdEventLoaded(
              format: AdFormat.banner,
              providerName: widget.providerName,
              placement: widget.placement,
            ),
          );
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) setState(() => _banner = null);
          widget.emit(
            AdEventFailed(
              format: AdFormat.banner,
              providerName: widget.providerName,
              placement: widget.placement,
              error: mapLoadError(error, providerName: widget.providerName),
            ),
          );
        },
        onAdImpression: (_) => widget.emit(
          AdEventShown(
            format: AdFormat.banner,
            providerName: widget.providerName,
            placement: widget.placement,
          ),
        ),
        onAdClicked: (_) => widget.emit(
          AdEventClicked(
            format: AdFormat.banner,
            providerName: widget.providerName,
            placement: widget.placement,
          ),
        ),
        onPaidEvent: (ad, valueMicros, precision, currencyCode) => widget.emit(
          AdEventRevenuePaid(
            format: AdFormat.banner,
            providerName: widget.providerName,
            placement: widget.placement,
            revenue: mapRevenue(
              valueMicros: valueMicros,
              precision: precision,
              currencyCode: currencyCode,
              adUnitId: widget.adUnitId,
              networkName: ad.responseInfo?.mediationAdapterClassName,
            ),
          ),
        ),
      ),
    );
    setState(() => _banner = banner);
    await banner.load();
  }

  static Future<gma.AdSize> _resolve(AdBannerSize size, int width) async {
    switch (size) {
      case AdBannerSize.banner:
        return gma.AdSize.banner;
      case AdBannerSize.largeBanner:
        return gma.AdSize.largeBanner;
      case AdBannerSize.mediumRectangle:
        return gma.AdSize.mediumRectangle;
      case AdBannerSize.adaptive:
        return await gma.AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ??
            gma.AdSize.banner;
    }
  }

  @override
  void dispose() {
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banner = _banner;
    if (banner == null || !_loaded) return const SizedBox.shrink();
    return SizedBox(
      width: banner.size.width.toDouble(),
      height: banner.size.height.toDouble(),
      child: gma.AdWidget(ad: banner),
    );
  }
}
