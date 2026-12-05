import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/horizon.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:agent44/src/ui/messenger/chatbox/bubbles.dart';
import 'package:agent44/src/ui/motion.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

// The motion contract (agent44-nextjs docs/sdk/motion.md): the same numbers as every client.
void main() {
  setUp(() => Agent44Motion.animate = true);
  tearDown(() => Agent44Motion.animate = false);

  test('tokens match the contract', () {
    expect(Agent44Motion.micro.inMilliseconds, 120);
    expect(Agent44Motion.short.inMilliseconds, 200);
    expect(Agent44Motion.medium.inMilliseconds, 280);
    expect(Agent44Motion.long.inMilliseconds, 340);
    expect(Agent44Motion.exit.inMilliseconds, 240);
    expect(Agent44Motion.enter, const Cubic(0.33, 1, 0.68, 1));
    expect(Agent44Motion.leave, const Cubic(0.32, 0, 0.67, 0));
    expect(Agent44Motion.move, const Cubic(0.65, 0, 0.35, 1));
    expect(Agent44Motion.typingLoop.inMilliseconds, 1200);
    expect(Agent44Motion.scanLoop.inMilliseconds, 1800);
    expect(Agent44Motion.blinkLoop.inMilliseconds, 5500);
  });

  test('the settle spring overshoots a little and comes to rest', () {
    const spring = SpringCurve();
    expect(spring.transform(0), 0);
    expect(spring.transform(1), closeTo(1, 0.01));
    final peak = [for (var i = 0; i <= 100; i++) spring.transform(i / 100)].reduce((a, b) => a > b ? a : b);
    expect(peak, inInclusiveRange(1.005, 1.03));
  });

  test('the eyes scan there and back and blink shut near the end of the cycle', () {
    expect(horizonScan(0), -1);
    expect(horizonScan(0.5), closeTo(1, 1e-9));
    expect(horizonBlink(0.5), 1);
    expect(horizonBlink(0.95), closeTo(0.1, 1e-9));
  });

  testWidgets('only messages that arrive while the thread is open animate in', (tester) async {
    final api = FakeApi({});
    final client = await tester.runAsync(api.createClient);
    ChatEntry entry(String id, MessageAuthor author) =>
        ChatEntry(id: id, author: author, body: 'Message $id', createdAt: DateTime.utc(2026, 12, 5, 10));
    Widget thread(List<ChatEntry> entries) => harness(client!, Scaffold(body: ChatThread(entries: entries)));

    await tester.pumpWidget(thread([entry('a', MessageAuthor.agent)]));
    Opacity? opacityOver(String text) =>
        tester.widgetList<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity))).firstOrNull;
    expect(opacityOver('Message a'), isNull, reason: 'the first load is drawn as it is');

    await tester.pumpWidget(thread([entry('a', MessageAuthor.agent), entry('b', MessageAuthor.agent)]));
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacityOver('Message b')!.opacity, inExclusiveRange(0, 1), reason: 'a new one fades in');
    expect(opacityOver('Message a'), isNull, reason: 'what was there stays still');
    await tester.pump(Agent44Motion.short);
    expect(opacityOver('Message b'), isNull, reason: 'and settles');
  });

  testWidgets('under reduced motion an entrance is only a short fade', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Agent44Enter(child: Text('Hi')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(Transform), findsNothing, reason: 'nothing moves or scales');
    await tester.pump(Agent44Motion.micro);
    expect(find.byType(Opacity), findsNothing);
  });
}
