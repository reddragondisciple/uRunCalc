/// Полноэкранная таблица онлайн-результатов.
///
/// Открывается после успешного получения результатов из диалога ввода:
/// показывает место участника, топ-10, соседей впереди и позади, друзей,
/// время обновления, переключатель Live и переход к итогам гонки.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'race_live_analysis.dart';
import 'race_live_board.dart';
import 'race_live_controller.dart';
import 'race_live_models.dart';
import 'race_live_result_screen.dart';
import 'race_live_time.dart';

class RaceLiveScreen extends StatelessWidget {
  const RaceLiveScreen({
    super.key,
    required this.controller,
    required this.eventName,
    required this.distanceName,
    this.planReference,
  });

  final RaceLiveController controller;
  final String eventName;
  final String distanceName;
  final RaceLivePlanReference? planReference;

  void _refresh() {
    controller.updateBib(controller.bib);
    unawaited(controller.refresh(force: true));
  }

  void _toggleLive(bool value) {
    controller.updateBib(controller.bib);
    controller.setLive(value);
  }

  Future<void> _openResults(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RaceLiveResultScreen(
          controller: controller,
          eventName: eventName,
          distanceName: distanceName,
          planReference: planReference,
        ),
      ),
    );
  }

  String _formatUpdated(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  String _placeText(RaceLiveEntry entry) {
    if (entry.place != null) return entry.place.toString();
    final raw = entry.placeRaw.trim();
    return raw.isEmpty ? AppStrings.raceLiveNoValue : raw;
  }

  String _checkpointText(RaceLiveEntry entry) {
    if (entry.isFinish) return AppStrings.raceLiveFinish;
    final number = entry.checkpointNumber;
    if (number != null) return AppStrings.raceLiveCp(number);
    return AppStrings.raceLiveNoValue;
  }

  String _kmText(RaceLiveEntry entry) {
    final km =
        entry.checkpointKm ??
        (entry.isFinish ? controller.board?.finishDistanceKm : null);
    return formatRaceLiveKm(km) ?? AppStrings.raceLiveNoValue;
  }

  String _timeText(RaceLiveEntry entry) =>
      formatRaceLiveClock(entry.chipSeconds) ?? AppStrings.raceLiveNoValue;

  String _diffText(RaceLiveStanding standing) {
    final formatted = formatRaceLiveDifference(standing.timeDifferenceSeconds);
    if (formatted == null) return AppStrings.raceLiveNoValue;
    return standing.estimated ? '≈$formatted' : formatted;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final board = controller.board;
        return PopScope(
          onPopInvokedWithResult: (didPop, result) {
            if (didPop && controller.live) controller.setLive(false);
          },
          child: Scaffold(
            key: const ValueKey('race-live-screen'),
            appBar: AppBar(
              leading: IconButton(
                key: const ValueKey('race-live-back'),
                onPressed: () {
                  if (controller.live) controller.setLive(false);
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.arrow_back),
                tooltip: AppStrings.raceLiveEditData,
              ),
              title: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(AppStrings.raceLiveTitle),
                  Text(
                    '$eventName · $distanceName',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  key: const ValueKey('race-live-refresh'),
                  onPressed: controller.loading || controller.connecting
                      ? null
                      : _refresh,
                  tooltip: AppStrings.raceLiveRefreshAgain,
                  icon: controller.loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
              ],
            ),
            body: board == null
                ? _buildNoBoard()
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._buildStatus(),
                        const SizedBox(height: 10),
                        ..._buildBoard(context, board),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildNoBoard() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.error != null)
            Text(
              controller.error!,
              key: const ValueKey('race-live-error'),
              style: const TextStyle(color: AppColors.danger),
            )
          else
            const Text(AppStrings.raceLiveNoValue),
        ],
      ),
    );
  }

  List<Widget> _buildStatus() {
    final link = controller.link;
    final updated = controller.updatedAt;
    return [
      if (updated != null || controller.eventOver)
        Row(
          children: [
            Expanded(
              child: Text(
                updated == null
                    ? ''
                    : AppStrings.raceLiveUpdated(_formatUpdated(updated)),
                key: const ValueKey('race-live-updated'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
            if (controller.eventOver)
              const Text(
                AppStrings.raceLiveEventOver,
                key: ValueKey('race-live-event-over'),
                style: TextStyle(fontSize: 12, color: AppColors.warning),
              ),
          ],
        ),
      const SizedBox(height: 6),
      Row(
        children: [
          if (link != null)
            Expanded(
              child: Text(
                AppStrings.raceLiveLinked(
                  link.eventId,
                  link.contestName,
                  source: raceLiveProviderLabel(link.provider),
                ),
                key: const ValueKey('race-live-screen-link'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            )
          else
            const Spacer(),
          const Text(AppStrings.raceLiveLive, style: TextStyle(fontSize: 13)),
          Switch(
            key: const ValueKey('race-live-live-switch'),
            value: controller.live,
            onChanged:
                controller.link == null ||
                    controller.eventOver ||
                    !controller.supportsLive
                ? null
                : _toggleLive,
          ),
        ],
      ),
      if (controller.error != null) ...[
        const SizedBox(height: 4),
        Text(
          controller.error!,
          key: const ValueKey('race-live-error'),
          style: const TextStyle(color: AppColors.danger, fontSize: 13),
        ),
      ],
    ];
  }

  List<Widget> _buildBoard(BuildContext context, RaceLiveBoard board) {
    final bib = controller.bib;
    return [
      Container(
        key: const ValueKey('race-live-user'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceRaised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.6)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              AppStrings.raceLiveYourPlace,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 2),
            Text(
              AppStrings.raceLiveUserSummary(
                board.user.displayBib,
                _placeText(board.user),
              ),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppColors.accent,
              ),
            ),
            if (board.user.isFinish || controller.eventOver) ...[
              const SizedBox(height: 4),
              Text(
                '${AppStrings.raceLiveChipTime} ${_timeText(board.user)}'
                ' · ${AppStrings.raceLiveGunTime} '
                '${formatRaceLiveClock(board.user.gunSeconds) ?? AppStrings.raceLiveNoValue}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
            if (board.user.isFinish ||
                controller.eventOver ||
                raceLiveEntryStatus(board.user) !=
                    RaceLiveEntryStatus.finished) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey('race-live-results-open'),
                onPressed: () => _openResults(context),
                icon: const Icon(Icons.assessment_outlined, size: 18),
                label: const Text(AppStrings.raceLiveOpenResults),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (board.top.isNotEmpty)
        _buildSection(
          title: AppStrings.raceLiveTop,
          sectionKey: 'top',
          standings: board.top,
          userBib: bib,
        ),
      _buildNeighbors(board, bib),
    ];
  }

  Widget _buildSection({
    required String title,
    required String sectionKey,
    required List<RaceLiveStanding> standings,
    required String userBib,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          _buildHeaderRow(),
          for (final standing in standings)
            _buildStandingRow(
              sectionKey: sectionKey,
              standing: standing,
              isUser: standing.entry.matchesBib(userBib),
            ),
        ],
      ),
    );
  }

  /// Соседи вокруг пользователя: впереди, сам пользователь, позади.
  Widget _buildNeighbors(RaceLiveBoard board, String userBib) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeaderRow(),
          if (board.ahead.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              AppStrings.raceLiveAhead,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            for (final standing in board.ahead)
              _buildStandingRow(
                sectionKey: 'ahead',
                standing: standing,
                isUser: false,
              ),
          ],
          _buildStandingRow(
            sectionKey: 'user',
            standing: board.userStanding,
            isUser: true,
          ),
          if (board.behind.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              AppStrings.raceLiveBehind,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            for (final standing in board.behind)
              _buildStandingRow(
                sectionKey: 'behind',
                standing: standing,
                isUser: false,
              ),
          ],
        ],
      ),
    );
  }

  Widget _cell(int flex, Widget child) => Expanded(
    flex: flex,
    child: Padding(padding: const EdgeInsets.only(left: 2), child: child),
  );

  Widget _buildHeaderRow() {
    const style = TextStyle(fontSize: 10, color: Colors.white54);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          _cell(4, const Text(AppStrings.raceLivePlaceColumn, style: style)),
          _cell(4, const Text(AppStrings.raceLiveBibColumn, style: style)),
          _cell(4, const Text(AppStrings.raceLiveCpColumn, style: style)),
          _cell(
            4,
            const Text(
              AppStrings.raceLiveKmColumn,
              textAlign: TextAlign.right,
              style: style,
            ),
          ),
          _cell(
            7,
            const Text(
              AppStrings.raceLiveTimeColumn,
              textAlign: TextAlign.right,
              style: style,
            ),
          ),
          _cell(
            8,
            const Text(
              AppStrings.raceLiveDiffColumn,
              textAlign: TextAlign.right,
              style: style,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandingRow({
    required String sectionKey,
    required RaceLiveStanding standing,
    required bool isUser,
  }) {
    final entry = standing.entry;
    final isFriend = standing.isFriend && !isUser;
    final style = TextStyle(
      fontSize: 12,
      fontWeight: isUser
          ? FontWeight.w700
          : (isFriend ? FontWeight.w600 : FontWeight.w400),
      color: isUser ? AppColors.accent : (isFriend ? AppColors.focus : null),
    );
    return Container(
      key: ValueKey('race-live-$sectionKey-${entry.displayBib}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      color: isUser || isFriend ? AppColors.surfaceRaised : null,
      child: Row(
        children: [
          _cell(4, Text(_placeText(entry), style: style)),
          _cell(
            4,
            Text(
              entry.displayBib,
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _cell(
            4,
            Text(
              _checkpointText(entry),
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _cell(
            4,
            Text(_kmText(entry), textAlign: TextAlign.right, style: style),
          ),
          _cell(
            7,
            Text(_timeText(entry), textAlign: TextAlign.right, style: style),
          ),
          _cell(
            8,
            Text(_diffText(standing), textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }
}
