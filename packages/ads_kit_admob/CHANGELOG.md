# Changelog

## 0.1.0

Initial release.

- `AdMobAdProvider`: interstitial, rewarded, app open and banner ads on top of `google_mobile_ads`.
- Full-screen `show*` calls resolve at dismissal, with a display-timeout backstop.
- Revenue events from AdMob paid callbacks, no-fill flagged through `AdError.isNoFill`.
- Consent mapped to non-personalized ads, restricted data processing and the child-directed request configuration.
