import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show LoadingView;
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart' show DaySeparator, MessageBubble;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

Map<String, Object?> teamMessenger() => {
  ...messengerJson,
  'team': {
    'online': true,
    'reply_time': 'minutes',
    'expected_reply': 'Usually replies in a few minutes',
    'avatars': [
      {'name': 'Priya', 'avatar_url': null},
      {'name': 'Sam', 'avatar_url': null},
    ],
  },
};

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

String _now([Duration ago = Duration.zero]) {
  final t = DateTime.now().toUtc().subtract(ago).toIso8601String();
  return t.endsWith('Z') ? '${t.substring(0, t.length - 1)}+00:00' : t;
}

void main() {
  testWidgets('the header shows the workspace, its team and when it replies', (tester) async {
    final api = FakeApi({'GET /v1/messenger': teamMessenger()});
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.text('Akmi'), findsOneWidget);
    expect(find.text('Usually replies in a few minutes'), findsWidgets);
    expect(find.byTooltip('Previous conversations'), findsOneWidget);
    expect(find.byTooltip('Search help'), findsOneWidget, reason: 'the workspace shows help');
    expect(find.text('Online'), findsOneWidget, reason: 'the team is online');
    // The empty chat shows a face per teammate over the greeting.
    expect(find.text('P'), findsOneWidget);
    expect(find.text('S'), findsOneWidget);
    expect(find.textContaining('Hi there!'), findsOneWidget, reason: 'an empty chat greets the user');
  });

  testWidgets('bubbles group by speaker, with a day separator and the tail on the speaker\'s side', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [
          messageJson('m1', 'user', 'Hello', at: _now(const Duration(minutes: 3))),
          messageJson('m2', 'teammate', 'Hi!', at: _now(const Duration(minutes: 2))),
          messageJson('m3', 'teammate', 'How can I help?', at: _now(const Duration(minutes: 1))),
        ],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);

    final bubbles = {for (final b in tester.widgetList<MessageBubble>(find.byType(MessageBubble))) b.entry.id: b};
    expect(bubbles['m2']!.first && !bubbles['m2']!.last, isTrue);
    expect(!bubbles['m3']!.first && bubbles['m3']!.last, isTrue);
    expect(find.text('Priya'), findsOneWidget, reason: 'the name shows once per group');
    expect(find.byType(DaySeparator), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    // The team's tail is the top start, under their name, and the bottom start too
    // while the group goes on.
    final continued = MessageBubble.radius(mine: false, first: false, last: false);
    expect(continued.topLeft, const Radius.circular(6));
    expect(continued.bottomLeft, const Radius.circular(6));
    expect(continued.topRight, const Radius.circular(20));
    expect(MessageBubble.radius(mine: false, first: true).bottomLeft, const Radius.circular(20));
    final mine = MessageBubble.radius(mine: true, first: true);
    expect(mine.topRight, const Radius.circular(20));
    expect(mine.bottomRight, const Radius.circular(6));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the send button lights up with text, and the first message gets the reply note', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': teamMessenger(),
      'POST /v1/conversations': (Call call) => {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'user', 'Help!', at: _now())],
      },
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    FilledButton send() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'));
    expect(send().onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Help!');
    await tester.pump();
    expect(send().onPressed, isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await settle(tester);
    expect(find.text('Help!'), findsOneWidget);
    expect(find.text('Usually replies in a few minutes'), findsWidgets, reason: 'the note under the first message');
    expect(find.textContaining('Sent ·'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a local picker sends the choice, locks, and is reported', (tester) async {
    final api = FakeApi({
      'POST /v1/conversations': (Call call) => {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'user', 'Billing', at: _now())],
      },
    });
    final client = await tester.runAsync(api.createClient);
    final events = <Agent44Event>[];
    // Listen in the real zone, where the client lives.
    final sub = (await tester.runAsync(() async => client!.events.listen(events.add)))!;
    client!.showMessage(
      const PickerContent(
        id: 'topic',
        text: 'What is it about?',
        choices: [
          PickerChoice(value: 'billing', label: 'Billing'),
          PickerChoice(value: 'bug', label: 'A bug'),
        ],
      ),
    );
    await tester.pumpWidget(harness(client, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.text('What is it about?'), findsOneWidget);
    await tester.tap(find.text('Billing'));
    await settle(tester);
    expect(api.called('POST', '/v1/conversations').single.body, {
      'body': 'Billing',
      'choice': {'id': 'topic', 'value': 'billing'},
    });
    final picker = client.localMessages.single.content as PickerContent;
    expect(picker.selected?.value, 'billing');
    final other = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'A bug'));
    expect(other.onPressed, isNull, reason: 'the other choices lock');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(events.whereType<PickerAnswered>().single.value, 'billing');
    expect(events.whereType<MessageSent>(), hasLength(1));
    await tester.runAsync(sub.cancel);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a bot field from the server answers with reply_to; carousels render', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [
          messageJson(
            'm1',
            'agent',
            '',
            at: _now(const Duration(minutes: 2)),
            content: {
              'type': 'carousel',
              'text': 'Our plans',
              'targets': [
                {'title': 'Starter', 'description': 'For one', 'actions': <Object>[]},
                {'title': 'Pro', 'description': 'For teams', 'actions': <Object>[]},
              ],
            },
          ),
          messageJson(
            'm2',
            'agent',
            'Your order number?',
            at: _now(const Duration(minutes: 1)),
            content: {'type': 'field', 'id': 'order', 'text': 'Your order number?', 'explain': 'e.g. A-1234'},
          ),
        ],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => {'message': messageJson('m3', 'user', 'A-77', at: _now())},
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.text('Our plans'), findsOneWidget);
    expect(find.text('Starter'), findsOneWidget);
    expect(find.text('Pro'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'e.g. A-1234'), 'A-77');
    await tester.pump();
    await tester.tap(find.byTooltip('Send').first);
    await settle(tester);
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {
      'body': 'A-77',
      'reply_to': 'm2',
      'choice': {'id': 'order', 'value': 'A-77'},
    });
    expect(find.widgetWithText(TextField, 'e.g. A-1234'), findsNothing, reason: 'the field shows its answer');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('welcome messages open new conversations only', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'teammate', 'Earlier chat')],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    client!.setWelcomeMessages(const [TextContent('Welcome! Ask us anything.')]);
    await tester.pumpWidget(harness(client, const ConversationScreen(key: ValueKey('new'), pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.text('Welcome! Ask us anything.'), findsOneWidget);
    await tester.pumpWidget(
      harness(client, const ConversationScreen(key: ValueKey('c1'), conversationId: 'c1', pollInterval: Duration(hours: 1))),
    );
    await settle(tester);
    expect(find.text('Earlier chat'), findsOneWidget);
    expect(find.text('Welcome! Ask us anything.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chat events: opened, received on a poll, closed', (tester) async {
    var poll = 0;
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': [
          if (call.query['since'] == null) messageJson('m1', 'user', 'Hi', at: _now(const Duration(minutes: 1))),
          if (call.query['since'] != null && poll++ == 0) messageJson('m2', 'teammate', 'Hello!', at: _now()),
        ],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    final events = <Agent44Event>[];
    final sub = (await tester.runAsync(() async => client!.events.listen(events.add)))!;
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4))));
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(events.map((e) => e.runtimeType), [ChatOpened, MessageReceived, ChatClosed]);
    expect((events[1] as MessageReceived).message.body, 'Hello!');
    expect((events.first as ChatOpened).conversationId, 'c1');
    await tester.runAsync(sub.cancel);
  });

  testWidgets('resumeLatest: a message written while it looks goes to the conversation it finds', (tester) async {
    final listed = Completer<void>();
    final api = FakeApi({
      'GET /v1/conversations': (Call call) => listed.future.then(
        (_) => {
          'conversations': [conversationJson(id: 'c1')],
        },
      ),
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'teammate', 'Earlier chat', at: _now(const Duration(minutes: 1)))],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => {'message': messageJson('m2', 'user', 'Me again', at: _now())},
    });
    final client = await tester.runAsync(api.createClient);
    client!.setWelcomeMessages(const [TextContent('Welcome! Ask us anything.')]);
    await tester.pumpWidget(harness(client, const ConversationScreen(resumeLatest: true, pollInterval: Duration(hours: 1))));
    await tester.pump();
    expect(find.byType(LoadingView), findsOneWidget, reason: 'loading while it looks');
    expect(find.text('Welcome! Ask us anything.'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Me again');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pump();
    listed.complete();
    for (var i = 0; i < 3; i++) {
      await settle(tester);
    }
    expect(api.called('POST', '/v1/conversations'), isEmpty, reason: 'no new conversation');
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, sentBody({'body': 'Me again'}));
    expect(find.text('Earlier chat'), findsOneWidget);
    expect(find.text('Me again'), findsOneWidget);
    expect(find.text('Welcome! Ask us anything.'), findsNothing, reason: 'an existing conversation has no welcome');
    expect(ConversationScreen.isOpen('c1'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('resumeLatest: with no open conversation it starts a new one', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations': {
        'conversations': [conversationJson(id: 'c1', status: 'closed')],
      },
    });
    final client = await tester.runAsync(api.createClient);
    final events = <Agent44Event>[];
    final sub = (await tester.runAsync(() async => client!.events.listen(events.add)))!;
    client!.setWelcomeMessages(const [TextContent('Welcome! Ask us anything.')]);
    await tester.pumpWidget(harness(client, const ConversationScreen(resumeLatest: true, pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.text('Welcome! Ask us anything.'), findsOneWidget);
    expect(api.called('GET', '/v1/conversations/c1'), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(events.map((e) => e.runtimeType), [ChatOpened, ChatClosed]);
    expect((events.first as ChatOpened).conversationId, isNull);
    await tester.runAsync(sub.cancel);
  });

  testWidgets('resumeLatest: a lookup that hangs falls back to a new conversation', (tester) async {
    final listed = Completer<void>();
    final api = FakeApi({
      'GET /v1/conversations': (Call call) => listed.future.then(
        (_) => {
          'conversations': [conversationJson(id: 'c1')],
        },
      ),
    });
    final client = await tester.runAsync(api.createClient);
    client!.setWelcomeMessages(const [TextContent('Welcome! Ask us anything.')]);
    await tester.pumpWidget(harness(client, const ConversationScreen(resumeLatest: true, pollInterval: Duration(hours: 1))));
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(LoadingView), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Welcome! Ask us anything.'), findsOneWidget);
    listed.complete();
    await settle(tester);
    expect(api.called('GET', '/v1/conversations/c1'), isEmpty, reason: 'a late answer is ignored');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new conversation whose response has no messages still counts as sent', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': teamMessenger(),
      'POST /v1/conversations': (Call call) => {'conversation': conversationJson(), 'messages': <Object>[]},
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': [messageJson('m1', 'user', 'Help!', at: _now())],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    final events = <Agent44Event>[];
    final sub = (await tester.runAsync(() async => client!.events.listen(events.add)))!;
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Help!');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await settle(tester);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Something went wrong'), findsNothing, reason: 'the message was sent');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty, reason: 'the draft is cleared');
    expect(api.called('POST', '/v1/conversations'), hasLength(1));
    expect(api.called('GET', '/v1/conversations/c1'), hasLength(1), reason: 'the thread loads to show the message');
    expect(find.text('Help!'), findsOneWidget);
    expect(events.whereType<MessageSent>(), isEmpty, reason: 'no message to report');
    expect(ConversationScreen.isOpen('c1'), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(sub.cancel);
  });

  testWidgets('polling pauses while another screen covers the chat, and catches up when it is back', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': [if (call.query['since'] == null) messageJson('m1', 'user', 'Hi', at: _now(const Duration(minutes: 1)))],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      harness(
        client!,
        const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4)),
        navigatorKey: navigator,
      ),
    );
    await settle(tester);
    int polls() => api.called('GET', '/v1/conversations/c1').where((c) => c.query['since'] != null).length;
    expect(api.called('GET', '/v1/conversations/c1'), hasLength(1), reason: 'the first load');
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(polls(), 1, reason: 'polls while on top');

    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Covering')))));
    await tester.pumpAndSettle();
    expect(find.text('Covering'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
    }
    expect(polls(), 1, reason: 'no polling while covered');

    navigator.currentState!.pop();
    await tester.pump();
    await settle(tester);
    expect(polls(), 2, reason: 'checks once as soon as the chat is back on top');
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(polls(), 3, reason: 'and keeps polling');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('polling still pauses while the app is in the background', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': (Call call) => {
        'conversation': conversationJson(),
        'messages': [if (call.query['since'] == null) messageJson('m1', 'user', 'Hi', at: _now(const Duration(minutes: 1)))],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(seconds: 4))));
    await settle(tester);
    int polls() => api.called('GET', '/v1/conversations/c1').where((c) => c.query['since'] != null).length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(polls(), 0, reason: 'no polling in the background');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(polls(), 1, reason: 'checks once on resume');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the launcher shows the unread count', (tester) async {
    addTearDown(() => Agent44.unreadCount.value = 0);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(floatingActionButton: Agent44Launcher())));
    expect(find.byTooltip('Chat with us'), findsOneWidget);
    expect(find.text('3'), findsNothing);
    Agent44.unreadCount.value = 3;
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    Agent44.unreadCount.value = 12;
    await tester.pump();
    expect(find.text('9+'), findsOneWidget);
    expect(Agent44Launcher.location, FloatingActionButtonLocation.endFloat);
    expect(Agent44Launcher.onLeft, isFalse);
  });
}
