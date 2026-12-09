import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/app_reload.dart';
import '../../core/app_strings.dart';
import 'backup_service.dart';
import 'backup_transfer.dart';

/// Показывает диалог резервного копирования.
Future<void> showBackupDialog(
  BuildContext context, {
  Future<BackupService> Function()? openService,
  BackupTransfer? transfer,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BackupDialog(
      openService: openService ?? openBackupService,
      transfer: transfer ?? createBackupTransfer(),
    ),
  );
}

class BackupDialog extends StatefulWidget {
  const BackupDialog({
    super.key,
    required this.openService,
    required this.transfer,
  });

  final Future<BackupService> Function() openService;
  final BackupTransfer transfer;

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  bool _busy = false;
  String? _message;
  bool _error = false;

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final service = await widget.openService();
      final bytes = await service.createBackup();
      final saved = await widget.transfer.saveBackup(
        bytes,
        suggestedName: _suggestedName(),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = !saved;
        _message = saved
            ? AppStrings.backupExported
            : AppStrings.backupSaveCancelled;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _message = _messageFor(error, AppStrings.backupExportFailed);
      });
    }
  }

  Future<void> _import() async {
    final Uint8List? bytes;
    try {
      bytes = await widget.transfer.pickBackup();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _message = _messageFor(error, AppStrings.backupReadFailed);
      });
      return;
    }
    if (bytes == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.backupConfirmTitle),
        content: const Text(AppStrings.backupConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            key: const ValueKey('backup-confirm-restore'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.backupConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final service = await widget.openService();
      final result = await service.restore(bytes);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = null;
        _error = false;
      });
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text(AppStrings.backupRestoredTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.backupRestoredDetails(
                  result.preferences,
                  result.tracks,
                ),
              ),
              if (result.safetyCopyPath != null) ...[
                const SizedBox(height: 8),
                Text(AppStrings.backupSafetyCopySaved(result.safetyCopyPath!)),
              ],
              if (result.safetyCopyFailed) ...[
                const SizedBox(height: 8),
                Text(
                  AppStrings.backupSafetyCopyFailed,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              key: const ValueKey('backup-restored-done'),
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.keyDone),
            ),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppReload.instance.reload();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _message = _messageFor(error, AppStrings.backupRestoreFailed);
      });
    }
  }

  String _messageFor(Object error, String fallback) {
    if (error is BackupException) return error.message;
    debugPrint('uRunCalc: резервная копия: $error');
    return fallback;
  }

  String _suggestedName() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'uruncalc-backup-${now.year}${two(now.month)}${two(now.day)}'
        '-${two(now.hour)}${two(now.minute)}.zip';
  }

  @override
  Widget build(BuildContext context) {
    final supported = widget.transfer.isSupported;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text(AppStrings.backupTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.backupDescription),
              if (!supported) ...[
                const SizedBox(height: 12),
                Text(
                  AppStrings.backupUnsupported,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
              ],
              if (_message != null) ...[
                const SizedBox(height: 12),
                Text(
                  _message!,
                  style: TextStyle(
                    color: _error
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('backup-close'),
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text(AppStrings.close),
          ),
          if (supported) ...[
            OutlinedButton.icon(
              key: const ValueKey('backup-import'),
              onPressed: _busy ? null : _import,
              icon: const Icon(Icons.restore),
              label: const Text(AppStrings.backupImport),
            ),
            FilledButton.icon(
              key: const ValueKey('backup-export'),
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.save_alt),
              label: const Text(AppStrings.backupExport),
            ),
          ],
        ],
      ),
    );
  }
}
