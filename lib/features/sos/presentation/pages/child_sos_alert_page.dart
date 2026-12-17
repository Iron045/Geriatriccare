import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_error_dialog.dart';
import '../../../../core/widgets/load_error_state.dart';
import '../../domain/entities/sos_alert.dart';
import '../providers/sos_providers.dart';

class ChildSosAlertPage extends ConsumerStatefulWidget {
  const ChildSosAlertPage({
    super.key,
    required this.alert,
    required this.childId,
    required this.elderDisplayName,
    this.elderPhone,
  });

  final SosAlert alert;
  final String childId;
  final String elderDisplayName;
  final String? elderPhone;

  @override
  ConsumerState<ChildSosAlertPage> createState() => _ChildSosAlertPageState();
}

class _ChildSosAlertPageState extends ConsumerState<ChildSosAlertPage> {
  bool _acknowledging = false;

  Future<void> _acknowledge() async {
    if (_acknowledging) return;
    setState(() => _acknowledging = true);
    try {
      await ref
          .read(sosRepositoryProvider)
          .acknowledgeAlert(alertId: widget.alert.id, childId: widget.childId);
    } catch (error) {
      if (mounted) {
        await showAppErrorDialog(
          context,
          title: 'Không thể tiếp nhận cảnh báo',
          message: error,
        );
      }
    } finally {
      if (mounted) setState(() => _acknowledging = false);
    }
  }

  Future<void> _copyPhone() async {
    final phone = widget.elderPhone?.trim();
    if (phone == null || phone.isEmpty) {
      await showAppMessageDialog(
        context,
        message: 'Người thân chưa có số điện thoại.',
        type: AppMessageType.warning,
      );
      return;
    }
    final phoneUri = Uri(scheme: 'tel', path: phone);
    if (await launchUrl(phoneUri, mode: LaunchMode.externalApplication)) return;
    if (mounted) {
      await showAppErrorDialog(
        context,
        title: 'Không thể mở trình quay số',
        message: 'Thiết bị không có ứng dụng gọi điện phù hợp.',
      );
    }
  }

  Future<void> _openLocation(SosAlert alert) async {
    final latitude = alert.latitude;
    final longitude = alert.longitude;
    if (latitude == null || longitude == null) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$latitude,$longitude',
    });
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (mounted) {
      await showAppMessageDialog(
        context,
        message: 'Đã sao chép liên kết vị trí.',
        type: AppMessageType.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final alertProvider = sosAlertProvider(widget.alert.id);
    final current = ref.watch(alertProvider);
    if (current.hasError || (current.hasValue && current.value == null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cảnh báo SOS')),
        body: LoadErrorState(
          message: 'Không thể xem cảnh báo này.',
          onRetry: () => ref.invalidate(alertProvider),
        ),
      );
    }
    final liveAlert = current.asData?.value ?? widget.alert;
    final pending = liveAlert.status == SosStatus.active;
    final canAcknowledge = current.asData != null && pending;
    final acknowledged = liveAlert.status == SosStatus.acknowledged;
    final isResponder = liveAlert.acknowledgedById == widget.childId;
    final color = pending ? AppColors.danger : AppColors.success;
    final title = switch (liveAlert.status) {
      SosStatus.active => 'CẢNH BÁO SOS',
      SosStatus.cancelled => 'CẢNH BÁO ĐÃ HỦY',
      SosStatus.acknowledged => 'CẢNH BÁO ĐÃ ĐƯỢC TIẾP NHẬN',
    };
    final description = switch (liveAlert.status) {
      SosStatus.active =>
        '${widget.elderDisplayName} đang cần được hỗ trợ khẩn cấp!',
      SosStatus.cancelled => 'Cảnh báo này đã được hủy.',
      SosStatus.acknowledged =>
        isResponder
            ? 'Bạn đã tiếp nhận cảnh báo này.'
            : 'Cảnh báo đã có người tiếp nhận.',
    };

    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: color,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 720;
              final horizontalPadding = constraints.maxWidth < 360
                  ? 14.0
                  : 24.0;
              final illustrationSize = (constraints.maxWidth * .5).clamp(
                130.0,
                compact ? 175.0 : 220.0,
              );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  compact ? 14 : 28,
                  horizontalPadding,
                  20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - (compact ? 34 : 52),
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.topRight,
                          child: IconButton.filledTonal(
                            tooltip: 'Đóng giao diện',
                            onPressed: () => Navigator.pop(context),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(
                                alpha: .18,
                              ),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                        Icon(
                          acknowledged
                              ? Icons.verified_user_rounded
                              : Icons.emergency_rounded,
                          size: compact ? 64 : 92,
                          color: Colors.white,
                        ),
                        const SizedBox(height: 18),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 28 : 38,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          description,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 19 : 23,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Center(
                          child: SizedBox.square(
                            dimension: illustrationSize,
                            child: Container(
                              padding: EdgeInsets.all(compact ? 20 : 26),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .16),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 5,
                                ),
                              ),
                              child: Icon(
                                Icons.notifications_active_rounded,
                                size: compact ? 82 : 126,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (liveAlert.latitude != null &&
                            liveAlert.longitude != null) ...[
                          FilledButton.icon(
                            onPressed: () => _openLocation(liveAlert),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(66),
                              backgroundColor: const Color(0xFFFFD54F),
                              foregroundColor: Colors.black87,
                            ),
                            icon: const Icon(Icons.location_on_rounded),
                            label: const Text('XEM VỊ TRÍ TRÊN BẢN ĐỒ'),
                          ),
                          const SizedBox(height: 14),
                        ],
                        FilledButton.icon(
                          onPressed: _copyPhone,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(66),
                            backgroundColor: Colors.white,
                            foregroundColor: color,
                          ),
                          icon: const Icon(Icons.phone_rounded),
                          label: Text(
                            widget.elderPhone?.trim().isNotEmpty == true
                                ? 'LIÊN HỆ ${widget.elderPhone}'
                                : 'LIÊN HỆ NGƯỜI THÂN',
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (canAcknowledge)
                          OutlinedButton.icon(
                            onPressed: _acknowledging ? null : _acknowledge,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(66),
                              foregroundColor: Colors.white,
                              side: const BorderSide(
                                color: Colors.white,
                                width: 3,
                              ),
                            ),
                            icon: _acknowledging
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.done_all_rounded),
                            label: const Text('TIẾP NHẬN'),
                          ),
                        const SizedBox(height: 12),
                        if (canAcknowledge)
                          const Text(
                            'Chọn Tiếp nhận nếu bạn có thể hỗ trợ.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                            ),
                          ),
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
}
