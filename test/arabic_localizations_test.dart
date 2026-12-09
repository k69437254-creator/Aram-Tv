import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Arabic MaterialLocalizations are available to text-selection toolbar',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(body: TextField()),
        ),
      );
      await tester.pumpAndSettle();

      final textFieldContext = tester.element(find.byType(TextField));
      final localizations = MaterialLocalizations.of(textFieldContext);
      expect(localizations.selectAllButtonLabel, isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
