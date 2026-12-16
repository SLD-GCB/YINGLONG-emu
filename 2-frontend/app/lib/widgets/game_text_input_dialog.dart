import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Text entry for the emulated Switch software-keyboard applet.
///
/// The actual typing is handled by Flutter's normal TextField, so Windows IME
/// and the system keyboard are used instead of an on-screen keypad.
class GameTextInputDialog extends StatefulWidget {
  const GameTextInputDialog({
    super.key,
    required this.title,
    this.description = '',
    this.initialText = '',
    this.maxLength = 64,
    this.minLength = 0,
    this.password = false,
    this.numericOnly = false,
    this.allowCancel = true,
  });

  final String title;
  final String description;
  final String initialText;
  final int maxLength;
  final int minLength;
  final bool password;
  final bool numericOnly;
  final bool allowCancel;

  static Future<String?> show(
    BuildContext context, {
    required String title,
    String description = '',
    String initialText = '',
    int maxLength = 64,
    int minLength = 0,
    bool password = false,
    bool numericOnly = false,
    bool allowCancel = true,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: allowCancel,
      builder: (_) => PopScope(
        canPop: allowCancel,
        child: GameTextInputDialog(
          title: title,
          description: description,
          initialText: initialText,
          maxLength: maxLength,
          minLength: minLength,
          password: password,
          numericOnly: numericOnly,
          allowCancel: allowCancel,
        ),
      ),
    );
  }

  @override
  State<GameTextInputDialog> createState() => _GameTextInputDialogState();
}

class _GameTextInputDialogState extends State<GameTextInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText.length > widget.maxLength && widget.maxLength > 0
        ? widget.initialText.substring(0, widget.maxLength)
        : widget.initialText,
  );

  bool get _canSubmit => _controller.text.length >= widget.minLength;

  @override
  void initState() {
    super.initState();
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title.trim().isEmpty ? '请输入文字' : widget.title.trim();
    final description = widget.description.trim();
    final maxLength = widget.maxLength > 0 ? widget.maxLength : null;
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      surfaceTintColor: Colors.transparent,
      title: Text(title, maxLines: 3, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (description.isNotEmpty) ...[
              Text(
                description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              obscureText: widget.password,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: maxLength,
              keyboardType: widget.numericOnly ? TextInputType.number : TextInputType.text,
              inputFormatters:
                  widget.numericOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                isDense: true,
                helperText: widget.minLength > 0 ? '至少输入 ${widget.minLength} 个字符' : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.allowCancel)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('确定'),
        ),
      ],
    );
  }

  void _submit() {
    if (!_canSubmit) return;
    Navigator.pop(context, _controller.text);
  }
}
