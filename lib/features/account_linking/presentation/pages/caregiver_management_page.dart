import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/server_endpoint.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../core/widgets/load_error_state.dart';
import '../../../authentication/presentation/providers/auth_providers.dart';
import '../widgets/link_request_dialog.dart';

typedef _ManagementScope = ({String elderId, bool owner});

final _managementProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, _ManagementScope>(
      (ref, scope) => ref.watch(_managementApiProvider).load(scope.elderId),
    );

final _managementApiProvider = Provider((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return _ManagementApi(client, () async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    final token = await user?.getIdToken();
    if (token == null) throw StateError('Phiên đăng nhập đã hết hạn.');
    return token;
  });
});

class _ManagementApi {
  const _ManagementApi(this.client, this.getToken);

  final http.Client client;
  final Future<String> Function() getToken;

  Future<Map<String, dynamic>> load(String elderId) => send(elderId, '');

  Future<Map<String, dynamic>> send(
    String elderId,
    String path, [
    Map<String, Object>? body,
  ]) async {
    final uri = serverEndpoint(
      '/caregiver-management/${Uri.encodeComponent(elderId)}$path',
    );
    final headers = {
      'Authorization': 'Bearer ${await getToken()}',
      'Content-Type': 'application/json',
    };
    final response =
        await (body == null
                ? client.get(uri, headers: headers)
                : client.post(uri, headers: headers, body: jsonEncode(body)))
            .timeout(const Duration(seconds: 20));
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) data = decoded;
    } on FormatException {
      // Old servers and reverse proxies may return a plain text or HTML error.
    }
    if (response.statusCode != 200) {
      final message = data?['message'];
      if (message is String && message.isNotEmpty) throw StateError(message);
      throw StateError(
        response.statusCode == 404
            ? 'Máy chủ chưa hỗ trợ chức năng này. Hãy cập nhật và khởi động lại máy chủ.'
            : 'Máy chủ không thể xử lý yêu cầu (mã ${response.statusCode}).',
      );
    }
    if (data == null) {
      throw StateError('Máy chủ trả về dữ liệu không hợp lệ.');
    }
    return data;
  }
}

class CaregiverManagementPage extends ConsumerStatefulWidget {
  const CaregiverManagementPage({
    super.key,
    required this.elderId,
    this.owner = false,
  });

  final String elderId;
  final bool owner;

  @override
  ConsumerState<CaregiverManagementPage> createState() =>
      _CaregiverManagementPageState();
}

class _CaregiverManagementPageState
    extends ConsumerState<CaregiverManagementPage> {
  bool _saving = false;

  _ManagementScope get _scope => (elderId: widget.elderId, owner: widget.owner);

  Future<void> _showAddCaregiverDialog() async {
    final api = ref.read(_managementApiProvider);
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LinkRequestDialog(
        title: 'Thêm người chăm sóc',
        phoneLabel: 'Số điện thoại của Người chăm sóc',
        onSend: (phone) async {
          try {
            await api.send(widget.elderId, '/caregivers', {
              'phoneNumber': phone,
            });
          } on StateError catch (error) {
            throw ValidationException(error.message);
          } catch (_) {
            throw const NetworkException(
              'Không thể thêm Người chăm sóc. Hãy kiểm tra kết nối rồi thử lại.',
            );
          }
        },
      ),
    );
    if (saved != true || !mounted) return;
    ref.invalidate(_managementProvider(_scope));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã liên kết Người chăm sóc.')),
    );
  }

  Future<void> _save(String path, Map<String, Object> payload) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(_managementApiProvider)
          .send(widget.elderId, path, payload);
      if (mounted) ref.invalidate(_managementProvider(_scope));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message
                  : 'Không thể kết nối máy chủ. Vui lòng thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _revoke(Map<String, dynamic> member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gỡ người chăm sóc?'),
        content: Text(
          '${member['name']} sẽ mất quyền truy cập qua liên kết này. '
          'Các lịch khám chưa hoàn thành sẽ trở về Chưa phân công.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Gỡ liên kết'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final id = Uri.encodeComponent(member['id'] as String);
    await _save('/caregivers/$id/revocation', {'action': 'remove'});
  }

  String _date(
    BuildContext context,
    Object? value, {
    bool includeTime = false,
  }) {
    if (value is! int) return 'Chưa có thông tin';
    final date = DateTime.fromMillisecondsSinceEpoch(value);
    final l10n = MaterialLocalizations.of(context);
    final day = l10n.formatCompactDate(date);
    return includeTime
        ? '$day ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(date))}'
        : day;
  }

  Widget _caregiver(BuildContext context, Map<String, dynamic> member) {
    final appointments = (member['appointments'] as List)
        .cast<Map<String, dynamic>>();
    return Card(
      child: ExpansionTile(
        title: Text(member['name'] as String),
        subtitle: const Text('Đã liên kết'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ngày liên kết: ${_date(context, member['linkedAt'])}'),
          Text('Phạm vi: ${member['sharingScope']}'),
          const SizedBox(height: 8),
          const Text('Lịch khám đang phụ trách'),
          if (appointments.isEmpty) const Text('Chưa có lịch được giao.'),
          for (final appointment in appointments)
            Text(
              '${appointment['title']} · ${_date(context, appointment['scheduledAt'], includeTime: true)}',
            ),
          if (!widget.owner)
            OutlinedButton(
              onPressed: _saving ? null : () => _revoke(member),
              child: const Text('Gỡ liên kết'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(_managementProvider(_scope));
    return Scaffold(
      appBar: AppBar(title: const Text('Quản lý người chăm sóc')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => LoadErrorState(
          message: error is StateError
              ? error.message
              : 'Không thể tải danh sách.',
          onRetry: () => ref.invalidate(_managementProvider(_scope)),
        ),
        data: (data) {
          final caregivers = (data['caregivers'] as List)
              .cast<Map<String, dynamic>>();
          final revoked = (data['revoked'] as List)
              .cast<Map<String, dynamic>>();
          return RefreshIndicator(
            onRefresh: () => ref
                .refresh(_managementProvider(_scope).future)
                .then<void>((_) {}),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (_saving) const LinearProgressIndicator(),
                if (!widget.owner) ...[
                  FilledButton.icon(
                    onPressed: _saving ? null : _showAddCaregiverDialog,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Thêm người chăm sóc'),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  'Người chăm sóc đã liên kết',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (caregivers.isEmpty)
                  const Text('Chưa có người chăm sóc đã liên kết.'),
                for (final member in caregivers) _caregiver(context, member),
                if (revoked.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Liên kết đã thu hồi',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final member in revoked)
                    ListTile(
                      title: Text(member['name'] as String),
                      subtitle: Text(_date(context, member['decidedAt'])),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
