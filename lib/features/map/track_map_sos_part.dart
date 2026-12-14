part of 'track_map_screen.dart';

extension _TrackMapSosPart on _TrackMapScreenState {
  /// Показывает координаты пользователя и предлагает отправить их.
  ///
  /// Если сервис локации уже работает, берём его последнюю точку. Иначе
  /// запрашиваем разрешение и ждём последнюю известную координату или первое
  /// свежее измерение.
  Future<void> _openSos() async {
    if (_sosLoading) return;

    final live = _livePosition;
    if (live != null) {
      await _showSosDialog(live);
      return;
    }

    final source = _positionSource;
    if (!source.isSupported) {
      _showMessage(AppStrings.trackMapLiveUnsupported);
      return;
    }

    _rebuild(() => _sosLoading = true);
    LivePosition? position;
    try {
      final permission = await source.ensurePermission();
      if (!mounted) return;
      if (permission != LiveLocationPermission.granted) {
        _showMessage(_livePermissionMessage(permission));
        return;
      }
      position = await source.lastKnownPosition();
      position ??= await source.positions.first.timeout(
        const Duration(seconds: 15),
      );
    } on TimeoutException {
      // Ниже покажем сообщение, что координаты получить не удалось.
    } catch (error) {
      debugPrint('uRunCalc: не удалось получить координаты для SOS: $error');
    } finally {
      if (mounted) {
        _rebuild(() => _sosLoading = false);
      }
    }

    if (!mounted) return;
    if (position == null) {
      _showMessage(AppStrings.trackMapSosNoPosition);
      return;
    }
    await _showSosDialog(position);
  }

  Future<void> _showSosDialog(LivePosition position) {
    return showDialog<void>(
      context: context,
      builder: (_) => _SosDialog(
        position: position,
        launchUri: widget.sosUriLauncher,
        shareText: widget.sosTextSharer,
      ),
    );
  }
}

Future<bool> _launchSosUri(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (error) {
    debugPrint('uRunCalc: не удалось открыть SMS: $error');
    return false;
  }
}

Future<bool> _shareSosText(String text, Rect? origin) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        title: AppStrings.trackMapSosTitle,
        subject: AppStrings.trackMapSosTitle,
        sharePositionOrigin: origin,
      ),
    );
    // Отмена меню «Поделиться» — не ошибка: координаты остаются на экране.
    return true;
  } catch (error) {
    debugPrint('uRunCalc: не удалось открыть меню отправки: $error');
    return false;
  }
}

class _SosDialog extends StatefulWidget {
  const _SosDialog({required this.position, this.launchUri, this.shareText});

  final LivePosition position;
  final SosUriLauncher? launchUri;
  final SosTextSharer? shareText;

  @override
  State<_SosDialog> createState() => _SosDialogState();
}

class _SosDialogState extends State<_SosDialog> {
  bool _busy = false;
  String? _status;
  bool _statusError = false;

  String get _message => sosMessageText(widget.position.point);

  void _setStatus(String? status, {bool error = false}) {
    setState(() {
      _status = status;
      _statusError = error;
    });
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: _message));
      if (!mounted) return;
      _setStatus(AppStrings.trackMapSosCopied);
    } catch (error) {
      debugPrint('uRunCalc: не удалось скопировать координаты: $error');
      if (!mounted) return;
      _setStatus(AppStrings.trackMapSosCopyError, error: true);
    }
  }

  Future<void> _sendSms() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    final launcher = widget.launchUri;
    final ok = launcher != null
        ? await launcher(sosSmsUri(_message))
        : await _launchSosUri(sosSmsUri(_message));
    if (!mounted) return;
    setState(() => _busy = false);
    _setStatus(ok ? null : AppStrings.trackMapSosSendError, error: !ok);
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    final sharer = widget.shareText;
    final bool ok;
    if (sharer != null) {
      ok = await sharer(_message);
    } else {
      final box = buttonContext.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      ok = await _shareSosText(_message, origin);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _setStatus(ok ? null : AppStrings.trackMapSosSendError, error: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final point = widget.position.point;
    final accuracy = widget.position.accuracyM;
    return AlertDialog(
      key: const ValueKey('track-map-sos-dialog'),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.danger,
              shape: BoxShape.circle,
            ),
            child: const Text(
              AppStrings.trackMapSos,
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              AppStrings.trackMapSosTitle,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              AppStrings.trackMapSosHint,
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                children: [
                  _SosCoordinateLine(
                    label: AppStrings.trackMapSosLatitude,
                    value: formatSosCoordinate(point.latitude),
                    valueKey: const ValueKey('track-map-sos-latitude'),
                  ),
                  const SizedBox(height: 8),
                  _SosCoordinateLine(
                    label: AppStrings.trackMapSosLongitude,
                    value: formatSosCoordinate(point.longitude),
                    valueKey: const ValueKey('track-map-sos-longitude'),
                  ),
                ],
              ),
            ),
            if (accuracy != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  AppStrings.trackMapSosAccuracy(accuracy.round()),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('track-map-sos-sms'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
              ),
              onPressed: _busy ? null : _sendSms,
              icon: const Icon(Icons.sms_outlined),
              label: const Text(AppStrings.trackMapSosSendSms),
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (buttonContext) => FilledButton.tonalIcon(
                key: const ValueKey('track-map-sos-share'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                ),
                onPressed: _busy ? null : () => _share(buttonContext),
                icon: const Icon(Icons.share_outlined),
                label: const Text(AppStrings.trackMapSosShare),
              ),
            ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              key: const ValueKey('track-map-sos-copy'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              onPressed: _busy ? null : _copy,
              icon: const Icon(Icons.copy),
              label: const Text(AppStrings.trackMapSosCopy),
            ),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _status!,
                  key: const ValueKey('track-map-sos-status'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusError ? AppColors.danger : AppColors.focus,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('track-map-sos-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStrings.close),
        ),
      ],
    );
  }
}

class _SosCoordinateLine extends StatelessWidget {
  const _SosCoordinateLine({
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.white70),
        ),
        Text(
          value,
          key: valueKey,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}
