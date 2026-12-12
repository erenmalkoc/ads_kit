import 'package:ads_kit/ads_kit.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as gma;

/// AdMob's "no fill" load error. Android reports it as
/// `AdRequest.ERROR_CODE_NO_FILL` (3), iOS as `GADErrorNoFill` (9).
const _androidNoFill = 3;
const _iosNoFill = 9;
const _iosAdMobDomain = 'com.google.admob';

/// Maps an AdMob load error to the provider-independent [AdError].
///
/// A no-fill result is flagged through [AdError.isNoFill] so the health
/// monitor does not count a perfectly healthy provider that simply had no
/// inventory as a failing one.
AdError mapLoadError(gma.AdError error, {required String providerName}) {
  return AdError(
    code: 'admob_${error.code}',
    message: error.message,
    providerName: providerName,
    isNoFill: isNoFill(error),
    cause: error,
  );
}

/// Whether [error] is AdMob's "no fill" (no ad available right now).
bool isNoFill(gma.AdError error) {
  if (error.domain == _iosAdMobDomain) return error.code == _iosNoFill;
  return error.code == _androidNoFill;
}

/// Maps AdMob's revenue precision to [AdRevenuePrecision].
AdRevenuePrecision mapPrecision(gma.PrecisionType precision) {
  switch (precision) {
    case gma.PrecisionType.precise:
      return AdRevenuePrecision.exact;
    case gma.PrecisionType.estimated:
      return AdRevenuePrecision.estimated;
    case gma.PrecisionType.publisherProvided:
      return AdRevenuePrecision.publisherDefined;
    case gma.PrecisionType.unknown:
      return AdRevenuePrecision.unknown;
  }
}

/// Builds an [AdRevenue] from AdMob's paid-event arguments.
///
/// AdMob reports the value in micros (millionths of [currencyCode]). The
/// network that won the auction is only known through the response info, so
/// a missing one is reported as `admob`.
AdRevenue mapRevenue({
  required double valueMicros,
  required gma.PrecisionType precision,
  required String currencyCode,
  required String adUnitId,
  String? networkName,
}) {
  return AdRevenue(
    value: valueMicros / 1000000,
    currencyCode: currencyCode,
    networkName: networkName == null || networkName.isEmpty
        ? 'admob'
        : networkName,
    adUnitId: adUnitId,
    precision: mapPrecision(precision),
  );
}

/// The per-request signals AdMob reads from an `AdRequest`.
///
/// - `gdprConsent == false` asks for non-personalized ads. AdMob's actual
///   GDPR consent is the UMP/TCF string the app collects itself, which the
///   SDK reads on its own, so a `null` (unknown) leaves the request alone.
/// - `ccpaOptOut == true` sets the `rdp` (restricted data processing) flag.
gma.AdRequest buildAdRequest(AdConsent consent) {
  return gma.AdRequest(
    nonPersonalizedAds: consent.gdprConsent == false ? true : null,
    extras: consent.ccpaOptOut == true ? const {'rdp': '1'} : null,
  );
}

/// The process-wide signals AdMob reads from its `RequestConfiguration`.
///
/// A child-directed user caps content at `G` and turns on the age-restricted
/// treatment. Everyone else is reset to unspecified, so a later consent
/// update from a child-directed state back to a normal one takes effect.
gma.RequestConfiguration buildRequestConfiguration(
  AdConsent consent, {
  List<String>? testDeviceIds,
}) {
  return gma.RequestConfiguration(
    ageRestrictedTreatment: consent.isChildDirected
        ? gma.AgeRestrictedTreatment.child
        : gma.AgeRestrictedTreatment.unspecified,
    maxAdContentRating: consent.isChildDirected
        ? gma.MaxAdContentRating.g
        : gma.MaxAdContentRating.unspecified,
    testDeviceIds: testDeviceIds,
  );
}

/// Parses `extras['test_device_ids']`, a comma-separated list.
List<String>? parseTestDeviceIds(String? raw) {
  if (raw == null) return null;
  final ids = raw
      .split(',')
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toList();
  return ids.isEmpty ? null : ids;
}
