// Google AdMob behind ads_kit: register the provider once, supply the ad unit
// ids, then show ads through AdManager.I. App code never touches the AdMob SDK.
// The AdMob app id goes in AndroidManifest.xml and Info.plist, see the README.
import 'package:ads_kit/ads_kit.dart';
import 'package:ads_kit_admob/ads_kit_admob.dart';
import 'package:flutter/material.dart';

/// Serves a fixed config so this example runs without a Firebase project.
/// A real app passes no `configSource` and lets [AdManager.boot] read the
/// `ads_config` Firebase Remote Config parameter instead.
final class InlineAdConfigSource implements AdConfigSource {
  const InlineAdConfigSource(this.config);

  final Map<String, dynamic> config;

  @override
  Future<Map<String, dynamic>?> fetchRawConfig() async => config;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AdManager.register('admob', () => AdMobAdProvider());

  await AdManager.boot(
    configSource: const InlineAdConfigSource({
      'active_provider': 'admob',
      'fallback_provider': 'noop',
      'formats_enabled': ['rewarded', 'interstitial', 'banner'],
    }),
    // Google's sample ids, safe to use while developing.
    providerExtras: {
      'admob': {
        'interstitial_ad_unit_id_android':
            'ca-app-pub-3940256099942544/1033173712',
        'interstitial_ad_unit_id_ios': 'ca-app-pub-3940256099942544/4411468910',
        'rewarded_ad_unit_id_android': 'ca-app-pub-3940256099942544/5224354917',
        'rewarded_ad_unit_id_ios': 'ca-app-pub-3940256099942544/1712485313',
        'banner_ad_unit_id_android': 'ca-app-pub-3940256099942544/6300978111',
        'banner_ad_unit_id_ios': 'ca-app-pub-3940256099942544/2934735716',
      },
    },
  );

  runApp(const _ExampleApp());
}

class _ExampleApp extends StatelessWidget {
  const _ExampleApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('ads_kit_admob')),
        body: Center(
          child: FilledButton(
            onPressed: () async {
              final result = await AdManager.I.showRewarded();
              debugPrint('rewarded: $result');
            },
            child: const Text('Watch a rewarded ad'),
          ),
        ),
        bottomNavigationBar: AdManager.I.banner(size: AdBannerSize.banner),
      ),
    );
  }
}
