import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ios_without_a_mac/main.dart';

void main() {
  testWidgets('shows title and increments tap counter', (tester) async {
    await tester.pumpWidget(const App());

    expect(find.text('Flutter on iPhone'), findsOneWidget);
    expect(find.text('Built without a Mac'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();

    expect(find.text('0'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });
}
