import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/medication_notification_service.dart';
import '../providers/medication_providers.dart';

class MedicationNotificationSync extends ConsumerStatefulWidget {
  const MedicationNotificationSync({
    super.key,
    this.elderId,
    required this.child,
  });

  final String? elderId;
  final Widget child;

  @override
  ConsumerState<MedicationNotificationSync> createState() =>
      _MedicationNotificationSyncState();
}

class _MedicationNotificationSyncState
    extends ConsumerState<MedicationNotificationSync>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void didUpdateWidget(MedicationNotificationSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.elderId != widget.elderId) _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  void _sync() {
    final elderId = widget.elderId;
    final service = MedicationNotificationService.instance;
    if (elderId == null) {
      unawaited(_reportFailure(service.clearSchedules()));
      return;
    }
    final schedules = ref.read(medicationSchedulesForElderProvider(elderId));
    final current = schedules.asData?.value;
    if (current != null) {
      final intakes = ref.read(todayMedicationIntakesProvider).value;
      unawaited(
        _reportFailure(
          service.syncSchedules(elderId, current, todayIntakes: intakes ?? []),
        ),
      );
    }
  }

  Future<void> _reportFailure(Future<void> operation) async {
    try {
      await operation;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final elderId = widget.elderId;
    if (elderId != null) {
      ref.listen(medicationSchedulesForElderProvider(elderId), (_, next) {
        if (next.hasValue) _sync();
      });
      ref.listen(todayMedicationIntakesProvider, (_, next) {
        if (next.hasValue) _sync();
      });
    }
    return widget.child;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
