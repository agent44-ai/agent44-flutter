import 'package:url_launcher/url_launcher.dart';

import '../client.dart';
import '../core/links.dart' show isAllowedStoreLink;
import '../core/log.dart';

/// Where an update's "Update now" sends the user:
///
/// 1. the store link the message carries (`store_url`: set in the dashboard, or worked
///    out from the app's connected store account);
/// 2. on Android, Google Play's page for the package name;
/// 3. on iOS, the App Store page Apple's public lookup API finds for the bundle id.
///
/// Every link it returns is an `https://` one ([isAllowedStoreLink]). A `store_url`
/// that isn't (`http:`, `intent:`, `market:`, another scheme, no host) is logged and
/// ignored, as if the message carried none, so "Update now" still opens the store
/// page the SDK finds itself (2 and 3).
///
/// Returns null when there's no store page to send the user to (no link, no bundle id,
/// or Apple doesn't list the app). Throws when Apple's lookup can't be reached, so the
/// caller can try again later.
Future<Uri?> resolveStoreLink(Agent44Client client, String? storeUrl) async {
  final link = storeUrl?.trim() ?? '';
  if (link.isNotEmpty) {
    final given = Uri.tryParse(link);
    if (given != null && isAllowedStoreLink(given)) return given;
    sdkLog('agent44: ignored the store link $link: only https:// links are opened. Looking for the app\'s store page instead.');
  }
  final device = client.device;
  final bundleId = device.bundleId?.trim();
  if (bundleId == null || bundleId.isEmpty) return null;
  if (device.platform == 'android') return Uri.https('play.google.com', '/store/apps/details', {'id': bundleId});
  if (!device.isIOS) return null;
  // The user's storefront first (an app can be missing from the US store, the lookup's
  // default), then the default.
  final country = _region(device.locale);
  for (final c in [?country, null]) {
    final json = await client.http.getPublicJson(Uri.https('itunes.apple.com', '/lookup', {'bundleId': bundleId, 'country': ?c}));
    final results = json is Map ? json['results'] : null;
    final app = results is List && results.isNotEmpty ? results.first : null;
    if (app is! Map) continue;
    // apps.apple.com/app/id… opens the App Store app in whatever storefront the user has.
    final id = app['trackId'];
    if (id is int) return Uri.parse('https://apps.apple.com/app/id$id');
    final page = app['trackViewUrl'] is String ? Uri.tryParse(app['trackViewUrl'] as String) : null;
    if (page != null && isAllowedStoreLink(page)) return page;
  }
  return null;
}

/// Opens [url] outside the app (the store app, else the browser). Returns false when
/// nothing could open it.
Future<bool> launchExternal(Uri url) async {
  for (final mode in const [LaunchMode.externalApplication, LaunchMode.platformDefault]) {
    try {
      if (await launchUrl(url, mode: mode)) return true;
    } catch (e) {
      sdkLog('agent44: opening $url failed: $e');
    }
  }
  return false;
}

/// `gb` from `en-GB` (or `tw` from `zh-Hant-TW`); null without a region.
String? _region(String? locale) {
  if (locale == null) return null;
  final parts = locale.split(RegExp('[-_]'));
  if (parts.length < 2) return null;
  final region = parts.last;
  return RegExp(r'^[A-Za-z]{2}$').hasMatch(region) ? region.toLowerCase() : null;
}
