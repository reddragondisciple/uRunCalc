import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_reload.dart';
import '../core/app_strings.dart';

/// Экран вместо серого прямоугольника при ошибке построения виджета.
///
/// Держим минимум зависимостей: этот виджет может появиться даже там, где
/// `MaterialApp`, `Directionality` и тема ещё не построены.
class AppErrorView extends StatefulWidget {
  const AppErrorView({super.key, required this.details});

  final FlutterErrorDetails details;

  @override
  State<AppErrorView> createState() => _AppErrorViewState();
}

class _AppErrorViewState extends State<AppErrorView> {
  bool _copied = false;

  String get _errorText {
    final buffer = StringBuffer()..write(widget.details.exceptionAsString());
    final stack = widget.details.stack;
    if (stack != null) {
      buffer
        ..writeln()
        ..write(stack);
    }
    return buffer.toString();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _errorText));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData.dark(),
      child: Material(
        color: const Color(0xFF101214),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      AppStrings.errorViewTitle,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      AppStrings.errorViewBody,
                      style: TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                    if (kDebugMode) ...[
                      const SizedBox(height: 16),
                      SelectableText(
                        _errorText,
                        style: const TextStyle(
                          color: Color(0xFFEF9A9A),
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('error-restart'),
                          onPressed: AppReload.instance.reload,
                          icon: const Icon(Icons.refresh),
                          label: const Text(AppStrings.errorViewRestart),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('error-copy'),
                          onPressed: _copy,
                          icon: const Icon(Icons.copy_outlined),
                          label: const Text(AppStrings.errorViewCopy),
                        ),
                      ],
                    ),
                    if (_copied) ...[
                      const SizedBox(height: 8),
                      const Text(
                        AppStrings.errorViewCopied,
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
