import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import 'cache_storage.dart';

/// Показывает диалог «Кэш и память».
Future<void> showCacheDialog(
  BuildContext context, {
  Future<CacheStorage> Function()? openStorage,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => CacheDialog(openStorage: openStorage ?? openCacheStorage),
  );
}

class CacheDialog extends StatefulWidget {
  const CacheDialog({super.key, required this.openStorage});

  final Future<CacheStorage> Function() openStorage;

  @override
  State<CacheDialog> createState() => _CacheDialogState();
}

class _CacheDialogState extends State<CacheDialog> {
  CacheStorage? _storage;
  CacheUsage? _usage;
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final storage = _storage ?? await widget.openStorage();
      final usage = await storage.readUsage();
      if (!mounted) return;
      setState(() {
        _storage = storage;
        _usage = usage;
      });
    } catch (error) {
      debugPrint('uRunCalc: кэш не прочитан: $error');
      if (!mounted) return;
      setState(() {
        _error = true;
        _message = AppStrings.cacheClearFailed;
      });
    }
  }

  Future<void> _clear({required bool map}) async {
    final storage = _storage;
    if (storage == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final freed = map
          ? await storage.clearMapTiles()
          : await storage.clearEnvironment();
      final usage = await storage.readUsage();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _usage = usage;
        _message = AppStrings.cacheFreed(formatCacheBytes(freed));
        _error = false;
      });
    } catch (error) {
      debugPrint('uRunCalc: кэш не очищен: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = true;
        _message = AppStrings.cacheClearFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    final supported = _storage?.isSupported != false;
    return AlertDialog(
      title: const Text(AppStrings.cacheTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.cacheDescription),
              if (!supported) ...[
                const SizedBox(height: 12),
                Text(
                  AppStrings.cacheUnsupported,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ] else if (usage == null) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
              ] else ...[
                const SizedBox(height: 16),
                _CacheSection(
                  key: const ValueKey('cache-map-section'),
                  title: AppStrings.cacheMapTitle,
                  size: formatCacheBytes(usage.mapBytes),
                  limit: AppStrings.cacheLimit(
                    formatCacheBytes(usage.mapLimitBytes),
                  ),
                  files: usage.mapFiles,
                  hint: AppStrings.cacheMapKeepsRegion,
                  clearKey: 'cache-clear-map',
                  onClear: _busy ? null : () => _clear(map: true),
                ),
                const SizedBox(height: 12),
                _CacheSection(
                  key: const ValueKey('cache-environment-section'),
                  title: AppStrings.cacheEnvironmentTitle,
                  size: formatCacheBytes(usage.environmentBytes),
                  files: usage.environmentFiles,
                  clearKey: 'cache-clear-environment',
                  onClear: _busy ? null : () => _clear(map: false),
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
      ),
      actions: [
        TextButton(
          key: const ValueKey('cache-close'),
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text(AppStrings.close),
        ),
      ],
    );
  }
}

class _CacheSection extends StatelessWidget {
  const _CacheSection({
    super.key,
    required this.title,
    required this.size,
    required this.files,
    required this.clearKey,
    required this.onClear,
    this.limit,
    this.hint,
  });

  final String title;
  final String size;
  final int files;
  final String? limit;
  final String? hint;
  final String clearKey;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = [
      limit == null ? size : '$size ${limit!}',
      AppStrings.cacheFiles(files),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  Text(details, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            OutlinedButton(
              key: ValueKey(clearKey),
              onPressed: onClear,
              child: const Text(AppStrings.cacheClear),
            ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint!, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
