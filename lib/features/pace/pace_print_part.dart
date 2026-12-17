part of 'pace_view.dart';

extension _PacePrintPart on _PaceViewState {
  Future<void> _showPrintDialog() async {
    _hideKeyboard();
    var landscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    final request = await showDialog<_PrintRequest>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text(AppStrings.pacePrintTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(AppStrings.pacePrintOrientation),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text(AppStrings.pacePrintPortrait),
                        selected: !landscape,
                        onSelected: (_) =>
                            setDialogState(() => landscape = false),
                      ),
                      ChoiceChip(
                        label: const Text(AppStrings.pacePrintLandscape),
                        selected: landscape,
                        onSelected: (_) =>
                            setDialogState(() => landscape = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    AppStrings.pacePrintDescription,
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  key: const ValueKey('pace-print-cancel'),
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                OutlinedButton(
                  key: const ValueKey('pace-print-pdf'),
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(
                      landscape: landscape,
                      target: _PrintTarget.pdfFile,
                    ),
                  ),
                  child: const Text('PDF'),
                ),
                OutlinedButton(
                  key: const ValueKey('pace-print-word'),
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(
                      landscape: landscape,
                      target: _PrintTarget.wordFile,
                    ),
                  ),
                  child: const Text(AppStrings.pacePrintWord),
                ),
                OutlinedButton(
                  key: const ValueKey('pace-print-excel'),
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(
                      landscape: landscape,
                      target: _PrintTarget.excelFile,
                    ),
                  ),
                  child: const Text(AppStrings.pacePrintExcel),
                ),
                FilledButton(
                  key: const ValueKey('pace-print-now'),
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(
                      landscape: landscape,
                      target: _PrintTarget.printPdf,
                    ),
                  ),
                  child: const Text(AppStrings.pacePrintAction),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || request == null) return;

    try {
      final data = _buildPrintData();
      switch (request.target) {
        case _PrintTarget.pdfFile:
          final bytes = await buildTablePdf(data, landscape: request.landscape);
          if (!mounted) return;
          await Printing.sharePdf(
            bytes: bytes,
            filename: _printFileName(data.event, 'pdf'),
          );
        case _PrintTarget.printPdf:
          final bytes = await buildTablePdf(data, landscape: request.landscape);
          if (!mounted) return;
          await Printing.layoutPdf(
            name: _printFileName(data.event, 'pdf'),
            onLayout: (_) async => bytes,
          );
        case _PrintTarget.wordFile:
          final bytes = buildTableDocx(data, landscape: request.landscape);
          await savePrintFile(
            bytes,
            suggestedName: _printFileName(data.event, 'docx'),
            mimeType: docxMimeType,
          );
        case _PrintTarget.excelFile:
          final bytes = buildTableXlsx(data, landscape: request.landscape);
          await savePrintFile(
            bytes,
            suggestedName: _printFileName(data.event, 'xlsx'),
            mimeType: xlsxMimeType,
          );
      }
    } catch (error) {
      if (!mounted) return;
      final saveOnly =
          request.target == _PrintTarget.wordFile ||
          request.target == _PrintTarget.excelFile;
      _showMessage(
        saveOnly
            ? AppStrings.paceSaveFailed(error)
            : AppStrings.pacePrintFailed(error),
      );
    }
  }

  PrintTableData _buildPrintData() {
    final segmentPaces = <String>[
      for (var index = 0; index < _columns; index++)
        index == 0
            ? 'PACE'
            : _segmentPace(index) == null
            ? '—'
            : formatPaceSeconds(_segmentPace(index)!),
    ];
    final planPaces = <String>[
      for (var index = 0; index < _columns; index++) _planPaceText(index),
    ];
    final columns = <String>[
      for (var index = 0; index < _columns; index++) _columnLabel(index),
    ];
    final notes = <String>[
      for (var index = 0; index < _columns; index++) _notes[index].trim(),
    ];
    final pace = _overallPaceSeconds;
    final plannedPace = _overallPlannedPaceSeconds;
    final nutrition = _nutritionResult;
    final elevation = _hasElevationData ? _elevationSegments : null;
    final elevationPairs = <String>[
      if (elevation != null)
        for (var index = 0; index < _columns; index++)
          index == 0
              ? ''
              : formatElevationPair(
                  elevation.ascentM[index],
                  elevation.descentM[index],
                ),
    ];

    return PrintTableData(
      event: _eventLabel,
      columns: columns,
      notes: notes,
      times: [
        for (var index = 0; index < _columns; index++) _tableTimeText(index),
      ],
      distances: [
        for (var index = 0; index < _columns; index++)
          _tableDistanceText(index),
      ],
      segmentPaces: segmentPaces,
      planTimes: [
        for (var index = 0; index < _columns; index++) _planTimeText(index),
      ],
      planPaces: planPaces,
      water: List<String>.of(_water),
      food: List<String>.of(_food),
      waterAuto: [for (final value in nutrition.rows.water) value ?? ''],
      foodAuto: [for (final value in nutrition.rows.food) value ?? ''],
      limitTime: _formatElapsedMinutes(_totalLimitMinutes),
      limitPace: pace == null ? '—' : formatPaceSeconds(pace),
      plannedPace: plannedPace == null ? '—' : formatPaceSeconds(plannedPace),
      plannedTime: _formatElapsedMinutes(_overallPlannedFinishMinutes),
      boldColumns: _boldColumns.toList()..sort(),
      dayIndexes: List<int>.of(_limitDays),
      activeTrack: _activeTrackSlotLabel,
      elevationPairs: elevationPairs,
      totalAscent: elevation == null
          ? ''
          : formatElevationMeters(elevation.totalAscentM),
      totalDescent: elevation == null
          ? ''
          : formatElevationMeters(elevation.totalDescentM),
      profile: _elevationProfile(),
      hasElevation: _hasElevationData,
      elevationKms: [
        for (var index = 0; index < _columns; index++)
          parseDecimal(_tableDistances[index]) ?? 0,
      ],
    );
  }

  String _printFileName(String event, String extension) {
    final safe = event
        .replaceAll(RegExp(r'[^0-9A-Za-zА-Яа-яЁё_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    return 'uRunCalc_${safe.isEmpty ? 'table' : safe}_$stamp.$extension';
  }
}
