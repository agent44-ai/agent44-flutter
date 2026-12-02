import 'package:agent44/agent44.dart';
import 'package:agent44/src/agent44.dart' show debugAgent44FailLoudly;
import 'package:agent44/src/core/log.dart' show setSdkErrorHandler;
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_api.dart';

const _token = 'fcm-token_0123456789abcdef';
const _device = DeviceContext(platform: 'android', appVersion: '4.2.1', locale: 'en-GB');

typedef _Report = ({Object error, StackTrace? stack, Agent44ErrorContext context});

void main() {
  late FakeApi api;
  late List<_Report> reports;

  setUp(() => reports = []);
  tearDown(() {
    setSdkErrorHandler(null);
    debugAgent44FailLoudly = null;
  });

  void record(Object error, StackTrace? stack, Agent44ErrorContext context) => reports.add((error: error, stack: stack, context: context));

  Map<String, Object?> routes() => {
    'POST /v1/identify': null,
    'GET /v1/messenger': messengerJson,
    'GET /v1/conversations': {'conversations': <Object>[]},
    'POST /v1/push/devices': {'id': 'd1', 'enabled': true},
    'DELETE /v1/push/devices': null,
  };

  Future<void> configure(WidgetTester tester, {Map<String, Object?> overrides = const {}, Agent44ErrorHandler? onError}) async {
    api = FakeApi({...routes(), ...overrides});
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.runAsync(() async {
      await Agent44.configure(
        publicKey: testKey,
        storage: MemoryStorage(),
        httpClient: api.client,
        showInAppMessages: false,
        device: _device,
        onError: onError ?? record,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  }

  Iterable<_Report> about(Agent44ErrorContext context) => reports.where((r) => r.context == context);

  testWidgets('a failed launch ping is reported with its stack trace, and nothing else is', (tester) async {
    await configure(tester, overrides: {'POST /v1/identify': http.Response('{"error":"Invalid key"}', 401)});
    expect(Agent44.isConfigured, isTrue, reason: 'the SDK carries on');
    final report = about(Agent44ErrorContext.ping).single;
    expect(report.error, isA<Agent44Exception>().having((e) => e.statusCode, 'statusCode', 401));
    expect(report.stack, isNotNull);
    expect(reports.map((r) => r.context), [Agent44ErrorContext.ping], reason: 'settings and unread count loaded fine');
    expect(Agent44ErrorContext.ping.name, 'ping');
  });

  testWidgets('a failed push registration is reported, without the request (which can hold the token)', (tester) async {
    await configure(
      tester,
      overrides: {
        'POST /v1/push/devices': http.Response('{"error":"Push isn\'t set up for this app"}', 422),
        'DELETE /v1/push/devices': (Call _) => throw http.ClientException('offline'),
      },
    );
    await tester.runAsync(() => Agent44.setPushToken(_token));
    final registration = about(Agent44ErrorContext.pushToken).single;
    expect(registration.error, isA<Agent44Exception>().having((e) => e.message, 'message', 'Push isn\'t set up for this app'));
    expect(Agent44ErrorContext.pushToken.name, 'push_token');

    reports.clear();
    await tester.runAsync(Agent44.logout);
    final removal = about(Agent44ErrorContext.pushToken).first.error as Agent44Exception;
    expect(removal.isNetworkError, isTrue);
    expect(removal.cause, isNull, reason: 'the cause can name the request');
    expect('$removal', isNot(contains(_token)));
  });

  testWidgets('a callback that throws, at once or later, breaks nothing', (tester) async {
    for (final Agent44ErrorHandler onError in [
      (_, _, _) => throw StateError('the crash reporter is broken'),
      (_, _, _) => Future<void>.error(StateError('the crash reporter failed later')),
    ]) {
      await configure(tester, overrides: {'POST /v1/identify': http.Response('{"error":"Invalid key"}', 401)}, onError: onError);
      expect(Agent44.isConfigured, isTrue);
      await tester.runAsync(() async {
        await Agent44.setPushToken(_token);
        await Agent44.refreshUnreadCount();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(api.called('POST', '/v1/push/devices'), isNotEmpty, reason: 'the launch carried on after the ping was reported');
      // flutter_test fails the test on an error that reaches the zone uncaught.
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a workspace without a help center, and Ask AI over its limit, are not failures', (tester) async {
    await configure(
      tester,
      overrides: {'POST /v1/help/ask': http.Response('{"error":"You\'ve asked a lot of questions. Try again later."}', 429)},
    );
    reports.clear();
    final info = await tester.runAsync(() => Agent44.client.help.info());
    expect(info, isNull, reason: 'GET /v1/help is a 404');
    final events = await tester.runAsync(() => Agent44.client.help.ask('How do I get a refund?').toList());
    expect(events!.single, isA<AskFailed>().having((e) => e.limited, 'limited', isTrue));
    expect(reports, isEmpty);
  });

  testWidgets('an Ask AI answer that fails is reported', (tester) async {
    await configure(tester, overrides: {'POST /v1/help/ask': http.Response('{"error":"AI answers are off"}', 403)});
    await tester.runAsync(() => Agent44.client.help.ask('How do I get a refund?').toList());
    expect(about(Agent44ErrorContext.askAi).single.error, isA<Agent44Exception>().having((e) => e.statusCode, 'statusCode', 403));
  });

  testWidgets('a bad key is reported, never thrown, in release and debug builds alike', (tester) async {
    for (final loud in [false, true]) {
      debugAgent44FailLoudly = loud;
      reports.clear();
      await tester.runAsync(() => Agent44.configure(publicKey: 'a44_sec_0123456789abcdef0123456789abcdef', onError: record));
      expect(Agent44.isConfigured, isFalse);
      expect(reports.single.context, Agent44ErrorContext.configure);
      expect(reports.single.error, isArgumentError);
      expect(reports.single.stack, isNotNull);
    }
  });

  test('every context has a distinct snake_case name', () {
    final names = Agent44ErrorContext.values.map((c) => c.name).toList();
    expect(names.toSet(), hasLength(names.length));
    for (final name in names) {
      expect(name, matches(RegExp(r'^[a-z]+(_[a-z]+)*$')));
    }
  });
}
