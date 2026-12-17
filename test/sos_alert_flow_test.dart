import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geriatriccare/features/sos/data/models/sos_alert_model.dart';
import 'package:geriatriccare/features/sos/domain/entities/sos_alert.dart';
import 'package:geriatriccare/features/sos/presentation/pages/child_sos_alert_page.dart';
import 'package:geriatriccare/features/sos/presentation/providers/sos_providers.dart';

void main() {
  test('legacy SOS progress never reopens an alert', () {
    for (final status in ['enRoute', 'arrived', 'resolved']) {
      expect(SosAlertModel.statusFromFirestore(status), SosStatus.acknowledged);
    }
  });

  testWidgets('acknowledged SOS has no further status actions', (tester) async {
    await tester.binding.setSurfaceSize(const Size(450, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final updates = StreamController<SosAlert?>();
    addTearDown(updates.close);
    final triggeredAt = DateTime(2026, 11, 24);
    final active = SosAlert(
      id: 'alert',
      elderUserId: 'elder',
      triggerMethod: SosTriggerMethod.button,
      status: SosStatus.active,
      triggeredAt: triggeredAt,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sosAlertProvider('alert').overrideWith((ref) => updates.stream),
        ],
        child: MaterialApp(
          home: ChildSosAlertPage(
            alert: active,
            childId: 'relative',
            elderDisplayName: 'Người cao tuổi',
          ),
        ),
      ),
    );
    expect(find.text('TIẾP NHẬN'), findsNothing);

    updates.add(active);
    await tester.pumpAndSettle();
    expect(find.text('TIẾP NHẬN'), findsOneWidget);

    updates.add(
      SosAlert(
        id: active.id,
        elderUserId: active.elderUserId,
        triggerMethod: active.triggerMethod,
        status: SosStatus.acknowledged,
        triggeredAt: triggeredAt,
        acknowledgedById: 'relative',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CẢNH BÁO ĐÃ ĐƯỢC TIẾP NHẬN'), findsOneWidget);
    expect(find.text('TIẾP NHẬN'), findsNothing);
    expect(find.text('TÔI ĐANG ĐẾN'), findsNothing);
    expect(find.text('TÔI ĐÃ ĐẾN'), findsNothing);
    expect(find.text('KẾT THÚC'), findsNothing);

    updates.add(
      SosAlert(
        id: active.id,
        elderUserId: active.elderUserId,
        triggerMethod: active.triggerMethod,
        status: SosStatus.cancelled,
        triggeredAt: triggeredAt,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CẢNH BÁO ĐÃ HỦY'), findsOneWidget);
    expect(find.text('TIẾP NHẬN'), findsNothing);
  });
}
