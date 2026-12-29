import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reaches a field and taps it. An off-screen tap misses silently.
Future<void> tapField(WidgetTester tester, String key) async {
  final field = find.byKey(ValueKey(key));
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
}

/// Chooses [value] from the window with the search box.
Future<void> pickFrom(WidgetTester tester, String key, String value, {String? search}) async {
  await tapField(tester, key);
  await tester.enterText(find.byKey(const ValueKey('picker_search')), search ?? value);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('pick:$value')));
  await tester.pumpAndSettle();
}

/// Gives an answer that is not in the list.
Future<void> pickTyped(WidgetTester tester, String key, String value) async {
  await tapField(tester, key);
  await tester.enterText(find.byKey(const ValueKey('picker_search')), value);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('pick_typed')));
  await tester.pumpAndSettle();
}

/// Types a date as mm/dd/yyyy into the window that opens.
Future<void> typeDate(WidgetTester tester, String key, String date) async {
  await tapField(tester, key);
  await tester.enterText(find.descendant(of: find.byType(DatePickerDialog), matching: find.byType(TextField)), date);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// Longer than the pause after a step in which Next does nothing, so a double click skips no step.
Future<void> settleStep(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 600));
}

/// What a field shows, wherever its text is.
Finder shownIn(String key, String text) =>
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(text));
