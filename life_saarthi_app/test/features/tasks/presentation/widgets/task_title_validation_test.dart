import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/add_task_bottom_sheet.dart';

void main() {
  testWidgets(
    'correcting the required task title clears feedback without submitting',
    (tester) async {
      var writes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddTaskBottomSheet(
              onTaskAdded: (_) async {
                writes++;
              },
            ),
          ),
        ),
      );
      final button = find.text('Add Task').last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Please enter a task title'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Check receipt');
      await tester.pumpAndSettle();
      expect(find.text('Please enter a task title'), findsNothing);
      expect(writes, 0);
    },
  );
}
