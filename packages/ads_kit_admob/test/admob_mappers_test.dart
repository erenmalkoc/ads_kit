import 'package:ads_kit/ads_kit.dart';
import 'package:ads_kit_admob/ads_kit_admob.dart';
import 'package:ads_kit_admob/src/admob_mappers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' as gma;

/// `gma.AdError`'s constructor is @protected, so tests go through the public
/// `LoadAdError` subclass-free route: [gma.AdError] is built by the plugin,
/// and [_TestError] stands in for it with the same fields.
final class _TestError extends gma.AdError {
  // ignore: use_super_parameters, invalid_use_of_protected_member
  _TestError(int code, String domain, String message)
    : super(code, domain, message);
}

void main() {
  group('no-fill detection', () {
    test('Android code 3 is no fill', () {
      final error = _TestError(3, 'com.google.android.gms.ads', 'No fill');
      expect(isNoFill(error), isTrue);
      expect(mapLoadError(error, providerName: 'admob').isNoFill, isTrue);
    });

    test('iOS code 9 in the AdMob domain is no fill', () {
      expect(
        isNoFill(_TestError(9, 'com.google.admob', 'No ad to show')),
        isTrue,
      );
    });

    test('iOS code 3 is not no fill', () {
      // 3 is "no fill" on Android only, on iOS it is a different error.
      expect(isNoFill(_TestError(3, 'com.google.admob', 'Other')), isFalse);
    });

    test('a network error is not no fill', () {
      final error = _TestError(
        2,
        'com.google.android.gms.ads',
        'Network error',
      );
      final mapped = mapLoadError(error, providerName: 'admob');
      expect(mapped.isNoFill, isFalse);
      expect(mapped.code, 'admob_2');
      expect(mapped.providerName, 'admob');
    });
  });

  group('revenue', () {
    test('converts micros to units and keeps the currency', () {
      final revenue = mapRevenue(
        valueMicros: 1500000,
        precision: gma.PrecisionType.precise,
        currencyCode: 'USD',
        adUnitId: 'unit',
        networkName: 'com.google.ads.mediation.admob.AdMobAdapter',
      );
      expect(revenue.value, 1.5);
      expect(revenue.currencyCode, 'USD');
      expect(revenue.precision, AdRevenuePrecision.exact);
      expect(revenue.networkName, contains('AdMobAdapter'));
    });

    test('a missing network is reported as admob', () {
      final revenue = mapRevenue(
        valueMicros: 0,
        precision: gma.PrecisionType.unknown,
        currencyCode: 'USD',
        adUnitId: 'unit',
      );
      expect(revenue.networkName, 'admob');
      expect(revenue.precision, AdRevenuePrecision.unknown);
    });

    test('every AdMob precision has a mapping', () {
      for (final precision in gma.PrecisionType.values) {
        expect(() => mapPrecision(precision), returnsNormally);
      }
      expect(
        mapPrecision(gma.PrecisionType.publisherProvided),
        AdRevenuePrecision.publisherDefined,
      );
      expect(
        mapPrecision(gma.PrecisionType.estimated),
        AdRevenuePrecision.estimated,
      );
    });
  });

  group('consent', () {
    test('no signals leave the request untouched', () {
      final request = buildAdRequest(const AdConsent());
      expect(request.nonPersonalizedAds, isNull);
      expect(request.extras, isNull);
    });

    test('declined GDPR consent asks for non-personalized ads', () {
      final request = buildAdRequest(const AdConsent(gdprConsent: false));
      expect(request.nonPersonalizedAds, isTrue);
    });

    test('granted GDPR consent does not force non-personalized ads', () {
      final request = buildAdRequest(const AdConsent(gdprConsent: true));
      expect(request.nonPersonalizedAds, isNull);
    });

    test('a CCPA opt-out sets restricted data processing', () {
      final request = buildAdRequest(const AdConsent(ccpaOptOut: true));
      expect(request.extras, {'rdp': '1'});
    });

    test('a child-directed user is age restricted and capped at G', () {
      final config = buildRequestConfiguration(
        const AdConsent(isChildDirected: true),
      );
      expect(config.ageRestrictedTreatment, gma.AgeRestrictedTreatment.child);
      expect(config.maxAdContentRating, gma.MaxAdContentRating.g);
    });

    test('a normal user resets the age restriction', () {
      final config = buildRequestConfiguration(const AdConsent());
      expect(
        config.ageRestrictedTreatment,
        gma.AgeRestrictedTreatment.unspecified,
      );
      expect(config.maxAdContentRating, gma.MaxAdContentRating.unspecified);
    });

    test('test device ids are passed through', () {
      final config = buildRequestConfiguration(
        const AdConsent(),
        testDeviceIds: ['abc'],
      );
      expect(config.testDeviceIds, ['abc']);
    });
  });

  group('test device ids', () {
    test('parses a comma-separated list and trims blanks', () {
      expect(parseTestDeviceIds(' a, b ,,c '), ['a', 'b', 'c']);
    });

    test('empty or missing input is null', () {
      expect(parseTestDeviceIds(null), isNull);
      expect(parseTestDeviceIds(' , '), isNull);
    });
  });

  group('AdMobAdProvider before init', () {
    test('is named admob', () {
      expect(AdMobAdProvider().name, 'admob');
    });

    test('every show reports "not configured", never throws', () async {
      final provider = AdMobAdProvider();
      for (final result in [
        await provider.showInterstitial(),
        await provider.showRewarded(),
        await provider.showAppOpen(),
      ]) {
        expect(result.shown, isFalse);
        expect(result.error?.code, 'not_configured');
        expect(result.error?.providerName, 'admob');
      }
    });

    test('nothing is ready and preload is a no-op', () async {
      final provider = AdMobAdProvider();
      for (final format in AdFormat.values) {
        await provider.preload(format);
        expect(await provider.isReady(format), isFalse);
      }
    });
  });
}
