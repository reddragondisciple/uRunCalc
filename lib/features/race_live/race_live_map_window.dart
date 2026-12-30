/// Сворачиваемое окно онлайн-результатов поверх карты в live-режиме.
///
/// Показывает строки таблицы RaceResult: лидера, выбранных друзей и
/// пользователя. Если строк больше пяти, список прокручивается внутри окна.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'race_live_board.dart';
import 'race_live_controller.dart';
import 'race_live_models.dart';
import 'race_live_time.dart';

class RaceLiveMapWindow extends StatelessWidget {
  const RaceLiveMapWindow({
    super.key,
    required this.controller,
    required this.expanded,
    required this.onToggle,
  });

  final RaceLiveController controller;
  final bool expanded;
  final VoidCallback onToggle;

  static const double _rowHeight = 20;
  static const int _maxVisibleRows = 5;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!expanded) return _buildCollapsedIcon();
        final board = controller.board;
        final configured =
            controller.link != null && controller.bib.trim().isNotEmpty;
        return Material(
          key: const ValueKey('track-map-race-results'),
          color: AppColors.surface.withValues(alpha: 0.94),
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_buildHeader(configured), _buildBody(configured, board)],
          ),
        );
      },
    );
  }

  Widget _buildCollapsedIcon() {
    return Material(
      key: const ValueKey('track-map-race-results'),
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        key: const ValueKey('track-map-race-results-toggle'),
        tooltip: AppStrings.trackMapRaceResultsExpand,
        onPressed: onToggle,
        icon: const Icon(
          Icons.leaderboard_outlined,
          color: AppColors.accent,
          size: 22,
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      ),
    );
  }

  Widget _buildHeader(bool configured) {
    final loading = controller.loading;
    return InkWell(
      key: const ValueKey('track-map-race-results-toggle'),
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 5, 2, 5),
        child: Row(
          children: [
            const Icon(
              Icons.leaderboard_outlined,
              size: 16,
              color: AppColors.accent,
            ),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                AppStrings.raceLiveTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.all(6),
                child: SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (configured)
              IconButton(
                key: const ValueKey('track-map-race-results-refresh'),
                tooltip: AppStrings.raceLiveRefreshData,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                iconSize: 16,
                onPressed: () {
                  controller.updateBib(controller.bib);
                  controller.refresh(force: true);
                },
                icon: const Icon(Icons.refresh),
              ),
            Icon(
              expanded ? Icons.expand_more : Icons.expand_less,
              size: 18,
              color: Colors.white70,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(bool configured, RaceLiveBoard? board) {
    if (!controller.initialized) {
      return const Padding(
        padding: EdgeInsets.all(10),
        child: Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (!configured) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Text(
          AppStrings.trackMapRaceResultsSetup,
          key: ValueKey('track-map-race-results-setup'),
          style: TextStyle(fontSize: 11, color: Colors.white70),
        ),
      );
    }
    if (board == null) {
      if (controller.error != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Text(
            controller.error!,
            key: const ValueKey('track-map-race-results-error'),
            style: const TextStyle(fontSize: 11, color: AppColors.danger),
          ),
        );
      }
      return const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Text(
          AppStrings.trackMapRaceResultsNoData,
          style: TextStyle(fontSize: 11, color: Colors.white70),
        ),
      );
    }
    final rows = _rowsFor(board);
    if (rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Text(
          AppStrings.trackMapRaceResultsNoData,
          style: TextStyle(fontSize: 11, color: Colors.white70),
        ),
      );
    }
    final visibleRows = math.min(rows.length, _maxVisibleRows);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeaderRow(),
          const Divider(height: 4),
          SizedBox(
            height: visibleRows * _rowHeight,
            child: SingleChildScrollView(
              key: const ValueKey('track-map-race-results-scroll'),
              child: Column(
                children: [
                  for (final row in rows) _buildRow(row.standing, row.isUser),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<({RaceLiveStanding standing, bool isUser})> _rowsFor(
    RaceLiveBoard board,
  ) {
    final result = <({RaceLiveStanding standing, bool isUser})>[];
    final seen = <String>{};
    void add(RaceLiveStanding standing) {
      final key = normalizeRaceBib(standing.entry.displayBib);
      if (key.isEmpty || !seen.add(key)) return;
      result.add((
        standing: standing,
        isUser: standing.entry.matchesBib(controller.bib),
      ));
    }

    if (board.top.isNotEmpty) add(board.top.first);
    for (final friend in board.friendResults) {
      add(friend);
    }
    add(board.userStanding);
    return result;
  }

  Widget _cell(int flex, Widget child, {bool alignRight = false}) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Align(
          alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
          child: child,
        ),
      ),
    );
  }

  Widget _buildHeaderRow() {
    const style = TextStyle(fontSize: 9, color: Colors.white54);
    return Row(
      children: [
        _cell(
          4,
          const Text(
            AppStrings.raceLivePlaceColumn,
            style: style,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _cell(4, const Text(AppStrings.raceLiveBibColumn, style: style)),
        _cell(4, const Text(AppStrings.raceLiveCpColumn, style: style)),
        _cell(
          4,
          const Text(AppStrings.raceLiveKmColumn, style: style),
          alignRight: true,
        ),
        _cell(
          7,
          const Text(
            AppStrings.raceLiveTimeColumn,
            style: style,
            overflow: TextOverflow.ellipsis,
          ),
          alignRight: true,
        ),
        _cell(
          8,
          const Text(
            AppStrings.raceLiveDiffColumn,
            style: style,
            overflow: TextOverflow.ellipsis,
          ),
          alignRight: true,
        ),
      ],
    );
  }

  Widget _buildRow(RaceLiveStanding standing, bool isUser) {
    final entry = standing.entry;
    final isFriend = standing.isFriend && !isUser;
    final style = TextStyle(
      fontSize: 10,
      fontWeight: isUser
          ? FontWeight.w700
          : (isFriend ? FontWeight.w600 : FontWeight.w400),
      color: isUser
          ? AppColors.accent
          : (isFriend ? AppColors.focus : Colors.white),
    );
    final finishKm = controller.board?.finishDistanceKm;
    return Container(
      key: ValueKey('track-map-race-row-${entry.displayBib}'),
      height: _rowHeight,
      color: isUser || isFriend ? AppColors.surfaceRaised : null,
      child: Row(
        children: [
          _cell(
            4,
            Text(
              _placeText(entry),
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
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
            Text(_kmText(entry, finishKm), style: style),
            alignRight: true,
          ),
          _cell(
            7,
            Text(
              formatRaceLiveClock(entry.chipSeconds) ??
                  AppStrings.raceLiveNoValue,
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
            alignRight: true,
          ),
          _cell(
            8,
            Text(
              _diffText(standing),
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
            alignRight: true,
          ),
        ],
      ),
    );
  }

  String _placeText(RaceLiveEntry entry) {
    if (entry.place != null) return '${entry.place}';
    final raw = entry.placeRaw.trim();
    return raw.isEmpty ? AppStrings.raceLiveNoValue : raw;
  }

  String _checkpointText(RaceLiveEntry entry) {
    if (entry.isFinish) return AppStrings.raceLiveFinish;
    final number = entry.checkpointNumber;
    return number == null
        ? AppStrings.raceLiveNoValue
        : AppStrings.raceLiveCp(number);
  }

  String _kmText(RaceLiveEntry entry, double? finishKm) {
    final km = entry.checkpointKm ?? (entry.isFinish ? finishKm : null);
    return formatRaceLiveKm(km) ?? AppStrings.raceLiveNoValue;
  }

  String _diffText(RaceLiveStanding standing) {
    final formatted = formatRaceLiveDifference(standing.timeDifferenceSeconds);
    if (formatted == null) return AppStrings.raceLiveNoValue;
    return standing.estimated ? '≈$formatted' : formatted;
  }
}
