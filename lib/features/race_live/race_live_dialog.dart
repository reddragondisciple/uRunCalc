/// Диалог ввода онлайн-результатов.
///
/// Содержит только ссылку/ID события, номер участника и номера друзей.
/// После успешного получения результатов открывается полноэкранная таблица
/// [RaceLiveScreen]; при ошибке диалог остаётся с текстом ошибки.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'myrace_client.dart';
import 'otime_client.dart';
import 'race_live_analysis.dart';
import 'race_live_controller.dart';
import 'race_live_models.dart';
import 'race_live_screen.dart';
import 'race_live_store.dart';
import 'race_result_client.dart';

Future<void> showRaceLiveDialog(
  BuildContext context, {
  required String eventName,
  required String distanceName,
  double? finishDistanceKm,
  RaceLivePlanReference? planReference,
  RaceResultClient? client,
  MyRaceClient? myRaceClient,
  OtimeClient? otimeClient,
  RaceLiveStore? store,
  DateTime Function()? now,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => RaceLiveDialog(
      eventName: eventName,
      distanceName: distanceName,
      finishDistanceKm: finishDistanceKm,
      planReference: planReference,
      client: client,
      myRaceClient: myRaceClient,
      otimeClient: otimeClient,
      store: store,
      now: now,
    ),
  );
}

class RaceLiveDialog extends StatefulWidget {
  const RaceLiveDialog({
    super.key,
    required this.eventName,
    required this.distanceName,
    this.finishDistanceKm,
    this.planReference,
    this.client,
    this.myRaceClient,
    this.otimeClient,
    this.store,
    this.now,
  });

  final String eventName;
  final String distanceName;
  final double? finishDistanceKm;
  final RaceLivePlanReference? planReference;
  final RaceResultClient? client;
  final MyRaceClient? myRaceClient;
  final OtimeClient? otimeClient;
  final RaceLiveStore? store;
  final DateTime Function()? now;

  @override
  State<RaceLiveDialog> createState() => _RaceLiveDialogState();
}

class _RaceLiveDialogState extends State<RaceLiveDialog>
    with WidgetsBindingObserver {
  late final RaceLiveController _controller;
  final TextEditingController _eventController = TextEditingController();
  final TextEditingController _bibController = TextEditingController();
  final TextEditingController _friendsController = TextEditingController();
  bool _editingLink = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = RaceLiveController(
      eventName: widget.eventName,
      distanceName: widget.distanceName,
      finishDistanceKm: widget.finishDistanceKm,
      client: widget.client,
      myRaceClient: widget.myRaceClient,
      otimeClient: widget.otimeClient,
      store: widget.store,
      now: widget.now,
    )..addListener(_onChanged);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _controller.initialize();
    if (!mounted) return;
    if (_bibController.text.isEmpty) {
      _bibController.text = _controller.bib;
    }
    if (_friendsController.text.isEmpty && _controller.friends.isNotEmpty) {
      _friendsController.text = _controller.friends.join(', ');
    }
    setState(() {
      _editingLink = _controller.link == null;
    });
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.resume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _controller.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onChanged);
    _eventController.dispose();
    _bibController.dispose();
    _friendsController.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final result = await _controller.connect(_eventController.text);
    if (!mounted) return;
    if (result == RaceLiveConnectOutcome.linked) {
      setState(() => _editingLink = false);
    }
  }

  Future<void> _refresh() async {
    _controller.updateBib(_bibController.text);
    await _controller.refresh();
    if (!mounted) return;
    if (_controller.error != null || _controller.board == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RaceLiveScreen(
          controller: _controller,
          eventName: widget.eventName,
          distanceName: widget.distanceName,
          planReference: widget.planReference,
        ),
      ),
    );
  }

  void _removeFriend(String bib) {
    _controller.removeFriend(bib);
    final text = _controller.friends.join(', ');
    _friendsController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          AppStrings.raceLiveTitle,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.eventName} · ${widget.distanceName}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('race-live-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: AppStrings.raceLiveClose,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _buildContent(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context) {
    if (!_controller.initialized) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_controller.needsContestChoice) {
      return _buildContestChoice();
    }
    return [
      ..._buildLinkControls(),
      const SizedBox(height: 10),
      TextField(
        key: const ValueKey('race-live-bib-input'),
        controller: _bibController,
        onChanged: _controller.updateBib,
        onSubmitted: (_) => _refresh(),
        decoration: const InputDecoration(
          labelText: AppStrings.raceLiveBibField,
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        key: const ValueKey('race-live-friends-input'),
        controller: _friendsController,
        onChanged: _controller.updateFriendsFromText,
        decoration: const InputDecoration(
          labelText: AppStrings.raceLiveFriendsField,
          hintText: AppStrings.raceLiveFriendsHint,
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      if (_controller.friends.isNotEmpty) ...[
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final friend in _controller.friends)
              InputChip(
                key: ValueKey('race-live-friend-$friend'),
                label: Text(friend),
                visualDensity: VisualDensity.compact,
                deleteIcon: Icon(
                  Icons.close,
                  size: 16,
                  key: ValueKey('race-live-friend-remove-$friend'),
                ),
                onDeleted: () => _removeFriend(friend),
              ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      FilledButton.icon(
        key: const ValueKey('race-live-refresh'),
        onPressed: _controller.loading || _controller.connecting
            ? null
            : _refresh,
        icon: _controller.loading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh),
        label: Text(
          _controller.board == null
              ? AppStrings.raceLiveRefresh
              : AppStrings.raceLiveRefreshAgain,
        ),
      ),
      if (_controller.error != null) ...[
        const SizedBox(height: 8),
        Text(
          _controller.error!,
          key: const ValueKey('race-live-error'),
          style: const TextStyle(color: AppColors.danger, fontSize: 13),
        ),
      ],
    ];
  }

  List<Widget> _buildLinkControls() {
    final link = _controller.link;
    if (_editingLink || link == null) {
      return [
        TextField(
          key: const ValueKey('race-live-event-input'),
          controller: _eventController,
          onSubmitted: (_) => _connect(),
          decoration: const InputDecoration(
            labelText: AppStrings.raceLiveEventField,
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              key: const ValueKey('race-live-connect'),
              onPressed: _controller.connecting ? null : _connect,
              child: _controller.connecting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(AppStrings.raceLiveConnect),
            ),
            if (link != null) ...[
              const SizedBox(width: 8),
              TextButton(
                key: const ValueKey('race-live-edit-cancel'),
                onPressed: () => setState(() => _editingLink = false),
                child: const Text(AppStrings.cancel),
              ),
            ],
          ],
        ),
      ];
    }
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              AppStrings.raceLiveLinked(
                link.eventId,
                link.contestName,
                source: raceLiveProviderLabel(link.provider),
              ),
              key: const ValueKey('race-live-link'),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            key: const ValueKey('race-live-change'),
            onPressed: () {
              if (_controller.live) _controller.setLive(false);
              _eventController.text = link.eventId.toString();
              setState(() => _editingLink = true);
            },
            child: const Text(AppStrings.raceLiveChange),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildContestChoice() {
    final config = _controller.pendingConfig;
    if (config == null) return const [];
    return [
      const Text(
        AppStrings.raceLiveContestTitle,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 4),
      const Text(
        AppStrings.raceLiveContestHint,
        style: TextStyle(fontSize: 12, color: Colors.white70),
      ),
      const SizedBox(height: 8),
      for (final contest in config.contestList)
        ListTile(
          key: ValueKey('race-live-contest-${contest.id}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(contest.name),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            _controller.selectContest(contest.id);
            setState(() => _editingLink = false);
          },
        ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const ValueKey('race-live-contest-cancel'),
          onPressed: _controller.cancelContestChoice,
          child: const Text(AppStrings.cancel),
        ),
      ),
    ];
  }
}
