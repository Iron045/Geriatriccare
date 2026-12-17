import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/link.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/widgets/app_error_dialog.dart';
import '../../../../core/widgets/load_error_state.dart';
import '../../../../core/widgets/save_form_dialog.dart';
import '../../../account_linking/domain/entities/account_link_request.dart';
import '../../../account_linking/presentation/providers/account_link_providers.dart';
import '../../../authentication/domain/entities/app_user.dart';
import '../../../medical_records/domain/entities/medical_visit.dart';
import '../../../medical_records/domain/medical_visit_group.dart';
import '../../../medical_records/domain/repositories/medical_record_repository.dart';
import '../../../medical_records/presentation/providers/medical_record_providers.dart';
import '../../domain/entities/medical_appointment.dart';
import '../providers/appointment_providers.dart';

class FamilyCoordinationPage extends ConsumerWidget {
  const FamilyCoordinationPage({
    super.key,
    required this.user,
    required this.elderId,
  });

  final AppUser user;
  final String? elderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = elderId;
    if (id == null) {
      return const _EmptyState(
        icon: Icons.family_restroom_rounded,
        message:
            'Hãy liên kết với Người cao tuổi để quản lý lịch khám và hồ sơ khám.',
      );
    }
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (pageContext) => SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 6),
                child: TabBar(
                  tabs: [
                    Tab(icon: Icon(Icons.event_available), text: 'Lịch khám'),
                    Tab(icon: Icon(Icons.folder_shared), text: 'Hồ sơ khám'),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _AppointmentList(
                      elderId: id,
                      user: user,
                      onComplete: (appointment) =>
                          _completeAppointment(pageContext, ref, appointment),
                    ),
                    _MedicalVisitList(elderId: id, user: user),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _completeAppointment(
    BuildContext context,
    WidgetRef ref,
    MedicalAppointment appointment,
  ) async {
    final appointments = ref.read(appointmentRepositoryProvider);
    final records = ref.read(medicalRecordRepositoryProvider);
    final tabs = DefaultTabController.of(context);
    try {
      await appointments.completeAppointment(
        appointmentId: appointment.id,
        userId: user.id,
      );
    } catch (error) {
      if (context.mounted) {
        ref.invalidate(appointmentsForElderProvider(appointment.elderUserId));
        await showAppErrorDialog(context, message: error);
      }
      return;
    }
    if (!context.mounted) return;
    await _showCreateMedicalVisitDialog(
      context,
      records,
      elderId: appointment.elderUserId,
      user: user,
      initialHospital: appointment.hospitalName,
      initialDate: appointment.scheduledAt,
    );
    if (context.mounted) tabs.animateTo(1);
  }
}

class _AppointmentList extends ConsumerWidget {
  const _AppointmentList({
    required this.elderId,
    required this.user,
    required this.onComplete,
  });

  final String elderId;
  final AppUser user;
  final Future<void> Function(MedicalAppointment) onComplete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appointments = ref.watch(appointmentsForElderProvider(elderId));
    final familyLinks = ref.watch(acceptedFamilyLinksProvider(elderId));
    return appointments.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => LoadErrorState(
        message: 'Không thể tải lịch khám: $error',
        onRetry: () => ref.invalidate(appointmentsForElderProvider(elderId)),
      ),
      data: (items) => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => _createAppointment(
            context,
            ref,
            familyLinks.asData?.value ?? const <AccountLinkRequest>[],
          ),
          icon: const Icon(Icons.add),
          label: const Text('Thêm lịch'),
        ),
        body: RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(appointmentsForElderProvider(elderId)),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 96),
            children: [
              if (familyLinks.hasError)
                ListTile(
                  title: const Text('Không thể tải danh sách người đưa đi.'),
                  subtitle: const Text(
                    'Bạn có thể tự phụ trách hoặc tạo lịch chưa phân công.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Tải lại',
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        ref.invalidate(acceptedFamilyLinksProvider(elderId)),
                  ),
                ),
              if (items.isEmpty)
                const _EmptyCard(
                  icon: Icons.event_busy,
                  message: 'Chưa có lịch khám nào.',
                )
              else
                ...items.map(
                  (appointment) => _AppointmentCard(
                    key: ValueKey(appointment.id),
                    appointment: appointment,
                    user: user,
                    onComplete: onComplete,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createAppointment(
    BuildContext context,
    WidgetRef ref,
    List<AccountLinkRequest> familyLinks,
  ) async {
    final repository = ref.read(appointmentRepositoryProvider);
    final title = TextEditingController(text: 'Khám định kỳ');
    final hospital = TextEditingController();
    final department = TextEditingController();
    final note = TextEditingController();
    final userName = user.fullName.trim();
    final escorts = <String, String>{
      user.id: userName.isEmpty ? user.phoneNumber : userName,
    };
    for (final link in familyLinks) {
      final id = link.childId;
      if (link.status != LinkRequestStatus.accepted ||
          link.elderId != elderId ||
          id == null ||
          id.isEmpty) {
        continue;
      }
      final name = link.childName?.trim();
      escorts.putIfAbsent(
        id,
        () => name == null || name.isEmpty ? link.childPhone : name,
      );
    }
    String selectedEscortId = '';
    var date = DateTime.now().add(const Duration(days: 1));
    final formKey = GlobalKey<FormState>();
    final saved = await _showFormDialog(
      context,
      (_) => SaveFormDialog(
        title: 'Thêm lịch khám',
        builder: (dialogContext, rebuild) => Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Nội dung khám *'),
                validator: _required,
              ),
              TextFormField(
                controller: hospital,
                decoration: const InputDecoration(
                  labelText: 'Bệnh viện/Cơ sở khám *',
                ),
                validator: _required,
              ),
              TextFormField(
                controller: department,
                decoration: const InputDecoration(labelText: 'Khoa khám'),
              ),
              DropdownButtonFormField<String>(
                initialValue: selectedEscortId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Người đưa đi khám (có thể chọn sau)',
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Chưa có người phụ trách'),
                  ),
                  ...escorts.entries.map(
                    (escort) => DropdownMenuItem(
                      value: escort.key,
                      child: Text(
                        escort.key == user.id
                            ? 'Tôi (${escort.value})'
                            : escort.value,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) => selectedEscortId = value ?? '',
              ),
              _DatePickerTile(
                label: 'Thời gian khám *',
                value: date,
                includeTime: true,
                onTap: () async {
                  final today = DateUtils.dateOnly(DateTime.now());
                  final lastDate = DateTime(
                    today.year + 10,
                    today.month,
                    today.day,
                  );
                  final initialDate = date.isBefore(today)
                      ? today
                      : date.isAfter(lastDate)
                      ? lastDate
                      : date;
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: initialDate,
                    firstDate: today,
                    lastDate: lastDate,
                  );
                  if (picked == null || !dialogContext.mounted) return;
                  final time = await showTimePicker(
                    context: dialogContext,
                    initialTime: TimeOfDay.fromDateTime(date),
                  );
                  if (time != null && dialogContext.mounted) {
                    rebuild(
                      () => date = DateTime(
                        picked.year,
                        picked.month,
                        picked.day,
                        time.hour,
                        time.minute,
                      ),
                    );
                  }
                },
              ),
              TextFormField(
                controller: note,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú chuẩn bị',
                ),
              ),
            ],
          ),
        ),
        onSave: () async {
          if (!formKey.currentState!.validate()) return false;
          final escortName = escorts[selectedEscortId];
          await repository.createAppointment(
            MedicalAppointment(
              id: '',
              elderUserId: elderId,
              title: title.text.trim(),
              hospitalName: hospital.text.trim(),
              department: department.text.trim(),
              scheduledAt: date,
              status: escortName == null
                  ? AppointmentStatus.unassigned
                  : AppointmentStatus.accepted,
              createdById: user.id,
              note: note.text.trim(),
              assigneeId: escortName == null ? null : selectedEscortId,
              assigneeName: escortName,
            ),
          );
          return true;
        },
      ),
    );
    title.dispose();
    hospital.dispose();
    department.dispose();
    note.dispose();
    if (saved == true && context.mounted) {
      await showAppMessageDialog(
        context,
        message: 'Đã thêm lịch khám.',
        type: AppMessageType.success,
      );
    }
  }
}

class _AppointmentCard extends ConsumerStatefulWidget {
  const _AppointmentCard({
    super.key,
    required this.appointment,
    required this.user,
    required this.onComplete,
  });

  final MedicalAppointment appointment;
  final AppUser user;
  final Future<void> Function(MedicalAppointment) onComplete;

  @override
  ConsumerState<_AppointmentCard> createState() => _AppointmentCardState();
}

class _AppointmentCardState extends ConsumerState<_AppointmentCard>
    with WidgetsBindingObserver {
  bool _saving = false;
  Timer? _completionTimer;

  MedicalAppointment get appointment => widget.appointment;
  AppUser get user => widget.user;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleCompletionRefresh();
  }

  @override
  void didUpdateWidget(_AppointmentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleCompletionRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleCompletionRefresh();
      setState(() {});
    }
  }

  void _scheduleCompletionRefresh() {
    _completionTimer?.cancel();
    if (appointment.status != AppointmentStatus.accepted ||
        appointment.assigneeId != user.id) {
      return;
    }
    final remaining = appointment.scheduledAt.difference(DateTime.now());
    if (remaining > Duration.zero) {
      _completionTimer = Timer(remaining, () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _completionTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mine = appointment.assigneeId == user.id;
    final canComplete = !DateTime.now().isBefore(appointment.scheduledAt);
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _dateTime(appointment.scheduledAt),
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              appointment.title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            Text(
              [
                appointment.hospitalName,
                appointment.department,
              ].where((value) => value.isNotEmpty).join(' • '),
            ),
            if (appointment.note.isNotEmpty) Text(appointment.note),
            const SizedBox(height: 10),
            Text(
              switch (appointment.status) {
                AppointmentStatus.completed => 'Đã hoàn thành',
                AppointmentStatus.cancelled => 'Đã hủy',
                AppointmentStatus.unassigned => 'Chưa phân công',
                _ =>
                  '${mine ? 'Bạn' : appointment.assigneeName ?? 'Người được phân công'} sẽ đưa đi khám',
              },
              style: TextStyle(
                color: appointment.assigneeName == null
                    ? AppColors.danger
                    : AppColors.success,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (mine &&
                appointment.status == AppointmentStatus.accepted &&
                !canComplete) ...[
              Text(
                'Chỉ có thể hoàn thành sau ${_dateTime(appointment.scheduledAt)}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (appointment.status == AppointmentStatus.unassigned)
              FilledButton.icon(
                onPressed: _saving
                    ? null
                    : () => _runAction(
                        () => ref
                            .read(appointmentRepositoryProvider)
                            .acceptAppointment(
                              appointmentId: appointment.id,
                              userId: user.id,
                              userName: user.fullName,
                            ),
                      ),
                icon: const Icon(Icons.volunteer_activism),
                label: const Text('Tôi sẽ đưa đi'),
              )
            else if (mine && appointment.status == AppointmentStatus.accepted)
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: canComplete && !_saving
                            ? () => _runAction(
                                () => widget.onComplete(appointment),
                              )
                            : null,
                        child: const Text('Hoàn thành'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => _runAction(
                                () => ref
                                    .read(appointmentRepositoryProvider)
                                    .releaseAppointment(
                                      appointmentId: appointment.id,
                                      userId: user.id,
                                    ),
                              ),
                        child: const Text('Nhờ người khác'),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ref.invalidate(appointmentsForElderProvider(appointment.elderUserId));
        await showAppErrorDialog(context, message: error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _MedicalVisitList extends ConsumerStatefulWidget {
  const _MedicalVisitList({required this.elderId, required this.user});

  final String elderId;
  final AppUser user;

  @override
  ConsumerState<_MedicalVisitList> createState() => _MedicalVisitListState();
}

class _MedicalVisitListState extends ConsumerState<_MedicalVisitList> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elderId = widget.elderId;
    final user = widget.user;
    final isSearching = _query.isNotEmpty;
    final visits = ref.watch(medicalVisitsForElderProvider(elderId));
    return visits.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => LoadErrorState(
        message: 'Không thể tải hồ sơ khám: $error',
        onRetry: () => ref.invalidate(medicalVisitsForElderProvider(elderId)),
      ),
      data: (items) {
        final groups = groupMedicalVisitsByDiagnosis(items, query: _query);
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            children: [
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: InputDecoration(
                  labelText: 'Tìm hồ sơ khám',
                  hintText: 'Tên bệnh, lần khám, ngày hoặc bệnh viện',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: !isSearching
                      ? null
                      : IconButton(
                          tooltip: 'Xóa tìm kiếm',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
              const SizedBox(height: 16),
              if (items.isEmpty)
                const _EmptyCard(
                  icon: Icons.folder_off,
                  message: 'Chưa có hồ sơ khám bệnh.',
                )
              else if (groups.isEmpty)
                const _EmptyCard(
                  icon: Icons.search_off,
                  message: 'Không tìm thấy lần khám phù hợp.',
                )
              else
                for (final group in groups)
                  Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    child: ExpansionTile(
                      key: PageStorageKey<String>(
                        'diagnosis:$elderId:$isSearching:${group.key}',
                      ),
                      initiallyExpanded: isSearching,
                      leading: const CircleAvatar(
                        child: Icon(Icons.folder_shared_outlined),
                      ),
                      title: Text(
                        group.diagnosis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${group.visits.length} lần khám • Gần nhất: ${_date(group.visits.first.visitDate)}',
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      children: [
                        for (final visit in group.visits)
                          _VisitCard(
                            key: PageStorageKey<String>('visit:${visit.id}'),
                            visit: visit,
                            visitNumber: group.visitNumbers[visit.id]!,
                            user: user,
                            onDocumentAttached: () {
                              if (mounted) {
                                ref.invalidate(
                                  medicalVisitsForElderProvider(elderId),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> _showCreateMedicalVisitDialog(
  BuildContext context,
  MedicalRecordRepository repository, {
  required String elderId,
  required AppUser user,
  String initialHospital = '',
  DateTime? initialDate,
}) async {
  final hospital = TextEditingController(text: initialHospital);
  final diagnosis = TextEditingController();
  final conclusion = TextEditingController();
  var date = initialDate ?? DateTime.now();
  final formKey = GlobalKey<FormState>();
  final saved = await _showFormDialog(
    context,
    (_) => SaveFormDialog(
      title: 'Thêm hồ sơ khám',
      builder: (dialogContext, rebuild) => Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: hospital,
              decoration: const InputDecoration(labelText: 'Bệnh viện *'),
              validator: _required,
            ),
            TextFormField(
              controller: diagnosis,
              decoration: const InputDecoration(labelText: 'Chẩn đoán *'),
              validator: _required,
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.numbers),
              title: Text('Lần khám'),
              subtitle: Text('Tự đánh số theo chẩn đoán khi lưu hồ sơ.'),
            ),
            TextFormField(
              controller: conclusion,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Kết luận/Ghi chú'),
            ),
            _DatePickerTile(
              label: 'Ngày khám *',
              value: date,
              onTap: () async {
                final picked = await showDatePicker(
                  context: dialogContext,
                  initialDate: date.isAfter(DateTime.now())
                      ? DateTime.now()
                      : date,
                  firstDate: DateTime(1900),
                  lastDate: DateTime.now(),
                );
                if (picked != null && dialogContext.mounted) {
                  rebuild(() => date = picked);
                }
              },
            ),
          ],
        ),
      ),
      onSave: () async {
        if (!formKey.currentState!.validate()) return false;
        await repository.createVisit(
          MedicalVisit(
            id: '',
            elderUserId: elderId,
            visitDate: date,
            hospitalName: hospital.text.trim(),
            diagnosis: diagnosis.text.trim(),
            conclusion: conclusion.text.trim(),
            createdById: user.id,
          ),
        );
        return true;
      },
    ),
  );
  hospital.dispose();
  diagnosis.dispose();
  conclusion.dispose();
  if (saved == true && context.mounted) {
    await showAppMessageDialog(
      context,
      message: 'Đã thêm hồ sơ khám. Mở hồ sơ để thêm ảnh hoặc PDF.',
      type: AppMessageType.success,
    );
  }
}

Future<bool?> _showFormDialog(
  BuildContext context,
  WidgetBuilder builder,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<bool>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierDismissible: false,
    builder: builder,
  );
  final saved = await navigator.push(route);
  await route.completed;
  return saved;
}

class _VisitCard extends ConsumerWidget {
  const _VisitCard({
    super.key,
    required this.visit,
    required this.visitNumber,
    required this.user,
    required this.onDocumentAttached,
  });

  final MedicalVisit visit;
  final int visitNumber;
  final AppUser user;
  final VoidCallback onDocumentAttached;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: ExpansionTile(
      leading: const Icon(Icons.event_note_outlined),
      title: Text(
        'Lần khám $visitNumber · ${_date(visit.visitDate)}',
        style: const TextStyle(fontWeight: FontWeight.w900),
      ),
      subtitle: Text(visit.hospitalName),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (visit.conclusion.isNotEmpty) Text(visit.conclusion),
        const SizedBox(height: 10),
        Text('${visit.documents.length} tài liệu đính kèm'),
        ...visit.documents.map(
          (item) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              item.contentType.startsWith('image/')
                  ? Icons.image_outlined
                  : Icons.picture_as_pdf_outlined,
            ),
            title: Text(item.fileName),
            subtitle: Text(
              item.contentType.startsWith('image/')
                  ? 'Chạm để xem ảnh'
                  : 'Chạm để xem PDF',
            ),
            trailing: const Icon(Icons.visibility_outlined),
            onTap: () => _showDocument(context, ref, item),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => _selectSource(context, ref),
          icon: const Icon(Icons.upload_file),
          label: const Text('Thêm ảnh hoặc PDF'),
        ),
      ],
    ),
  );

  Future<void> _showDocument(
    BuildContext context,
    WidgetRef ref,
    MedicalDocument document,
  ) async {
    if (document.contentType == 'application/pdf') {
      try {
        final uri = await ref
            .read(medicalRecordRepositoryProvider)
            .createDocumentOpenUrl(visitId: visit.id, documentId: document.id);
        if (!context.mounted) return;
        if (kIsWeb) {
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(document.fileName),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Đóng'),
                ),
                Link(
                  uri: uri,
                  target: LinkTarget.blank,
                  builder: (_, followLink) => FilledButton(
                    onPressed: followLink,
                    child: const Text('Mở PDF'),
                  ),
                ),
              ],
            ),
          );
          return;
        }
        final opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!opened) throw StateError('Thiết bị không có ứng dụng mở PDF.');
      } catch (error) {
        if (context.mounted) {
          await showAppErrorDialog(
            context,
            title: 'Không thể mở PDF',
            message: error,
          );
        }
      }
      return;
    }
    final future = ref
        .read(medicalRecordRepositoryProvider)
        .readDocument(visitId: visit.id, documentId: document.id);
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700, maxHeight: 650),
          child: FutureBuilder<Uint8List>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox(
                  width: 280,
                  height: 220,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return SizedBox(
                  width: 300,
                  child: Text(
                    'Không thể hiển thị ảnh: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                );
              }
              return InteractiveViewer(
                minScale: 0.5,
                maxScale: 5,
                child: Image.memory(snapshot.requireData, fit: BoxFit.contain),
              );
            },
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _selectSource(BuildContext context, WidgetRef ref) async {
    try {
      final repository = ref.read(medicalRecordRepositoryProvider);
      final document = await _pickMedicalDocument(context);
      if (document == null || !context.mounted) return;
      await repository.attachDocument(
        elderId: visit.elderUserId,
        visitId: visit.id,
        fileName: document.fileName,
        contentType: document.contentType,
        bytes: document.bytes,
        uploadedById: user.id,
      );
      onDocumentAttached();
      if (context.mounted) {
        await showAppMessageDialog(
          context,
          message: 'Đã thêm tệp ${document.fileName}.',
          type: AppMessageType.success,
        );
      }
    } catch (error) {
      if (context.mounted) {
        await showAppErrorDialog(
          context,
          title: 'Không thể tải tệp',
          message: error,
        );
      }
    }
  }
}

class _PendingMedicalDocument {
  const _PendingMedicalDocument({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
}

Future<_PendingMedicalDocument?> _pickMedicalDocument(
  BuildContext context,
) async {
  final source = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.camera_alt),
            title: const Text('Chụp ảnh'),
            onTap: () => Navigator.pop(context, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Chọn ảnh'),
            onTap: () => Navigator.pop(context, 'gallery'),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf),
            title: const Text('Chọn PDF'),
            onTap: () => Navigator.pop(context, 'file'),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return null;

  if (source == 'file') {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return _PendingMedicalDocument(
      fileName: file.name,
      contentType: 'application/pdf',
      bytes: bytes,
    );
  }

  final image = await ImagePicker().pickImage(
    source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
    imageQuality: 85,
  );
  if (image == null) return null;
  final fileName = image.name;
  return _PendingMedicalDocument(
    fileName: fileName,
    contentType: fileName.toLowerCase().endsWith('.png')
        ? 'image/png'
        : 'image/jpeg',
    bytes: await image.readAsBytes(),
  );
}

class _DatePickerTile extends StatelessWidget {
  const _DatePickerTile({
    required this.label,
    required this.value,
    required this.onTap,
    this.includeTime = false,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final bool includeTime;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(12),
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: const Icon(Icons.calendar_month_outlined),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        value == null
            ? 'Chưa chọn'
            : includeTime
            ? _dateTime(value!)
            : _date(value!),
      ),
      trailing: const Icon(Icons.edit_calendar_outlined),
      onTap: onTap,
    ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.message});
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Icon(icon, size: 54, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message});
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 70, color: AppColors.textMuted),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'Không được để trống' : null;

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

String _dateTime(DateTime value) =>
    '${_date(value)} • ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
