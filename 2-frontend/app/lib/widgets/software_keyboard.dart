import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 软键盘（对应 ruzu 的 software_keyboard applet 前端部分）。
///
/// 支持字母/数字/符号三页、Shift、退格、空格、回车；返回输入文本。
class SoftwareKeyboard extends StatefulWidget {
  const SoftwareKeyboard({
    super.key,
    this.title = '软键盘',
    this.initialText = '',
    this.maxLength = 64,
    this.numericOnly = false,
  });

  final String title;
  final String initialText;
  final int maxLength;
  final bool numericOnly;

  static Future<String?> show(BuildContext context, {String title = '软键盘', String initialText = ''}) {
    return showDialog<String>(
      context: context,
      builder: (_) => Dialog(
        child: SizedBox(width: 640, height: 380, child: SoftwareKeyboard(title: title, initialText: initialText)),
      ),
    );
  }

  @override
  State<SoftwareKeyboard> createState() => _SoftwareKeyboardState();
}

class _SoftwareKeyboardState extends State<SoftwareKeyboard> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialText);
  bool _shift = false;
  bool _symbols = false;

  static const _rows = [
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
  ];

  static const _symbolRows = [
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['-', '_', '=', '+', '[', ']', '{', '}', ';', ':'],
    ['\'', '"', ',', '.', '/', '?', '\\', '|', '<', '>'],
  ];

  @override
  Widget build(BuildContext context) {
    final rows = widget.numericOnly ? _symbolRows : (_symbols ? _symbolRows : _rows);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium)),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          TextField(
            controller: _controller,
            maxLength: widget.maxLength,
            readOnly: true,
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Column(
              children: [
                for (final row in rows)
                  Expanded(
                    child: Row(
                      children: [
                        for (final key in row)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  backgroundColor: AppTheme.surfaceAlt,
                                  foregroundColor: AppTheme.textPrimary,
                                ),
                                onPressed: () => _type(key),
                                child: Text(_shift ? key.toUpperCase() : key),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: _shift ? AppTheme.accent : AppTheme.surfaceAlt,
                              foregroundColor: _shift
                                  ? const Color(0xFF04212C)
                                  : AppTheme.textPrimary,
                            ),
                            onPressed: () => setState(() => _shift = !_shift),
                            child: const Text('⇧'),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.surfaceAlt,
                              foregroundColor: AppTheme.textPrimary,
                            ),
                            onPressed: () => setState(() => _symbols = !_symbols),
                            child: Text(widget.numericOnly ? '123' : (_symbols ? 'ABC' : '符号')),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.surfaceAlt,
                              foregroundColor: AppTheme.textPrimary,
                            ),
                            onPressed: _typeSpace,
                            child: const Text('空格'),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.surfaceAlt,
                              foregroundColor: AppTheme.textPrimary,
                            ),
                            onPressed: _backspace,
                            child: const Icon(Icons.backspace_outlined, size: 18),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: FilledButton(
                            onPressed: () => Navigator.pop(context, _controller.text),
                            child: const Icon(Icons.check, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _type(String key) {
    if (_controller.text.length >= widget.maxLength) return;
    setState(() {
      _controller.text += _shift ? key.toUpperCase() : key;
      _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    });
  }

  void _typeSpace() {
    if (_controller.text.length >= widget.maxLength) return;
    setState(() {
      _controller.text += ' ';
      _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    });
  }

  void _backspace() {
    if (_controller.text.isEmpty) return;
    setState(() {
      _controller.text = _controller.text.substring(0, _controller.text.length - 1);
      _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    });
  }
}
