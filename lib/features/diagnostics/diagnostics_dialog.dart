import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import 'diagnostics_report.dart';

typedef DiagnosticsReportBuilder = Future<String> Function();
typedef DiagnosticsLauncher = Future<bool> Function(Uri uri);

/// Показывает журнал и даёт скопировать отчёт или открыть GitHub issue.
Future<void> showDiagnosticsDialog(
  BuildContext context, {
  DiagnosticsReportBuilder? buildReport,
  DiagnosticsLauncher? launch,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => DiagnosticsDialog(
      buildReport: buildReport ?? DiagnosticsReport.build,
      launch: launch ?? _launchExternal,
    ),
  );
}

Future<bool> _launchExternal(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class DiagnosticsDialog extends StatefulWidget {
  const DiagnosticsDialog({
    super.key,
    required this.buildReport,
    required this.launch,
  });

  final DiagnosticsReportBuilder buildReport;
  final DiagnosticsLauncher launch;

  @override
  State<DiagnosticsDialog> createState() => _DiagnosticsDialogState();
}

class _DiagnosticsDialogState extends State<DiagnosticsDialog> {
  String? _report;
  Object? _error;
  String? _status;
  bool _statusError = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final report = await widget.buildReport();
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _copy() async {
    final report = _report;
    if (report == null) return;
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: report));
    } catch (_) {
      copied = false;
    }
    if (!mounted) return;
    setState(() {
      _status = copied
          ? AppStrings.diagnosticsCopied
          : AppStrings.diagnosticsCopyFailed;
      _statusError = !copied;
    });
  }

  Future<void> _openIssue() async {
    final report = _report;
    if (report == null) return;
    var opened = false;
    try {
      opened = await widget.launch(DiagnosticsReport.issueUri(report));
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    setState(() {
      _statusError = !opened;
      _status = opened ? null : AppStrings.diagnosticsOpenFailed;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStrings.diagnosticsTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SizedBox(
          height: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                AppStrings.diagnosticsHint,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              Expanded(child: _buildBody(context)),
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(
                  _status!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusError
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('diagnostics-close'),
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.close),
        ),
        OutlinedButton.icon(
          key: const ValueKey('diagnostics-copy'),
          onPressed: _report == null ? null : _copy,
          icon: const Icon(Icons.copy_outlined),
          label: const Text(AppStrings.diagnosticsCopy),
        ),
        FilledButton.icon(
          key: const ValueKey('diagnostics-issue'),
          onPressed: _report == null ? null : _openIssue,
          icon: const Icon(Icons.bug_report_outlined),
          label: const Text(AppStrings.diagnosticsOpenIssue),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(AppStrings.diagnosticsBuildFailed));
    }
    final report = _report;
    if (report == null || report.isEmpty) {
      return const Center(child: Text(AppStrings.diagnosticsEmpty));
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          report,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
    );
  }
}
