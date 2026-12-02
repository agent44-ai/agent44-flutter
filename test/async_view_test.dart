import 'package:agent44/src/ui/common.dart';
import 'package:agent44/src/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('reload loads again and rebuilds with the new value', (tester) async {
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncView<int>(
            load: () async => ++loads,
            builder: (context, value, reload) => TextButton(onPressed: reload, child: Text('loaded $value')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('loaded 1'), findsOneWidget);

    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('loaded 2'), findsOneWidget);
  });
}
