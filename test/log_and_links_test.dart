import 'dart:io';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/core/links.dart';
import 'package:agent44/src/core/log.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/content_views.dart' show ContentView;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

void main() {
  group('sdkLog', () {
    late List<String> printed;
    late DebugPrintCallback original;

    setUp(() {
      printed = [];
      original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
    });
    tearDown(() {
      debugPrint = original;
      debugAgent44ReleaseMode = null;
    });

    test('prints in debug and profile builds', () {
      debugAgent44ReleaseMode = false;
      sdkLog('agent44: hello');
      expect(printed, ['agent44: hello']);
    });

    test('prints nothing in release builds', () {
      debugAgent44ReleaseMode = true;
      sdkLog('agent44: opening https://acme.com/secret failed');
      expect(printed, isEmpty);
    });

    test('follows the build mode by default', () {
      sdkLog('agent44: hello');
      expect(printed, kReleaseMode ? isEmpty : ['agent44: hello']);
    });
  });

  test('every log line in lib/ goes through sdkLog', () {
    final offenders = <String>[];
    final direct = RegExp(r'\b(debugPrint|print|debugPrintThrottled|debugPrintSynchronously)\s*\(|dart:developer');
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      if (file.path.endsWith('${Platform.pathSeparator}log.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//')) continue;
        if (direct.hasMatch(line)) offenders.add('${file.path}:${i + 1}: $line');
      }
    }
    expect(offenders, isEmpty);
  });

  group('deep link schemes', () {
    test('are trimmed, lowercased and stripped of :// or :', () {
      expect(parseDeepLinkSchemes([' MyApp ', 'other-app://', 'x.y+z:', '', '  ', 'myapp']), {'myapp', 'other-app', 'x.y+z'});
    });

    test('that are not URL schemes throw', () {
      for (final bad in ['my app', '1app', 'my_app', 'myapp://offers', '-app', 'app/']) {
        expect(() => parseDeepLinkSchemes([bad]), throwsArgumentError, reason: bad);
      }
    });
  });

  group('links in messages and help content', () {
    final schemes = parseDeepLinkSchemes(['myapp']);
    bool allowed(String link) => isAllowedContentLink(Uri.parse(link), schemes);

    test('web, mail and phone links and the app\'s own schemes open', () {
      for (final link in [
        'https://acme.com',
        'HTTPS://acme.com/a?b=c#d',
        'http://acme.com/pricing',
        'mailto:support@acme.com',
        'mailto:support@acme.com?subject=Help',
        'tel:+15551234',
        'myapp://offers/spring',
        'MyApp://x',
        'myapp:settings',
      ]) {
        expect(allowed(link), isTrue, reason: link);
      }
    });

    test('anything else is refused', () {
      for (final link in [
        'intent://scan#Intent;scheme=zxing;end',
        'javascript:alert(1)',
        'JavaScript:alert(1)',
        'data:text/html,hi',
        'file:///etc/hosts',
        'content://media/external/images/1',
        'sms:+15551234',
        'market://details?id=x',
        'otherapp://x',
        'myapp2://x',
        'https:no-host',
        'http:///path',
        'mailto:',
        'tel:',
        '/relative/path',
        'acme.com',
      ]) {
        expect(allowed(link), isFalse, reason: link);
      }
    });

    test('with no schemes configured, a deep link is refused', () {
      expect(isAllowedContentLink(Uri.parse('myapp://x'), const {}), isFalse);
      expect(isAllowedContentLink(Uri.parse('tel:+15551234'), const {}), isTrue);
    });

    test('campaign links stay stricter', () {
      for (final link in ['http://acme.com', 'mailto:a@acme.com', 'tel:+15551234']) {
        expect(isAllowedContentLink(Uri.parse(link), schemes), isTrue, reason: link);
        expect(isAllowedCampaignLink(Uri.parse(link), schemes), isFalse, reason: link);
      }
    });
  });

  testWidgets('tapping a file in a message opens it only when the SDK opens that link', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') launched.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final client = await tester.runAsync(FakeApi({}).createClient);
    const files = {
      'Invoice.pdf': 'https://files.acme.com/invoice.pdf',
      'Open the app': 'myapp://orders/1',
      'Scan': 'intent://scan#Intent;scheme=zxing;end',
      'Run': 'javascript:alert(1)',
      'Hosts': 'file:///etc/hosts',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Agent44Scope(
          client: client!,
          deepLinkSchemes: const {'myapp'},
          child: Scaffold(
            body: Column(
              children: [
                for (final file in files.entries)
                  ContentView(
                    content: FileContent(name: file.key, url: file.value, mimeType: 'application/pdf'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final print = debugPrint;
    final logged = <String>[];
    debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
    try {
      for (final name in files.keys) {
        await tester.tap(find.text(name));
        await tester.pump();
      }
    } finally {
      debugPrint = print;
    }
    expect(launched, ['https://files.acme.com/invoice.pdf', 'myapp://orders/1']);
    expect(logged.where((l) => l.contains('ignored the link')), hasLength(3));
  });

  group('store links', () {
    bool allowed(String link) => isAllowedStoreLink(Uri.parse(link));

    test('https:// pages are allowed, whatever the host', () {
      for (final link in [
        'https://apps.apple.com/app/id1',
        'https://play.google.com/store/apps/details?id=com.example.app',
        'HTTPS://apps.apple.com/app/id1',
        'https://testflight.apple.com/join/AbCdEf',
        'https://acme.com/download',
      ]) {
        expect(allowed(link), isTrue, reason: link);
      }
    });

    test('anything else is refused, the stores\' own schemes and deep links included', () {
      for (final link in [
        'http://apps.apple.com/app/id1',
        'market://details?id=x',
        'itms-apps://apps.apple.com/app/id1',
        'itms-services://?action=download-manifest',
        'intent://scan#Intent;scheme=zxing;end',
        'javascript:alert(1)',
        'data:text/html,hi',
        'file:///etc/hosts',
        'content://media/external/images/1',
        'mailto:a@acme.com',
        'tel:+15551234',
        'myapp://x',
        'https:no-host',
        'https:///path',
        '/relative/path',
        'apps.apple.com/app/id1',
      ]) {
        expect(allowed(link), isFalse, reason: link);
      }
    });
  });

  group('campaign links', () {
    final schemes = parseDeepLinkSchemes(['myapp']);
    bool allowed(String link) => isAllowedCampaignLink(Uri.parse(link), schemes);

    test('https links with a host and the app\'s own schemes open', () {
      for (final link in ['https://acme.com', 'HTTPS://acme.com/a?b=c#d', 'myapp://offers/spring', 'MyApp://x', 'myapp:settings']) {
        expect(allowed(link), isTrue, reason: link);
      }
    });

    test('anything else is refused', () {
      for (final link in [
        'http://acme.com',
        'tel:+15551234',
        'sms:+15551234',
        'mailto:a@acme.com',
        'intent://scan#Intent;scheme=zxing;end',
        'javascript:alert(1)',
        'data:text/html,hi',
        'file:///etc/hosts',
        'market://details?id=x',
        'otherapp://x',
        'myapp2://x',
        'https:no-host',
        'https:///path',
        '/relative/path',
      ]) {
        expect(allowed(link), isFalse, reason: link);
      }
    });

    test('with no schemes configured, only https opens', () {
      expect(isAllowedCampaignLink(Uri.parse('myapp://x'), const {}), isFalse);
      expect(isAllowedCampaignLink(Uri.parse('https://acme.com'), const {}), isTrue);
    });
  });

  test('"Powered by agent44" leads to agent44.ai, tagged as the Flutter SDK', () {
    expect(poweredByUrl.toString(), 'https://agent44.ai/?utm_source=flutter_sdk&utm_medium=referral&utm_campaign=powered_by');
    expect(isAllowedContentLink(poweredByUrl, const {}), isTrue);
  });
}
