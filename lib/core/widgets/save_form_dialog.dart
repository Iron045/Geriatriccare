import 'package:flutter/material.dart';

/// Keeps the form and its controllers alive until a write actually succeeds.
class SaveFormDialog extends StatefulWidget {
  const SaveFormDialog({
    super.key,
    required this.title,
    required this.builder,
    required this.onSave,
    this.saveLabel = 'Lưu',
  });

  final String title;
  final String saveLabel;
  final Widget Function(BuildContext context, StateSetter rebuild) builder;
  final Future<bool> Function() onSave;

  @override
  State<SaveFormDialog> createState() => _SaveFormDialogState();
}

class _SaveFormDialogState extends State<SaveFormDialog> {
  bool _saving = false;
  Object? _error;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave();
      if (saved && mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IgnorePointer(
                ignoring: _saving,
                child: widget.builder(context, setState),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error.toString(),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.saveLabel),
        ),
      ],
    ),
  );
}
