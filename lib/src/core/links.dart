import 'package:url_launcher/url_launcher.dart';

import 'log.dart';

/// The schemes given to `Agent44.configure(deepLinkSchemes: …)`, cleaned up: trimmed,
/// lowercased, without a trailing `:` or `://` (`MyApp://` → `myapp`), blanks dropped.
/// Throws [ArgumentError] for one that isn't a URL scheme (a letter, then letters,
/// digits, `+`, `-` or `.`).
Set<String> parseDeepLinkSchemes(Iterable<String> schemes) {
  final result = <String>{};
  for (final given in schemes) {
    var scheme = given.trim().toLowerCase();
    if (scheme.endsWith('://')) {
      scheme = scheme.substring(0, scheme.length - 3);
    } else if (scheme.endsWith(':')) {
      scheme = scheme.substring(0, scheme.length - 1);
    }
    if (scheme.isEmpty) continue;
    if (!_scheme.hasMatch(scheme)) {
      throw ArgumentError.value(given, 'deepLinkSchemes', 'Not a URL scheme: pass the part before "://", like "myapp".');
    }
    result.add(scheme);
  }
  return result;
}

final _scheme = RegExp(r'^[a-z][a-z0-9+.-]*$');

/// Where "Powered by agent44" leads, opened in the browser: agent44.ai, tagged with the
/// surface that sent the visit. Every SDK and the web messenger link the same way, each
/// with its own `utm_source` (agent44-nextjs `lib/powered-by.ts`).
final poweredByUrl = Uri.parse('https://agent44.ai/?utm_source=flutter_sdk&utm_medium=referral&utm_campaign=powered_by');

/// Whether the SDK may open [url] from a push campaign: an `https://` link with a host,
/// or a deep link with one of the app's own [schemes] (from [parseDeepLinkSchemes]).
/// Anything else (`http:`, `tel:`, `intent:`, `javascript:`…) is refused.
bool isAllowedCampaignLink(Uri url, Set<String> schemes) {
  if (url.isScheme('https')) return url.host.isNotEmpty;
  return url.hasScheme && schemes.contains(url.scheme.toLowerCase());
}

/// Whether the SDK may open [url] from what it shows: links in chat messages (written
/// by teammates, the AI agent or bots), attachments, help articles and their web pages,
/// changelog updates and posts. Allowed: `https://` and `http://` links with a host,
/// `mailto:` and `tel:` with an address or number, and deep links with one of the
/// app's own [schemes] (from [parseDeepLinkSchemes]). Anything else (`intent:`,
/// `javascript:`, `file:`, `data:`, `sms:`, another app's scheme…) is refused, so a
/// message can't make the device open whatever the link names.
bool isAllowedContentLink(Uri url, Set<String> schemes) {
  if (url.isScheme('https') || url.isScheme('http')) return url.host.isNotEmpty;
  if (url.isScheme('mailto') || url.isScheme('tel')) return url.path.isNotEmpty;
  return url.hasScheme && schemes.contains(url.scheme.toLowerCase());
}

/// Whether the SDK may open [url] as an update's store page ("Update now"): an
/// `https://` link with a host. That's every link agent44 sends (the App Store's or
/// Google Play's page, or the `https://` page typed in the dashboard: another store,
/// TestFlight, a download page) and every one the SDK works out itself, and the stores'
/// `https://` pages open in the store app. Anything else (`http:`, `intent:`,
/// `market:`, `itms-apps:`, `file:`, `javascript:`, a deep link…) is refused, so a store
/// link can't make the device open whatever it names.
bool isAllowedStoreLink(Uri url) => url.isScheme('https') && url.host.isNotEmpty;

/// Opens [link] from what the SDK shows, when [isAllowedContentLink] lets it: web
/// links in the browser (outside the app), the rest with the system. A refused,
/// unparseable or unopenable link is logged and returns false.
Future<bool> openContentLink(String link, Set<String> schemes) async {
  final url = Uri.tryParse(link.trim());
  if (url == null || !isAllowedContentLink(url, schemes)) {
    sdkLog(
      'agent44: ignored the link $link: only https://, http://, mailto: and tel: links and the deepLinkSchemes given to '
      'configure (${schemes.isEmpty ? 'none' : schemes.join(', ')}) are opened.',
    );
    return false;
  }
  final web = url.isScheme('https') || url.isScheme('http');
  try {
    final opened = await launchUrl(url, mode: web ? LaunchMode.externalApplication : LaunchMode.platformDefault);
    if (!opened) sdkLog('agent44: no app opens $url');
    return opened;
  } catch (e) {
    sdkLog('agent44: opening $url failed: $e');
    return false;
  }
}
