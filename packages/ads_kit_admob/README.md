# ads_kit_admob

Google AdMob implementation of the [`ads_kit`](../ads_kit) `AdProvider`
contract, wrapping
[`google_mobile_ads`](https://pub.dev/packages/google_mobile_ads).

No AdMob SDK type crosses out of this package. The app only talks to
`ads_kit`'s `AdProvider`, `AdManager`, `AdEvent` and `AdError` types.

## App integration

```dart
AdManager.register('admob', () => AdMobAdProvider());
```

Ad unit ids are per-app and per-environment values, so they come through
`AdConfig.extras` rather than being hardcoded here. `AdManager` builds that
`AdConfig` from `AdManager.boot(providerExtras: {'admob': {...}})` merged with
the remote config's `providers.admob` block (remote wins per key). AdMob unit
ids are **per-platform**, so use the `_android` and `_ios` key suffixes and one
shared config serves both.

| Key | Required | Notes |
|---|---|---|
| `interstitial_ad_unit_id` | only for interstitials | per-platform suffixes apply |
| `rewarded_ad_unit_id` | only for rewarded ads | per-platform suffixes apply |
| `app_open_ad_unit_id` | only for app open ads | per-platform suffixes apply |
| `banner_ad_unit_id` | only for banners | per-platform suffixes apply |
| `test_device_ids` | no | comma-separated, makes those devices receive test ads |

A format with no ad unit id is never loaded. `preload`, `isReady` and
`show*` then behave as "not configured" (a failed `AdShowResult` with code
`not_configured`), never as an exception. AdMob native ads are not part of the
`ads_kit` contract yet.

## Consent

`AdConsent` is mapped onto what AdMob reads:

- `gdprConsent == false` requests non-personalized ads. AdMob's real GDPR
  consent is the UMP (TCF) string your app collects itself and the SDK reads on
  its own. Use `google_mobile_ads`' `ConsentInformation` for the form and pass
  the result on through `AdManager.updateConsent`.
- `ccpaOptOut == true` sets restricted data processing (`rdp`).
- `isChildDirected` turns on the child age-restricted treatment and caps
  content at `G`. A later update back to `false` resets both.

## Platform setup

The AdMob **app id** belongs in the native projects, as the SDK requires. It is
not a Dart setting.

### Android

`android/app/src/main/AndroidManifest.xml`, inside `<application>`:

```xml
<meta-data
    android:name="com.google.android.gms.ads.APPLICATION_ID"
    android:value="ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY"/>
```

### iOS

`ios/Runner/Info.plist`:

```xml
<key>GADApplicationIdentifier</key>
<string>ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY</string>
```

Add the `SKAdNetworkItems` list and `NSUserTrackingUsageDescription` that
Google documents for AdMob, and request ATT yourself. This package never shows
the ATT prompt.

### While developing

Use Google's sample ids so a real account is never at risk of invalid traffic:

| | Android | iOS |
|---|---|---|
| App id | `ca-app-pub-3940256099942544~3347511713` | `ca-app-pub-3940256099942544~1458002511` |
| Interstitial | `ca-app-pub-3940256099942544/1033173712` | `ca-app-pub-3940256099942544/4411468910` |
| Rewarded | `ca-app-pub-3940256099942544/5224354917` | `ca-app-pub-3940256099942544/1712485313` |
| App open | `ca-app-pub-3940256099942544/9257395921` | `ca-app-pub-3940256099942544/5575463023` |
| Banner | `ca-app-pub-3940256099942544/6300978111` | `ca-app-pub-3940256099942544/2934735716` |

Swap to your own ids for release, and register your devices through
`test_device_ids` instead of clicking your own live ads.
