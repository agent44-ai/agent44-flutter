import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/agent44.dart' show debugAgent44FailLoudly;
import 'package:agent44/src/ui/common.dart' show ErrorView, KeySetupView;
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

const androidToken = 'fcm-token_0123456789abcdef';
const apnsTokenUpper = 'ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789';

/// Storage whose platform channel is broken.
class BrokenStorage implements Agent44Storage {
  @override
  Future<String?> read(String key) async => throw StateError('storage is broken');

  @override
  Future<void> write(String key, String? value) async => throw StateError('storage is broken');
}

/// Storage that waits for [gate] before answering, so configure() stays in flight.
class GatedStorage implements Agent44Storage {
  GatedStorage(this.gate, [Agent44Storage? inner]) : inner = inner ?? MemoryStorage();
  final Future<void> gate;
  final Agent44Storage inner;

  @override
  Future<String?> read(String key) => gate.then((_) => inner.read(key));

  @override
  Future<void> write(String key, String? value) => gate.then((_) => inner.write(key, value));
}

void main() {
  late FakeApi api;
  const androidDevice = DeviceContext(platform: 'android', appVersion: '4.2.1', locale: 'en-GB');

  FakeApi makeApi() => FakeApi({
    'POST /v1/identify': null,
    'GET /v1/messenger': messengerJson,
    'GET /v1/conversations': {
      'conversations': [conversationJson(id: 'c1', unread: true), conversationJson(id: 'c2')],
    },
    'GET /v1/prompts': {'prompts': <Object>[], 'media_base': null, 'media_prefix': null},
    'POST /v1/push/devices': {'id': 'd1', 'enabled': true},
    'DELETE /v1/push/devices': null,
    'POST /v1/prompts/campaign-1/events': null,
  });

  /// Runs [app], then configures the SDK against a fresh fake API.
  Future<void> configure(
    WidgetTester tester, {
    DeviceContext device = androidDevice,
    GlobalKey<NavigatorState>? navigatorKey,
    Widget app = const MaterialApp(home: SizedBox()),
    List<String> deepLinkSchemes = const [],
  }) async {
    api = makeApi();
    await tester.pumpWidget(app);
    await tester.runAsync(() async {
      await Agent44.configure(
        publicKey: testKey,
        storage: MemoryStorage(),
        httpClient: api.client,
        showInAppMessages: false,
        device: device,
        navigatorKey: navigatorKey,
        deepLinkSchemes: deepLinkSchemes,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  }

  Map<String, dynamic> lastRegistration() => api.called('POST', '/v1/push/devices').last.body! as Map<String, dynamic>;

  testWidgets('configure pings agent44 with the device and loads the unread count', (tester) async {
    await configure(tester);
    final ping = api.called('POST', '/v1/identify').single.body! as Map;
    expect(ping['anonymous_id'], Agent44.client.identity.anonymousId);
    expect(ping.containsKey('external_user_id'), isFalse);
    expect((ping['attributes'] as Map)['sdk'], 'flutter');
    expect(Agent44.unreadCount.value, 1);
  });

  testWidgets('an embedded messenger badges its messages tab and keeps the unread count in step', (tester) async {
    await configure(tester);
    expect(Agent44.unreadCount.value, 1);
    await tester.pumpWidget(MaterialApp(home: Agent44.embed(const MessengerScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);

    // The embedded messenger never closes, so its own loads update the count (and the launcher).
    api.routes['GET /v1/conversations'] = {
      'conversations': [conversationJson(id: 'c1', unread: true), conversationJson(id: 'c2', unread: true)],
    };
    for (final tab in ['Messages', 'Home']) {
      await tester.tap(find.text(tab));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }
    expect(Agent44.unreadCount.value, 2);
    expect(find.descendant(of: find.byType(Badge), matching: find.text('2')), findsOneWidget);

    // And the count refreshed elsewhere (a push) shows on the badge.
    api.routes['GET /v1/conversations'] = {'conversations': <Object>[]};
    await tester.runAsync(Agent44.refreshUnreadCount);
    await tester.pump();
    expect(find.descendant(of: find.byType(Badge), matching: find.text('2')), findsNothing);
  });

  testWidgets('Android tokens register once per user, move on sign-in and stop on sign-out', (tester) async {
    await configure(tester);
    await tester.runAsync(() async {
      await Agent44.setPushToken(androidToken);
      await Agent44.setPushToken(androidToken);
    });
    expect(api.called('POST', '/v1/push/devices'), hasLength(1));
    expect(lastRegistration(), {
      'token': androidToken,
      'app_version': '4.2.1',
      'locale': 'en-GB',
      'utc_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
      'enabled': true,
    }, reason: 'no provider (the key decides it) and no environment on Android');

    await tester.runAsync(() => Agent44.identify(const Agent44User(userId: 'u_1')));
    expect(api.called('POST', '/v1/push/devices'), hasLength(2), reason: 'the token moves to the identified user');

    final anonymousBefore = Agent44.client.identity.anonymousId;
    await tester.runAsync(Agent44.logout);
    final removal = api.called('DELETE', '/v1/push/devices').single;
    expect(removal.body, {'token': androidToken}, reason: 'the token goes in the body, never the URL (LR-21)');
    expect(removal.query, isEmpty);
    expect(api.calls.where((c) => c.path.contains(androidToken)), isEmpty);
    expect(Agent44.client.identity.userId, isNull);
    expect(Agent44.client.identity.anonymousId, isNot(anonymousBefore));
    expect(api.called('POST', '/v1/push/devices'), hasLength(3), reason: 'the device keeps campaigns for the new anonymous user');
  });

  testWidgets('logout offline signs out, clears the badge and doesn\'t throw', (tester) async {
    await configure(tester);
    await tester.runAsync(() async {
      await Agent44.setPushToken(androidToken);
      await Agent44.identify(const Agent44User(userId: 'u_1'));
    });
    expect(Agent44.unreadCount.value, 1);
    final anonymousBefore = Agent44.client.identity.anonymousId;
    final registrations = api.called('POST', '/v1/push/devices').length;

    api.offline = true;
    await tester.runAsync(() async {
      await Agent44.logout();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(Agent44.client.identity.userId, isNull);
    expect(Agent44.client.identity.anonymousId, isNot(anonymousBefore));
    expect(Agent44.unreadCount.value, 0);
    expect(api.called('DELETE', '/v1/push/devices'), hasLength(1), reason: 'unregistering was attempted');
    expect(api.called('POST', '/v1/push/devices'), hasLength(registrations + 1), reason: 'the re-sync was attempted');

    // Back online, the token moves to the new anonymous user.
    api.offline = false;
    await tester.runAsync(() => Agent44.setPushToken(androidToken));
    expect(api.called('POST', '/v1/push/devices'), hasLength(registrations + 2));
  });

  testWidgets('identify offline throws and leaves the device anonymous; a retry signs in', (tester) async {
    await configure(tester);
    await tester.runAsync(() => Agent44.setPushToken(androidToken));
    final anonymousId = Agent44.client.identity.anonymousId;
    final registrations = api.called('POST', '/v1/push/devices').length;

    api.offline = true;
    await tester.runAsync(() => expectLater(Agent44.identify(const Agent44User(userId: 'u_1')), throwsA(isA<Agent44Exception>())));
    expect(Agent44.client.identity.userId, isNull);
    expect(Agent44.client.identity.anonymousId, anonymousId);
    expect(await tester.runAsync(() => Agent44.client.identity.read('user_id')), isNull);
    expect(api.called('POST', '/v1/push/devices'), hasLength(registrations), reason: 'no re-sync for a sign-in that failed');

    api.offline = false;
    await tester.runAsync(() => Agent44.identify(const Agent44User(userId: 'u_1')));
    expect(Agent44.client.identity.userId, 'u_1');
    expect(await tester.runAsync(() => Agent44.client.identity.read('user_id')), 'u_1');
    expect(api.called('POST', '/v1/push/devices'), hasLength(registrations + 1), reason: 'the token moves to the user');
  });

  testWidgets('turning notifications off registers enabled: false', (tester) async {
    await configure(tester);
    await tester.runAsync(() async {
      await Agent44.setPushToken(androidToken);
      await Agent44.setPushToken(androidToken, enabled: false);
    });
    expect(api.called('POST', '/v1/push/devices'), hasLength(2));
    expect(lastRegistration()['enabled'], isFalse);
  });

  testWidgets('iOS sends the APNs token as lowercase hex, with its environment', (tester) async {
    await configure(
      tester,
      device: const DeviceContext(platform: 'ios', appVersion: '4.2.1'),
    );
    await tester.runAsync(() => Agent44.setPushToken(apnsTokenUpper, sandbox: true));
    expect(lastRegistration()['token'], apnsTokenUpper.toLowerCase());
    expect(lastRegistration()['environment'], 'sandbox');
    await tester.runAsync(() => Agent44.setPushToken(apnsTokenUpper, sandbox: false));
    expect(lastRegistration()['environment'], 'production');
  });

  test('recognises agent44 push payloads by a44_type', () {
    expect(Agent44.isAgent44Push({'a44_type': 'reply', 'a44_conversation_id': 'c1'}), isTrue);
    expect(Agent44.isAgent44Push({'a44_type': 'campaign', 'a44_message_id': 'm1'}), isTrue);
    expect(Agent44.isAgent44Push({'a44_type': 'something-new'}), isFalse);
    expect(Agent44.pushImageUrl({'a44_image': ' https://cdn.example.com/a.png '}), Uri.parse('https://cdn.example.com/a.png'));
    expect(Agent44.pushImageUrl({'a44_image': 'http://cdn.example.com/a.png'}), isNull);
    expect(Agent44.pushImageUrl({'a44_image': 'https:///a.png'}), isNull);
    expect(Agent44.pushImageUrl({'a44_image': 42}), isNull);
    expect(Agent44.pushImageUrl({}), isNull);
    expect(Agent44.isAgent44Push({'other': 'x'}), isFalse);
  });

  testWidgets('tapping a campaign counts as opened and hands its link to the app', (tester) async {
    await configure(tester, deepLinkSchemes: ['myapp']);
    Uri? opened;
    final handled = Agent44.handlePushTap({
      'a44_type': 'campaign',
      'a44_message_id': 'campaign-1',
      'a44_url': 'myapp://offers/spring',
    }, onOpenUrl: (url) => opened = url);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(handled, isTrue);
    expect(opened, Uri.parse('myapp://offers/spring'));
    expect(api.called('POST', '/v1/prompts/campaign-1/events').single.body, containsPair('type', 'clicked'));
    expect(Agent44.handlePushTap({'other': 'x'}), isFalse);
  });

  testWidgets('a campaign opens only https links and the app\'s own deep link schemes', (tester) async {
    await configure(tester, deepLinkSchemes: [' MyApp:// ', 'other-app']);
    final opened = <Uri>[];
    final logged = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
    try {
      bool tap(String link) =>
          Agent44.handlePushTap({'a44_type': 'campaign', 'a44_message_id': 'campaign-1', 'a44_url': link}, onOpenUrl: opened.add);
      for (final link in ['https://acme.com/spring', 'myapp://offers/spring', 'MYAPP://offers', 'other-app:settings']) {
        expect(tap(link), isTrue, reason: link);
      }
      for (final link in [
        'http://acme.com',
        'tel:+15551234',
        'intent://scan#Intent;scheme=zxing;end',
        'javascript:alert(1)',
        'sms:+15551234',
        'unknown://x',
        'https:no-host',
      ]) {
        expect(tap(link), isTrue, reason: 'still handled (counted as opened): $link');
      }
    } finally {
      debugPrint = print;
    }
    expect(opened.map((u) => '$u'), ['https://acme.com/spring', 'myapp://offers/spring', 'myapp://offers', 'other-app:settings']);
    expect(logged, hasLength(7));
    expect(logged.first, allOf(contains('ignored the campaign link http://acme.com'), contains('myapp, other-app')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(api.called('POST', '/v1/prompts/campaign-1/events'), hasLength(11));
  });

  testWidgets('without deepLinkSchemes a campaign opens only https links', (tester) async {
    await configure(tester);
    final opened = <Uri>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) {};
    try {
      for (final link in ['myapp://offers/spring', 'https://acme.com/spring']) {
        Agent44.handlePushTap({'a44_type': 'campaign', 'a44_url': link}, onOpenUrl: opened.add);
      }
    } finally {
      debugPrint = print;
    }
    expect(opened, [Uri.parse('https://acme.com/spring')]);
  });

  testWidgets('configure refuses a deep link scheme that isn\'t one', (tester) async {
    await configure(tester);
    for (final scheme in ['my app', '1app', 'myapp://offers', 'my_app']) {
      await tester.runAsync(
        () => expectLater(
          Agent44.configure(
            publicKey: testKey,
            storage: MemoryStorage(),
            httpClient: api.client,
            showInAppMessages: false,
            deepLinkSchemes: [scheme],
          ),
          throwsArgumentError,
          reason: scheme,
        ),
      );
    }
  });

  testWidgets('a foreground reply shows unless its conversation is open; campaigns always show', (tester) async {
    await configure(tester);
    expect(Agent44.handleForegroundPush({'a44_type': 'reply', 'a44_conversation_id': 'not-open'}), isTrue);
    expect(Agent44.handleForegroundPush({'a44_type': 'campaign', 'a44_message_id': 'm1'}), isTrue);
    expect(Agent44.handleForegroundPush({'other': 'x'}), isFalse);
  });

  group('tapping a reply notification', () {
    late GlobalKey<NavigatorState> navigator;
    const reply = {'a44_type': 'reply', 'a44_conversation_id': 'c1'};

    setUp(() => navigator = GlobalKey<NavigatorState>());

    void serve(String id, String text) {
      api.routes['GET /v1/conversations/$id'] = {
        'conversation': conversationJson(id: id),
        'messages': [messageJson('m-$id', 'teammate', text)],
      };
      api.routes['POST /v1/conversations/$id/read'] = null;
    }

    /// The app's runApp: its MaterialApp, with the navigator.
    Future<void> startApp(WidgetTester tester) => tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const SizedBox()));

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    /// Closes the conversation and checks it was the only screen pushed.
    Future<void> closeConversation(WidgetTester tester) async {
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump();
      expect(navigator.currentState!.canPop(), isFalse, reason: 'the conversation opened once');
    }

    testWidgets('before runApp waits for the navigator, then opens the conversation once', (tester) async {
      await configure(tester, navigatorKey: navigator, app: const SizedBox());
      serve('c1', 'Still there?');
      expect(Agent44.handlePushTap(reply), isTrue, reason: 'queued: it will open');
      await tester.pump();
      await tester.pump();
      expect(find.byType(ConversationScreen, skipOffstage: false), findsNothing);

      await startApp(tester);
      await settle(tester);
      expect(find.byType(ConversationScreen), findsOneWidget);
      expect(find.text('Still there?'), findsOneWidget);
      await closeConversation(tester);
      await settle(tester);
      expect(find.byType(ConversationScreen), findsNothing, reason: "it doesn't open again");
    });

    testWidgets('before configure and runApp (the app was opened by the tap) opens once both are done', (tester) async {
      api = makeApi();
      serve('c1', 'Still there?');
      await tester.pumpWidget(const SizedBox());
      final gate = Completer<void>();
      late Future<void> configured;
      await tester.runAsync(() async {
        configured = Agent44.configure(
          publicKey: testKey,
          storage: GatedStorage(gate.future),
          httpClient: api.client,
          showInAppMessages: false,
          device: androidDevice,
          navigatorKey: navigator,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(Agent44.isConfigured, isFalse);
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.pump();

      await tester.runAsync(() async {
        gate.complete();
        await configured;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byType(ConversationScreen, skipOffstage: false), findsNothing, reason: 'no navigator yet');

      await startApp(tester);
      await settle(tester);
      expect(find.text('Still there?'), findsOneWidget);
      await closeConversation(tester);
    });

    testWidgets('while configure runs, with the navigator up, opens when configure finishes', (tester) async {
      api = makeApi();
      serve('c1', 'Still there?');
      await startApp(tester);
      final gate = Completer<void>();
      late Future<void> configured;
      await tester.runAsync(() async {
        configured = Agent44.configure(
          publicKey: testKey,
          storage: GatedStorage(gate.future),
          httpClient: api.client,
          showInAppMessages: false,
          device: androidDevice,
          navigatorKey: navigator,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.pump();
      expect(find.byType(ConversationScreen, skipOffstage: false), findsNothing, reason: 'the SDK is still starting');

      await tester.runAsync(() async {
        gate.complete();
        await configured;
      });
      await settle(tester);
      expect(find.text('Still there?'), findsOneWidget);
      await closeConversation(tester);
    });

    testWidgets('a later tap replaces one still waiting', (tester) async {
      await configure(tester, navigatorKey: navigator, app: const SizedBox());
      serve('c1', 'First');
      serve('c2', 'Second');
      expect(Agent44.handlePushTap(reply), isTrue);
      expect(Agent44.handlePushTap({'a44_type': 'reply', 'a44_conversation_id': 'c2'}), isTrue);
      await startApp(tester);
      await settle(tester);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('First'), findsNothing);
      expect(api.called('GET', '/v1/conversations/c1'), isEmpty);
      await closeConversation(tester);
    });

    testWidgets('logout and signing in as someone else drop a waiting tap; a first sign-in keeps it', (tester) async {
      await configure(tester, navigatorKey: navigator, app: const SizedBox());
      serve('c1', 'Still there?');
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.runAsync(Agent44.logout);
      await startApp(tester);
      await settle(tester);
      expect(find.byType(ConversationScreen), findsNothing, reason: 'logout dropped it');

      // The anonymous user signs in: their conversations move to them, so it opens.
      await tester.pumpWidget(const SizedBox());
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.runAsync(() => Agent44.identify(const Agent44User(userId: 'u_1')));
      await startApp(tester);
      await settle(tester);
      expect(find.text('Still there?'), findsOneWidget);
      await closeConversation(tester);

      // Someone else signs in: it was for u_1, so it doesn't open.
      await tester.pumpWidget(const SizedBox());
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.runAsync(() => Agent44.identify(const Agent44User(userId: 'u_2')));
      await startApp(tester);
      await settle(tester);
      expect(find.byType(ConversationScreen), findsNothing, reason: 'signing in as u_2 dropped it');
    });

    testWidgets('with the app running opens the conversation at once, and a second tap doesn\'t stack it', (tester) async {
      await configure(
        tester,
        navigatorKey: navigator,
        app: MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      serve('c1', 'Still there?');
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.pump();
      expect(find.byType(ConversationScreen, skipOffstage: false), findsOneWidget, reason: 'pushed straight away');
      expect(Agent44.handlePushTap(reply), isTrue);
      await settle(tester);
      expect(find.text('Still there?'), findsOneWidget);
      await closeConversation(tester);
    });

    testWidgets('without a navigatorKey returns false', (tester) async {
      await configure(tester);
      expect(Agent44.handlePushTap(reply), isFalse);
      expect(Agent44.handlePushTap({'a44_type': 'reply'}), isFalse, reason: 'no conversation id');
    });
  });

  testWidgets('events: the session loads, and a foreground push is reported', (tester) async {
    final events = <Agent44Event>[];
    final sub = (await tester.runAsync(() async => Agent44.events.listen(events.add)))!;
    addTearDown(() => tester.runAsync(sub.cancel));
    await configure(tester);
    Agent44.handleForegroundPush({'a44_type': 'reply', 'a44_conversation_id': 'c1'});
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    final loaded = events.whereType<SessionLoaded>().first;
    expect(loaded.sessionId, Agent44.sessionId);
    expect(loaded.userId, isNull);
    expect(events.whereType<PushReceived>().single.data['a44_conversation_id'], 'c1');
  });

  testWidgets('configure loads the settings, and the brand colour follows them', (tester) async {
    await configure(tester);
    expect(Agent44.settings.value?.name, 'Akmi');
    expect(Agent44.brandColor, const Color(0xFF2F6BFF));
  });

  testWidgets('openChat resumes the newest open conversation', (tester) async {
    await configure(tester);
    api.routes['GET /v1/conversations/c1'] = {
      'conversation': conversationJson(id: 'c1'),
      'messages': [messageJson('m1', 'teammate', 'Still there?')],
    };
    api.routes['POST /v1/conversations/c1/read'] = null;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const SizedBox()));
    unawaited(Agent44.openChat(key.currentContext!));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Still there?'), findsOneWidget);
    expect(ConversationScreen.isOpen('c1'), isTrue);
    key.currentState!.pop();
    await tester.pumpAndSettle();
  });

  group('when configure fails', () {
    tearDown(() => debugAgent44FailLoudly = null);

    Future<void> configureWith(WidgetTester tester, String? key, {Agent44Storage? storage}) => tester.runAsync(
      () => Agent44.configure(
        publicKey: key,
        storage: storage ?? MemoryStorage(),
        httpClient: api.client,
        showInAppMessages: false,
        device: testDevice,
      ),
    );

    testWidgets('release builds start anyway, with the SDK off and every call safe', (tester) async {
      debugAgent44FailLoudly = false;
      await configure(tester);
      expect(Agent44.isConfigured, isTrue);
      for (final key in [null, '', '   ', 'a44_sec_0123456789abcdef0123456789abcdef', 'pk_live_0123456789abcdef', 'a44_pub_short']) {
        await configureWith(tester, key);
        expect(Agent44.isConfigured, isFalse, reason: '"$key"');
      }
      await configureWith(tester, testKey, storage: BrokenStorage());
      expect(Agent44.isConfigured, isFalse, reason: 'a storage error turns the SDK off too');

      api.calls.clear();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(floatingActionButton: Agent44Launcher()),
        ),
      );
      expect(find.byTooltip('Chat with us'), findsNothing, reason: 'the launcher hides while the SDK is off');
      final context = navigator.currentContext!;
      await tester.runAsync(() async {
        await Agent44.identify(const Agent44User(userId: 'u_1'));
        await Agent44.setAttributes({'plan': 'pro'});
        await Agent44.setSegments(['vip']);
        await Agent44.trackEvent('Upgraded');
        await Agent44.setPushToken(androidToken);
        await Agent44.logout();
        await Agent44.refreshUnreadCount();
        expect(await Agent44.checkInAppMessages(force: true), isNull);
        await expectLater(Agent44.runWorkflow('onboarding'), throwsA(isA<Agent44Exception>()));
      });
      Agent44.showMessage(const TextContent('Hi'));
      await Agent44.openChat(context);
      await Agent44.showMessenger(context);
      await Agent44.showHelpCenter(context);
      await Agent44.showConversation(context, 'c1');
      await tester.pumpAndSettle();
      expect(find.byType(ConversationScreen), findsNothing);
      expect(find.byType(MessengerScreen), findsNothing);
      expect(find.byType(HelpCenterScreen), findsNothing);
      expect(Agent44.handlePushTap({'a44_type': 'reply', 'a44_conversation_id': 'c1'}), isFalse);
      expect(Agent44.handleForegroundPush({'a44_type': 'reply', 'a44_conversation_id': 'c1'}), isTrue);
      expect(Agent44.sessionId, isEmpty);
      expect(Agent44.embed(const HelpCenterScreen()), isA<SizedBox>());
      expect(() => Agent44.client, throwsA(isA<Agent44NotConfiguredError>()), reason: 'the headless client needs isConfigured');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      expect(api.calls, isEmpty, reason: 'nothing reaches agent44 while the SDK is off');

      // A later configure with a good key turns it back on, launcher included.
      await configureWith(tester, testKey);
      await tester.pump();
      expect(Agent44.isConfigured, isTrue);
      expect(find.byTooltip('Chat with us'), findsOneWidget);
    });

    testWidgets('a reply tapped while the SDK is off, or while a configure that fails runs, never opens', (tester) async {
      debugAgent44FailLoudly = false;
      api = makeApi();
      api.routes['GET /v1/conversations/c1'] = {'conversation': conversationJson(id: 'c1'), 'messages': <Object>[]};
      api.routes['POST /v1/conversations/c1/read'] = null;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const SizedBox()));
      const reply = {'a44_type': 'reply', 'a44_conversation_id': 'c1'};

      // Tapped while configure runs; configure then fails and the SDK turns off.
      final gate = Completer<void>();
      late Future<void> configured;
      await tester.runAsync(() async {
        configured = Agent44.configure(
          publicKey: testKey,
          storage: GatedStorage(gate.future, BrokenStorage()),
          httpClient: api.client,
          showInAppMessages: false,
          device: testDevice,
          navigatorKey: navigator,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(Agent44.handlePushTap(reply), isTrue);
      await tester.runAsync(() async {
        gate.complete();
        await configured;
      });
      expect(Agent44.isConfigured, isFalse);

      // Tapped while it's off: not handled.
      expect(Agent44.handlePushTap(reply), isFalse);

      // A later configure that works doesn't open either tap.
      await tester.runAsync(
        () => Agent44.configure(
          publicKey: testKey,
          storage: MemoryStorage(),
          httpClient: api.client,
          showInAppMessages: false,
          device: testDevice,
          navigatorKey: navigator,
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      expect(find.byType(ConversationScreen, skipOffstage: false), findsNothing);
      expect(api.called('GET', '/v1/conversations/c1'), isEmpty);
    });

    testWidgets('a missing key opens a screen that says so and how to get one', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: const SizedBox()));
      await tester.runAsync(() => Agent44.configure(publicKey: ' ', storage: MemoryStorage(), showInAppMessages: false));
      unawaited(Agent44.openChat(navigatorKey.currentContext!));
      await tester.pumpAndSettle();
      expect(find.byType(KeySetupView), findsOneWidget);
      expect(find.textContaining('No public SDK key'), findsOneWidget);
      expect(find.textContaining('Settings › Apps'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(KeySetupView), findsNothing);
    });

    testWidgets('a key agent44 refuses at launch turns the screens into the key screen', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: const SizedBox()));
      final refused = http.Response('{"error":"Missing or invalid public SDK key"}', 401);
      final refusing = FakeApi({'POST /v1/identify': refused, 'GET /v1/messenger': refused, 'GET /v1/conversations': refused});
      await tester.runAsync(() async {
        await Agent44.configure(publicKey: testKey, storage: MemoryStorage(), httpClient: refusing.client, showInAppMessages: false);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      unawaited(Agent44.openChat(navigatorKey.currentContext!));
      await tester.pumpAndSettle();
      expect(find.byType(KeySetupView), findsOneWidget);
      expect(find.textContaining('refused the public SDK key'), findsOneWidget);
    });

    testWidgets('a key agent44 refuses shows the same screen in place of the error', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ErrorView(error: Agent44Exception('Missing or invalid public SDK key', statusCode: 401))),
        ),
      );
      expect(find.byType(KeySetupView), findsOneWidget);
      expect(find.textContaining('refused'), findsOneWidget);
    });

    testWidgets('debug builds fail loudly', (tester) async {
      debugAgent44FailLoudly = true;
      await configure(tester);
      await tester.runAsync(() async {
        // A bad key isn't thrown even here: the SDK's screens show it (KeySetupView).
        await Agent44.configure(publicKey: '', storage: MemoryStorage(), httpClient: api.client, showInAppMessages: false);
        expect(Agent44.isConfigured, isFalse);
        await Agent44.configure(publicKey: testKey, storage: MemoryStorage(), httpClient: api.client, showInAppMessages: false);
        expect(Agent44.isConfigured, isTrue);
        await expectLater(
          Agent44.configure(publicKey: testKey, storage: BrokenStorage(), httpClient: api.client, showInAppMessages: false),
          throwsStateError,
        );
        expect(Agent44.isConfigured, isFalse);
        await expectLater(Agent44.identify(const Agent44User(userId: 'u_1')), throwsA(isA<Agent44NotConfiguredError>()));
      });
      expect(() => Agent44.sessionId, throwsA(isA<Agent44NotConfiguredError>()));
      expect(() => Agent44.showMessage(const TextContent('Hi')), throwsA(isA<Agent44NotConfiguredError>()));
    });
  });

  testWidgets('openChat shows the chat at once, finds the newest open conversation, and ignores double taps', (tester) async {
    await configure(tester);
    final listed = Completer<void>();
    api.routes['GET /v1/conversations'] = (Call call) => listed.future.then(
      (_) => {
        'conversations': [conversationJson(id: 'c0', status: 'closed'), conversationJson(id: 'c1'), conversationJson(id: 'c2')],
      },
    );
    api.routes['GET /v1/conversations/c1'] = {
      'conversation': conversationJson(id: 'c1'),
      'messages': [messageJson('m1', 'teammate', 'Still there?')],
    };
    api.routes['POST /v1/conversations/c1/read'] = null;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(floatingActionButton: Agent44Launcher()),
      ),
    );

    await tester.tap(find.byTooltip('Chat with us'));
    await tester.tap(find.byTooltip('Chat with us'), warnIfMissed: false);
    unawaited(Agent44.openChat(navigator.currentContext!));
    await tester.pump();
    unawaited(Agent44.openChat(navigator.currentContext!));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Chat with us'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byType(ConversationScreen, skipOffstage: false),
      findsOneWidget,
      reason: 'one chat, up while the list is still loading, whatever the taps',
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(api.called('GET', '/v1/conversations/c1'), isEmpty);

    listed.complete();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Still there?'), findsOneWidget);
    expect(ConversationScreen.isOpen('c1'), isTrue);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(navigator.currentState!.canPop(), isFalse, reason: 'one chat was pushed');
    expect(ConversationScreen.isOpen('c1'), isFalse);

    // Once it's closed, it opens again.
    unawaited(Agent44.openChat(navigator.currentContext!));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Still there?'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('openChat starts a new conversation when the lookup fails', (tester) async {
    await configure(tester);
    api.routes['GET /v1/conversations'] = http.Response('{"error":"Not allowed"}', 403);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const SizedBox()));
    unawaited(Agent44.openChat(navigator.currentContext!, message: 'Hello'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Hi there!'), findsOneWidget, reason: 'the empty new chat');
    expect(find.widgetWithText(TextField, 'Hello'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('segments and timeline events go through the facade', (tester) async {
    await configure(tester);
    api.routes['POST /v1/segments'] = null;
    api.routes['POST /v1/events'] = null;
    await tester.runAsync(() async {
      await Agent44.setSegments(['vip']);
      await Agent44.trackEvent('Upgraded', color: Agent44EventColor.green);
    });
    expect(api.called('POST', '/v1/segments').single.body, {
      'segments': ['vip'],
      'overwrite': false,
    });
    expect((api.called('POST', '/v1/events').single.body! as Map)['color'], 'green');
  });
}
