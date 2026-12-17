import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_error_dialog.dart';
import '../../../../core/widgets/load_error_state.dart';
import '../../../authentication/domain/entities/app_user.dart';
import '../../../authentication/presentation/providers/auth_providers.dart';
import '../../domain/entities/account_link_request.dart';
import '../providers/account_link_providers.dart';
import '../widgets/emergency_phone_card.dart';
import '../widgets/link_request_dialog.dart';
import 'caregiver_management_page.dart';

class ChildAccountLinkingPage extends ConsumerWidget {
  const ChildAccountLinkingPage({super.key, required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(childAccountLinksProvider(user.phoneNumber));
    return SafeArea(
      child: links.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => LoadErrorState(
          message: 'Không thể tải yêu cầu liên kết:\n$error',
          onRetry: () =>
              ref.invalidate(childAccountLinksProvider(user.phoneNumber)),
        ),
        data: (items) => _ChildLinksContent(user: user, links: items),
      ),
    );
  }
}

class _ChildLinksContent extends ConsumerWidget {
  const _ChildLinksContent({required this.user, required this.links});
  final AppUser user;
  final List<AccountLinkRequest> links;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = links
        .where((link) => link.status == LinkRequestStatus.pending)
        .toList();
    final accepted = links
        .where(
          (link) =>
              link.status == LinkRequestStatus.accepted &&
              link.childId == user.id,
        )
        .toList();
    return RefreshIndicator(
      onRefresh: () async =>
          ref.invalidate(childAccountLinksProvider(user.phoneNumber)),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Liên kết với Người cao tuổi',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 8),
          Text(
            user.role == UserRole.child
                ? 'Liên kết với Người cao tuổi để theo dõi và thêm người chăm sóc.'
                : 'Liên kết sẽ xuất hiện ở đây khi Người thân thêm số điện thoại của bạn.',
            style: const TextStyle(fontSize: 18, color: AppColors.textMuted),
          ),
          const SizedBox(height: 18),
          const EmergencyPhoneCard(),
          const SizedBox(height: 22),
          if (user.role == UserRole.child)
            OutlinedButton.icon(
              onPressed: () => _showLinkDialog(context, ref),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(64),
                side: const BorderSide(color: AppColors.primary, width: 2),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text(
                'Gửi yêu cầu liên kết',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
            ),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 26),
            const Text(
              'Yêu cầu đang chờ',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            ...pending.map(
              (link) => _OutgoingRequestCard(
                key: ValueKey(link.id),
                link: link,
                isCaregiver: user.role == UserRole.caregiver,
              ),
            ),
          ],
          const SizedBox(height: 28),
          const Text(
            'Đã liên kết',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          if (accepted.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Chưa có tài khoản người cao tuổi nào được liên kết.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, color: AppColors.textMuted),
                ),
              ),
            )
          else
            for (final link in accepted) ...[
              _ElderLinkCard(link: link),
              if (user.role == UserRole.child) ...[
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          CaregiverManagementPage(elderId: link.elderId),
                    ),
                  ),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  label: Text('Quản lý người chăm sóc · ${link.elderName}'),
                ),
              ],
            ],
          for (final link in links.where(
            (link) =>
                link.status == LinkRequestStatus.revoked ||
                link.status == LinkRequestStatus.rejected,
          ))
            ListTile(
              title: Text(link.elderName),
              subtitle: Text(
                link.status == LinkRequestStatus.revoked
                    ? 'Liên kết đã được thu hồi'
                    : 'Yêu cầu đã bị từ chối',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showLinkDialog(BuildContext context, WidgetRef ref) async {
    final repository = ref.read(accountLinkRepositoryProvider);
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LinkRequestDialog(
        onSend: (phone) => repository.createRequest(
          AccountLinkRequest(
            id: '',
            elderId: '',
            elderName: '',
            elderPhone: _normalizePhone(phone),
            childPhone: user.phoneNumber,
            childId: user.id,
            childName: user.fullName,
            relationship: 'Người thân',
            status: LinkRequestStatus.pending,
            createdAt: DateTime.now(),
          ),
        ),
      ),
    );
    if (saved == true && context.mounted) {
      await showAppMessageDialog(
        context,
        message: 'Đã gửi yêu cầu. Vui lòng chờ Người cao tuổi phản hồi.',
        type: AppMessageType.success,
      );
    }
  }
}

class _OutgoingRequestCard extends ConsumerStatefulWidget {
  const _OutgoingRequestCard({
    super.key,
    required this.link,
    required this.isCaregiver,
  });
  final bool isCaregiver;
  final AccountLinkRequest link;

  @override
  ConsumerState<_OutgoingRequestCard> createState() =>
      _OutgoingRequestCardState();
}

class _OutgoingRequestCardState extends ConsumerState<_OutgoingRequestCard> {
  bool _saving = false;

  bool get _isInvitation =>
      widget.isCaregiver && widget.link.invitedById != null;

  Future<void> _cancel() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(accountLinkRepositoryProvider)
          .cancelRequest(widget.link.id);
    } catch (error) {
      if (mounted) {
        await showAppErrorDialog(
          context,
          title: 'Không thể cập nhật yêu cầu',
          message: error is StateError ? error.message : error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(18),
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE4F5EA),
          child: Icon(Icons.elderly_rounded, color: AppColors.success),
        ),
        title: Text(
          link.elderName.isEmpty ? link.elderPhone : link.elderName,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        subtitle: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isInvitation
                  ? 'Đang chờ Người thân hoàn tất liên kết.'
                  : 'Đang chờ Người cao tuổi xác nhận • ${link.elderPhone}',
            ),
            if (_saving) const LinearProgressIndicator(),
          ],
        ),
        trailing: _isInvitation
            ? null
            : IconButton(
                tooltip: widget.isCaregiver ? 'Từ chối yêu cầu' : 'Hủy yêu cầu',
                onPressed: _saving ? null : _cancel,
                icon: const Icon(Icons.close_rounded, color: AppColors.danger),
              ),
      ),
    );
  }
}

class _ElderLinkCard extends ConsumerWidget {
  const _ElderLinkCard({required this.link});
  final AccountLinkRequest link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider(link.elderId));
    final gender =
        profile.asData?.value?.gender ?? userGenderFromName(link.elderGender);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(18),
        leading: const CircleAvatar(
          radius: 32,
          backgroundColor: Color(0xFFE4F5EA),
          child: Icon(Icons.elderly, size: 40, color: AppColors.success),
        ),
        title: Text(
          link.elderName,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        subtitle: Text('${gender.parentRelationship} • ${link.elderPhone}'),
        trailing: const Icon(Icons.check_circle, color: AppColors.success),
      ),
    );
  }
}

String _normalizePhone(String value) {
  final compact = value.replaceAll(RegExp(r'[^\d+]'), '');
  if (compact.startsWith('0')) return '+84${compact.substring(1)}';
  return compact.startsWith('+') ? compact : '+84$compact';
}
