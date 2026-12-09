import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/utils/tv_focus.dart';

void main() {
  const activationKeys = <LogicalKeyboardKey>[
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.gameButtonSelect,
    LogicalKeyboardKey.space,
  ];

  for (final key in activationKeys) {
    testWidgets('focused TV item activates for ${key.keyLabel}', (tester) async {
      var selections = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FocusableScale(
              autofocus: true,
              onSelect: () => selections++,
              child: const Text('TV item'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(key);
      await tester.pump();

      expect(selections, 1);
    });
  }

  testWidgets('touch tap still activates TV item', (tester) async {
    var selections = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusableScale(
            autofocus: true,
            onSelect: () => selections++,
            child: const Text('TV item'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('TV item'));
    await tester.pump();

    expect(selections, 1);
  });
}
