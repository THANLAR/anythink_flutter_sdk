import 'package:anythink_sdk_example/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('offline demo signs in, loads more, filters, and signs out', (
    tester,
  ) async {
    await tester.pumpWidget(const TaskInboxApp());
    expect(find.text('Offline demo'), findsOneWidget);

    final open = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Open demo'),
    );
    await _runAction(tester, open.onPressed! as Future<void> Function());
    expect(find.text('reviewer@example.test'), findsOneWidget);
    expect(find.text('Review the first app build'), findsOneWidget);
    expect(find.text('Confirm the empty-list state'), findsNothing);

    await tester.ensureVisible(find.text('Load more'));
    final more = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Load more'),
    );
    await _runAction(tester, more.onPressed! as Future<void> Function());
    expect(find.text('Confirm the empty-list state'), findsOneWidget);

    final completed = find.widgetWithText(ChoiceChip, 'Completed');
    await tester.ensureVisible(completed);
    final select =
        tester.widget<ChoiceChip>(completed).onSelected!
            as Future<void> Function(bool);
    await _runAction(tester, () => select(true));
    expect(find.text('Set up the Tasks entity'), findsOneWidget);
    expect(find.text('Review the first app build'), findsNothing);

    final signOut = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Sign out'),
    );
    await _runAction(tester, signOut.onPressed! as Future<void> Function());
    expect(find.text('Open demo'), findsOneWidget);
    expect(find.text('reviewer@example.test'), findsNothing);
  });

  testWidgets('live mode validates empty sign-in before calling the API', (
    tester,
  ) async {
    await tester.pumpWidget(const TaskInboxApp(projectId: '42'));
    expect(find.text('Project 42'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an email.'), findsOneWidget);
    expect(find.text('Enter a password.'), findsOneWidget);
  });

  testWidgets('invalid live configuration is explained without network calls', (
    tester,
  ) async {
    await tester.pumpWidget(const TaskInboxApp(projectId: 'invalid'));
    expect(
      find.text('Use the numeric project ID for ANYTHINK_PROJECT_ID.'),
      findsOneWidget,
    );
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sign in'),
    );
    expect(button.onPressed, isNull);
  });
}

Future<void> _runAction(
  WidgetTester tester,
  Future<void> Function() action,
) async {
  // Wait for the transport's stream and deadline on the same event loop.
  await tester.runAsync(action);
  await tester.pumpAndSettle();
}
