import 'dart:async';

import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/horizon.dart' show HorizonAvatar;
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/quick_replies.dart' show QuickReplies;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

String _now([Duration ago = Duration.zero]) {
  final t = DateTime.now().toUtc().subtract(ago).toIso8601String();
  return t.endsWith('Z') ? '${t.substring(0, t.length - 1)}+00:00' : t;
}

const _question = {
  'type': 'picker',
  'id': 'topic',
  'text': 'Pick what fits best, or type your question.',
  'required': false,
  'style': 'quick_replies',
  'choices': [
    {'value': 'question', 'label': 'I have a question', 'selected': false},
    {'value': 'person', 'label': 'Talk to a person', 'selected': false},
  ],
};

Map<String, Object?> _messengerWithStarter({String kind = 'workflow'}) => {
  ...messengerJson,
  'idempotent_sends': true,
  'starter': {
    'workflow': 'welcome',
    'version': 3,
    'sender': {'name': 'Akmi', 'kind': kind},
    'messages': [
      {'type': 'text', 'text': 'Hi! How can we help today?'},
      _question,
    ],
  },
};

/// What agent44 answers when a starter opens the conversation: the greeting and question as
/// stored (the question answered), the user's message, and the workflow's next message.
Map<String, Object?> _opened(Call call) {
  final body = call.body! as Map<String, Object?>;
  return {
    'conversation': conversationJson(id: 'c7'),
    'messages': [
      messageJson(
        'g1',
        'agent',
        'Hi! How can we help today?',
        senderKind: 'workflow',
        authorName: 'Akmi',
        at: _now(const Duration(seconds: 3)),
      ),
      messageJson(
        'g2',
        'agent',
        'Pick what fits best, or type your question.\n• I have a question\n• Talk to a person',
        senderKind: 'workflow',
        authorName: 'Akmi',
        at: _now(const Duration(seconds: 2)),
        content: {
          ..._question,
          'choices': [
            {'value': 'question', 'label': 'I have a question', 'selected': false},
            {'value': 'person', 'label': 'Talk to a person', 'selected': true},
          ],
        },
      ),
      {...messageJson('u1', 'user', body['body']! as String, at: _now(const Duration(seconds: 1))), 'client_id': body['client_id']},
      messageJson('g3', 'agent', 'Connecting you with the team.', senderKind: 'workflow', authorName: 'Akmi', at: _now()),
    ],
  };
}

void main() {
  group('models', () {
    test('the messenger parses its starter, and a malformed one is null', () {
      final settings = MessengerSettings.fromJson(_messengerWithStarter(kind: 'ai_agent'));
      final starter = settings.starter!;
      expect(starter.workflow, 'welcome');
      expect(starter.version, 3);
      expect(starter.senderName, 'Akmi');
      expect(starter.senderKind, SenderKind.aiAgent);
      expect(starter.messages.first, isA<TextContent>());
      expect(starter.question!.isQuickReplies, isTrue);
      expect(starter.answer(choice: 'person').toJson(), {'workflow': 'welcome', 'version': 3, 'choice': 'person'});
      expect(starter.answer().toJson(), {'workflow': 'welcome', 'version': 3, 'choice': null});
      expect(MessengerSettings.fromJson(messengerJson).starter, isNull);
      expect(
        MessengerSettings.fromJson({
          ...messengerJson,
          'starter': {'workflow': 'x', 'messages': <Object>[]},
        }).starter,
        isNull,
      );
    });

    test('sender_kind tells the AI agent from a workflow', () {
      Message parse(Map<String, Object?> json) => Message.fromJson(json)!;
      expect(parse(messageJson('m', 'agent', 'Hi', senderKind: 'ai_agent')).isFromAiAgent, isTrue);
      expect(parse(messageJson('m', 'agent', 'Hi')).isFromAiAgent, isTrue, reason: 'older servers send none');
      final workflow = parse(messageJson('m', 'agent', 'Hi', senderKind: 'workflow'));
      expect(workflow.senderKind, SenderKind.workflow);
      expect(workflow.isFromAiAgent, isFalse);
      expect(parse(messageJson('m', 'teammate', 'Hi', senderKind: 'workflow')).senderKind, isNull);
      expect(PickerContent.fromJson({..._question})!.toJson()['style'], 'quick_replies');
      expect(PickerContent.fromJson({..._question, 'style': 'buttons'})!.isQuickReplies, isFalse);
    });

    test('the outbox keeps a starter answer with an unsent message', () async {
      final api = FakeApi({'POST /v1/conversations': (Call call) => _opened(call)});
      final client = await api.createClient();
      final outbox = client.outbox;
      outbox.add(
        outbox.newThread,
        body: 'Talk to a person',
        starter: const StarterAnswer(workflow: 'welcome', version: 3, choice: 'person'),
      );
      await outbox.sent.first;
      expect(
        api.called('POST', '/v1/conversations').single.body,
        sentBody({
          'body': 'Talk to a person',
          'starter': {'workflow': 'welcome', 'version': 3, 'choice': 'person'},
        }),
      );
    });
  });

  testWidgets('a new chat shows the starter, and a quick reply opens the conversation from it', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': _messengerWithStarter(),
      'POST /v1/conversations': (Call call) => _opened(call),
      'GET /v1/conversations/c7': (Call call) => {'conversation': conversationJson(id: 'c7'), 'messages': <Object>[]},
      'POST /v1/conversations/c7/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);

    expect(find.text('Hi! How can we help today?'), findsOneWidget);
    expect(find.text('Pick what fits best, or type your question.'), findsOneWidget);
    expect(find.byType(QuickReplies), findsOneWidget);
    expect(find.byType(HorizonAvatar), findsNothing, reason: 'a workflow never has the AI agent\'s face');
    expect(find.text('AI'), findsNothing);

    await tester.tap(find.text('Talk to a person'));
    await settle(tester);

    final call = api.called('POST', '/v1/conversations').single;
    expect(
      call.body,
      sentBody({
        'body': 'Talk to a person',
        'starter': {'workflow': 'welcome', 'version': 3, 'choice': 'person'},
      }),
    );
    // The stored messages replace the drawn starter, once each.
    expect(find.text('Hi! How can we help today?'), findsOneWidget);
    expect(
      find.text('Pick what fits best, or type your question.'),
      findsOneWidget,
      reason: 'the bubble shows the question, not the • list',
    );
    expect(find.text('Connecting you with the team.'), findsOneWidget);
    expect(find.byType(QuickReplies), findsNothing, reason: 'answered');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('typing in a new chat sends the starter with no choice', (tester) async {
    final api = FakeApi({
      'GET /v1/messenger': _messengerWithStarter(),
      'POST /v1/conversations': (Call call) => _opened(call),
      'GET /v1/conversations/c7': (Call call) => {'conversation': conversationJson(id: 'c7'), 'messages': <Object>[]},
      'POST /v1/conversations/c7/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(pollInterval: Duration(hours: 1))));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Where is my order?');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await settle(tester);
    expect(
      api.called('POST', '/v1/conversations').single.body,
      sentBody({
        'body': 'Where is my order?',
        'starter': {'workflow': 'welcome', 'version': 3, 'choice': null},
      }),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('quick replies answer the newest question in a conversation, and only while unanswered', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [
          messageJson('m1', 'user', 'Hello', at: _now(const Duration(minutes: 2))),
          messageJson(
            'm2',
            'agent',
            'Pick one\n• I have a question\n• Talk to a person',
            senderKind: 'ai_agent',
            at: _now(const Duration(minutes: 1)),
            content: _question,
          ),
        ],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => {'message': messageJson('m3', 'user', 'I have a question', at: _now())},
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);

    expect(find.byType(QuickReplies), findsOneWidget);
    expect(find.byType(HorizonAvatar), findsOneWidget, reason: 'the AI agent keeps its face');
    expect(find.textContaining('•'), findsNothing, reason: 'the chips replace the text list');
    await tester.tap(find.text('I have a question'));
    await settle(tester);
    expect(api.called('POST', '/v1/conversations/c1/messages').single.body, {
      'body': 'I have a question',
      'reply_to': 'm2',
      'choice': {'id': 'topic', 'value': 'question'},
    });
    expect(find.byType(QuickReplies), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tapped chip stays while its answer is sent, and the others fade out', (tester) async {
    final answer = Completer<Object?>();
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [
          messageJson('m2', 'agent', 'Pick one', senderKind: 'workflow', at: _now(const Duration(minutes: 1)), content: _question),
        ],
      },
      'POST /v1/conversations/c1/read': null,
      'POST /v1/conversations/c1/messages': (Call call) => answer.future,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);

    double opacityOf(String label) =>
        tester.widget<AnimatedOpacity>(find.ancestor(of: find.text(label), matching: find.byType(AnimatedOpacity)).first).opacity;
    expect(opacityOf('Talk to a person'), 1);
    await tester.tap(find.text('I have a question'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacityOf('Talk to a person'), 0, reason: 'the other chip fades out');
    expect(opacityOf('I have a question'), 1, reason: 'the tapped chip stays');

    answer.complete({'message': messageJson('m3', 'user', 'I have a question', at: _now())});
    await settle(tester);
    expect(find.byType(QuickReplies), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an answered or older question has no chips', (tester) async {
    final api = FakeApi({
      'GET /v1/conversations/c1': {
        'conversation': conversationJson(),
        'messages': [
          messageJson('m2', 'agent', 'Pick one', senderKind: 'workflow', at: _now(const Duration(minutes: 2)), content: _question),
          messageJson('m3', 'teammate', 'Hi, Priya here', at: _now(const Duration(minutes: 1))),
        ],
      },
      'POST /v1/conversations/c1/read': null,
    });
    final client = await tester.runAsync(api.createClient);
    await tester.pumpWidget(harness(client!, const ConversationScreen(conversationId: 'c1', pollInterval: Duration(hours: 1))));
    await settle(tester);
    expect(find.byType(QuickReplies), findsNothing);
    expect(find.text('I have a question'), findsNothing, reason: 'a quick-reply picker draws no buttons in the bubble');
    await tester.pumpWidget(const SizedBox());
  });
}
