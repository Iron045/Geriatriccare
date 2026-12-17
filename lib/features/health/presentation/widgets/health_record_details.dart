import 'package:flutter/material.dart';
import '../../domain/entities/health_record.dart';

Future<void> showHealthRecordDetails(
  BuildContext context,
  HealthRecord record,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Chi tiết lần đo huyết áp'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${record.systolic} / ${record.diastolic} mmHg',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text('Thời điểm đo: ${record.recordedAt.toLocal()}'),
          const SizedBox(height: 12),
          Text(
            record.status.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(record.status.message),
          if (record.contactedAt != null)
            Text('Đã liên hệ: ${record.contactedAt!.toLocal()}'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Đóng'),
      ),
    ],
  ),
);
