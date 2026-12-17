import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/core/widgets/save_form_dialog.dart';

void main() {
  testWidgets(
    'failed save retains entered data and allows retry before closing',
    (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => SaveFormDialog(
                    title: 'Hồ sơ',
                    builder: (_, rebuild) => const TextField(),
                    onSave: () async {
                      attempts++;
                      if (attempts == 1) throw StateError('Không lưu được');
                      return true;
                    },
                  ),
                ),
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Nội dung cần giữ');
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Không lưu được'), findsOneWidget);
      expect(find.text('Nội dung cần giữ'), findsOneWidget);
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.byType(SaveFormDialog), findsNothing);
    },
  );

  testWidgets('save cannot be submitted twice while write is pending', (
    tester,
  ) async {
    final pending = Completer<bool>();
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SaveFormDialog(
          title: 'Lưu',
          builder: (_, rebuild) => const Text('Nội dung'),
          onSave: () {
            attempts++;
            return pending.future;
          },
        ),
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Lưu'));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(attempts, 1);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });
}
