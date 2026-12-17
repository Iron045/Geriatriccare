import 'package:flutter/material.dart';

import '../../../../core/widgets/save_form_dialog.dart';

class LinkRequestDialog extends StatefulWidget {
  const LinkRequestDialog({
    super.key,
    required this.onSend,
    this.title = 'Liên kết với Người cao tuổi',
    this.phoneLabel = 'Số điện thoại của Người cao tuổi',
  });

  final String title;
  final String phoneLabel;

  final Future<void> Function(String phone) onSend;

  @override
  State<LinkRequestDialog> createState() => _LinkRequestDialogState();
}

class _LinkRequestDialogState extends State<LinkRequestDialog> {
  final _phoneController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SaveFormDialog(
    title: widget.title,
    saveLabel: 'Gửi yêu cầu',
    builder: (_, _) => Form(
      key: _formKey,
      child: TextFormField(
        controller: _phoneController,
        autofocus: true,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(
          labelText: widget.phoneLabel,
          hintText: 'Ví dụ: 0912345678',
          prefixIcon: Icon(Icons.phone_rounded),
          border: OutlineInputBorder(),
        ),
        validator: (value) {
          final compact = value?.replaceAll(RegExp(r'\s'), '') ?? '';
          return RegExp(r'^0\d{9}$').hasMatch(compact)
              ? null
              : 'Số điện thoại phải đủ 10 số và bắt đầu bằng 0';
        },
      ),
    ),
    onSave: () async {
      if (!_formKey.currentState!.validate()) return false;
      await widget.onSend(_phoneController.text.trim());
      return true;
    },
  );
}
