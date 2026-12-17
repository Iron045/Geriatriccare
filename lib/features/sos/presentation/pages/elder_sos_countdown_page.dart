import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_error_dialog.dart';
import '../../data/services/sos_location_service.dart';
import '../../domain/entities/sos_alert.dart';
import '../providers/sos_providers.dart';

class ElderSosCountdownPage extends ConsumerStatefulWidget {
  const ElderSosCountdownPage({
    super.key,
    required this.elderId,
    this.triggerMethod = SosTriggerMethod.button,
  });

  final String elderId;
  final SosTriggerMethod triggerMethod;

  @override
  ConsumerState<ElderSosCountdownPage> createState() =>
      _ElderSosCountdownPageState();
}

class _ElderSosCountdownPageState extends ConsumerState<ElderSosCountdownPage> {
  String? alertId;
  bool sending = false;
  bool closing = false;
  bool locating = false;
  bool sentWithoutLocation = false;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    _sendAlert();
  }

  Future<void> _sendAlert() async {
    if (sending || alertId != null) return;
    setState(() {
      sending = true;
      locating = true;
      errorMessage = null;
    });
    try {
      // Bắt đầu kiểm tra/yêu cầu quyền ngay khi bấm SOS nhưng không chặn việc
      // gửi cảnh báo nếu người dùng chưa phản hồi hoặc từ chối quyền.
      final locationFuture = SosLocationService.captureCurrentPosition();
      final id = await ref
          .read(sosRepositoryProvider)
          .sendAlert(
            SosAlert(
              id: '',
              elderUserId: widget.elderId,
              triggerMethod: widget.triggerMethod,
              status: SosStatus.active,
              triggeredAt: DateTime.now(),
            ),
          )
          .timeout(const Duration(seconds: 20));
      if (mounted) setState(() => alertId = id);
      unawaited(_captureAndAttachLocation(id, locationFuture));
    } catch (error, stackTrace) {
      debugPrint('SOS send failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      final message = switch (error) {
        FirebaseException(code: 'permission-denied') =>
          'Tài khoản chưa có quyền gửi SOS. Hãy đăng nhập bằng tài khoản người cao tuổi.',
        FirebaseException(code: 'unauthenticated') =>
          'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        FirebaseException(code: 'unavailable' || 'deadline-exceeded') ||
        TimeoutException() =>
          'Chưa xác nhận được cảnh báo. Hãy kiểm tra kết nối mạng rồi thử lại.',
        _ => error.toString(),
      };
      if (mounted) setState(() => errorMessage = message);
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
          if (alertId == null) locating = false;
        });
      }
    }
  }

  Future<void> _captureAndAttachLocation(
    String id,
    Future<SosLocationResult> locationFuture,
  ) async {
    try {
      final repository = ref.read(sosRepositoryProvider);
      final result = await locationFuture;
      final position = result.position;
      if (position != null) {
        await repository.updateLocation(
          alertId: id,
          latitude: position.latitude,
          longitude: position.longitude,
          accuracy: position.accuracy,
          capturedAt: position.timestamp,
        );
      }
      if (mounted) {
        setState(() {
          locating = false;
          sentWithoutLocation = position == null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          locating = false;
          sentWithoutLocation = true;
        });
      }
    }
  }

  Future<void> _closeAlert(SosAlert? alert) async {
    if (closing) return;
    final id = alertId;
    if (id == null || (alert != null && alert.status != SosStatus.active)) {
      Navigator.pop(context);
      return;
    }
    setState(() => closing = true);
    try {
      await ref
          .read(sosRepositoryProvider)
          .cancelAlert(
            alertId: id,
            userId: widget.elderId,
            reason: 'Người cao tuổi hủy cảnh báo.',
          );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        await showAppErrorDialog(
          context,
          title: 'Không thể hủy cảnh báo SOS',
          message: error,
        );
        setState(() => closing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentAlert = alertId == null
        ? null
        : ref.watch(sosAlertProvider(alertId!)).asData?.value;
    final acknowledged = currentAlert?.status == SosStatus.acknowledged;
    final cancelled = currentAlert?.status == SosStatus.cancelled;
    final sent = alertId != null;
    final canCancel = sent && !acknowledged && !cancelled;
    return PopScope(
      canPop: !canCancel || closing,
      child: Scaffold(
        backgroundColor: acknowledged ? AppColors.success : AppColors.danger,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 700;
              final horizontalPadding = constraints.maxWidth < 360
                  ? 16.0
                  : 28.0;
              final illustrationSize = (constraints.maxWidth * .58).clamp(
                150.0,
                compact ? 205.0 : 260.0,
              );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  compact ? 12 : 28,
                  horizontalPadding,
                  20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - (compact ? 32 : 48),
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        const SizedBox(height: 18),
                        Icon(
                          cancelled
                              ? Icons.cancel_outlined
                              : acknowledged
                              ? Icons.verified_user_rounded
                              : Icons.warning_rounded,
                          color: Colors.white,
                          size: compact ? 62 : 82,
                        ),
                        Text(
                          cancelled
                              ? 'ĐÃ HỦY CẢNH BÁO'
                              : acknowledged
                              ? 'ĐÃ CÓ NGƯỜI TIẾP NHẬN'
                              : sent
                              ? 'ĐÃ GỬI CẢNH BÁO'
                              : 'ĐANG GỬI...',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 27 : 34,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          cancelled
                              ? 'Cảnh báo SOS đã được hủy.'
                              : acknowledged
                              ? 'Người thân hoặc người chăm sóc đã tiếp nhận cảnh báo.'
                              : sent
                              ? 'Cảnh báo đã được gửi đến tài khoản con cái đã liên kết.'
                              : locating
                              ? 'Đang xác định vị trí của bạn...'
                              : 'Đang chuẩn bị gửi cảnh báo.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: illustrationSize,
                          height: illustrationSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: .22),
                            border: Border.all(color: Colors.white, width: 5),
                          ),
                          child: Center(
                            child: sending
                                ? const CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 5,
                                  )
                                : Icon(
                                    acknowledged
                                        ? Icons.phone_in_talk_rounded
                                        : Icons.notifications_active_rounded,
                                    color: Colors.white,
                                    size: compact ? 72 : 96,
                                  ),
                          ),
                        ),
                        const Spacer(),
                        if (errorMessage != null) ...[
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'Không thể gửi cảnh báo: $errorMessage',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: sending ? null : _sendAlert,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('GỬI LẠI'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _callEmergency,
                            icon: const Icon(Icons.phone),
                            label: const Text('GỌI CẤP CỨU 115'),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (canCancel && sentWithoutLocation) ...[
                          const Text(
                            'Cảnh báo đã gửi nhưng không kèm vị trí. Hãy bật GPS và cấp quyền vị trí cho lần sau.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (canCancel &&
                            (currentAlert?.notificationStatus ==
                                    'no_linked_child' ||
                                currentAlert?.notificationStatus ==
                                    'no_registered_device'))
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text(
                              'Đã ghi nhận cảnh báo nhưng chưa có người chăm sóc hoặc thiết bị nhận thông báo.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: acknowledged
                                ? AppColors.success
                                : AppColors.danger,
                            minimumSize: const Size.fromHeight(68),
                          ),
                          onPressed: closing
                              ? null
                              : () => _closeAlert(currentAlert),
                          icon: closing
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  canCancel
                                      ? Icons.cancel_outlined
                                      : Icons.close_rounded,
                                ),
                          label: Text(canCancel ? 'HỦY BÁO ĐỘNG' : 'ĐÓNG'),
                        ),
                        if (canCancel) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Hủy nếu bạn bấm nhầm.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 17,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _callEmergency() async {
    final opened = await launchUrl(
      Uri(scheme: 'tel', path: '115'),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      await showAppErrorDialog(
        context,
        message: 'Không mở được trình quay số. Vui lòng gọi 115.',
      );
    }
  }
}
