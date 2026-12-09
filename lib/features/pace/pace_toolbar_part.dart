part of 'pace_view.dart';

extension _PaceToolbarPart on _PaceViewState {
  Widget _buildTableToolbar() {
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: _toolbarButton(
            key: 'pace-event-button',
            label: _eventLabel,
            semanticLabel: AppStrings.paceEventSemantic(_eventLabel),
            icon: Icons.flag_outlined,
            onTap: _locked
                ? null
                : () {
                    _hideKeyboard();
                    _showEventMenu();
                  },
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 2,
          child: TourAnchor(
            id: 'gear',
            child: _toolbarButton(
              key: 'pace-settings-button',
              semanticLabel: AppStrings.paceSettingsSemantic,
              icon: Icons.settings_outlined,
              onTap: _locked
                  ? null
                  : () {
                      _hideKeyboard();
                      _showSettingsMenu();
                    },
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 2,
          child: _toolbarButton(
            key: 'pace-lock-button',
            semanticLabel: _locked || _lockedLimits
                ? AppStrings.paceUnlockTable
                : AppStrings.paceLockTable,
            icon: _locked || _lockedLimits ? Icons.lock : Icons.lock_open,
            onTap: _showLockMenu,
            active: _locked || _lockedLimits,
          ),
        ),
        if (_columns > _PaceViewState._baseColumns) ...[
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _toolbarButton(
              key: 'pace-scale-button',
              label: _fitTable
                  ? AppStrings.paceScaleFit
                  : AppStrings.paceScaleActual,
              icon: Icons.zoom_out_map,
              onTap: _toggleScale,
            ),
          ),
        ],
        if (_environment.anyEnabled) ...[
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _toolbarButton(
              key: 'pace-refresh-environment',
              semanticLabel: AppStrings.environmentRefresh,
              icon: Icons.refresh,
              loading: _environmentLoading,
              onTap: _locked
                  ? null
                  : () {
                      _hideKeyboard();
                      unawaited(_refreshEnvironment());
                    },
            ),
          ),
        ],
      ],
    );
  }
}
