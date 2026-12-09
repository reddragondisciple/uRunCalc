part of 'pace_view.dart';

extension _PaceEventsPart on _PaceViewState {
  Future<void> _editTextCell({
    required String title,
    required String value,
    required ValueChanged<String> onSaved,
    bool multiline = false,
  }) async {
    _hideKeyboard();
    var text = value;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: value,
            autofocus: true,
            keyboardType: multiline
                ? TextInputType.multiline
                : TextInputType.text,
            minLines: multiline ? 3 : 1,
            maxLines: multiline ? 6 : 1,
            textInputAction: multiline
                ? TextInputAction.newline
                : TextInputAction.done,
            onChanged: (value) => text = value,
            decoration: const InputDecoration(
              hintText: AppStrings.paceEnterText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, text),
              child: const Text(AppStrings.save),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;
    _update(() {
      onSaved(result.trim());
    });
  }

  Future<void> _editNote(int index) async {
    await _editTextCell(
      title: AppStrings.paceNoteTitle(_columnLabel(index)),
      value: _notes[index],
      onSaved: (text) {
        if (index < _notes.length) _notes[index] = text;
      },
    );
  }

  Future<void> _editListCell({
    required String title,
    required List<String> values,
    required int index,
  }) async {
    await _editTextCell(
      title: title,
      value: values[index],
      multiline: true,
      onSaved: (text) {
        if (index < values.length) values[index] = text;
      },
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showEventMenu() async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text(AppStrings.paceEventTitle),
          children: [
            for (final event in _controller.events)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, 'event:${event.name}'),
                child: Row(
                  children: [
                    Expanded(child: Text(event.name)),
                    if (event.name == _controller.selectedEvent)
                      const Icon(
                        Icons.check,
                        color: AppColors.accent,
                        size: 20,
                      ),
                  ],
                ),
              ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'add'),
              child: const Text(AppStrings.paceEventAdd),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'remove'),
              child: const Text(AppStrings.paceEventRemove),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    if (result == 'add') {
      await _addEvent();
    } else if (result == 'remove') {
      await _removeEvent();
    } else if (result.startsWith('event:')) {
      final name = result.substring('event:'.length);
      await _showDistanceMenu(_controller.eventNamed(name));
    }
  }

  Future<void> _showDistanceMenu(PaceEvent event) async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(event.name),
          children: [
            if (event.distances.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(AppStrings.paceDistanceNone),
              ),
            for (final distance in event.distances)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, 'distance:${distance.name}'),
                child: Row(
                  children: [
                    Expanded(child: Text(distance.name)),
                    Text(
                      AppStrings.paceCheckpoints(distance.checkpoints),
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    if (event.name == _controller.selectedEvent &&
                        distance.name == _controller.selectedDistance)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.check,
                          color: AppColors.accent,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'add'),
              child: const Text(AppStrings.paceDistanceAdd),
            ),
            if (event.distances.isNotEmpty)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, 'remove'),
                child: const Text(AppStrings.paceDistanceRemove),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    if (result == 'add') {
      await _addDistance(event);
    } else if (result == 'remove') {
      await _removeDistance(event);
    } else if (result.startsWith('distance:')) {
      final name = result.substring('distance:'.length);
      final distance = event.distances.firstWhere(
        (distance) => distance.name == name,
        orElse: () => event.distances.first,
      );
      _selectDistance(event, distance);
    }
  }

  void _selectDistance(PaceEvent event, PaceDistance distance) {
    _commitDays();
    _update(() {
      _saveCurrentTable();
      _controller.select(event, distance);
      _focus = const _PaceFocus.none();
      _keyboardVisible = false;
      _loadCurrentTable();
    });
  }

  Future<void> _addEvent() async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(AppStrings.paceEventNew),
          content: TextFormField(
            autofocus: true,
            onChanged: (value) => name = value,
            decoration: const InputDecoration(
              hintText: AppStrings.paceDistanceName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, name.trim()),
              child: const Text(AppStrings.add),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.isEmpty) return;

    if (_controller.events.any((event) => event.name == result)) {
      _showMessage(AppStrings.paceEventExists);
      return;
    }

    _update(() {
      _controller.addEvent(result);
    });
  }

  Future<void> _removeEvent() async {
    if (_controller.events.length <= 1) {
      _showMessage(AppStrings.paceEventCannotRemoveLast);
      return;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text(AppStrings.paceEventRemoveTitle),
          children: [
            for (final event in _controller.events)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, event.name),
                child: Text(event.name),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    final wasSelected = _controller.selectedEvent == result;
    _update(() {
      _saveCurrentTable();
      _controller.removeEvent(result);
      if (wasSelected) _loadCurrentTable();
    });
    await _deleteRemovedTracks();
  }

  Future<void> _addDistance(PaceEvent event) async {
    var name = '';
    var checkpoints = '4';

    final result = await showDialog<({String name, int checkpoints})>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(AppStrings.paceDistanceTitle(event.name)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                autofocus: true,
                onChanged: (value) => name = value,
                decoration: const InputDecoration(
                  labelText: AppStrings.paceDistanceName,
                  hintText: 'T100',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: checkpoints,
                keyboardType: TextInputType.number,
                onChanged: (value) => checkpoints = value,
                decoration: const InputDecoration(
                  labelText: AppStrings.paceDistanceCheckpoints,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                name: name.trim(),
                checkpoints: int.tryParse(checkpoints) ?? 0,
              )),
              child: const Text(AppStrings.add),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.name.isEmpty) return;

    if (event.distances.any((distance) => distance.name == result.name)) {
      _showMessage(AppStrings.paceDistanceExists);
      return;
    }

    if (result.checkpoints < 1 ||
        result.checkpoints > _PaceViewState._maxColumns - 2) {
      _showMessage(
        AppStrings.paceCheckpointsRange(_PaceViewState._maxColumns - 2),
      );
      return;
    }

    _update(() {
      _controller.addDistance(event, result.name, result.checkpoints);
    });
  }

  Future<void> _removeDistance(PaceEvent event) async {
    if (event.distances.length <= 1) {
      _showMessage(AppStrings.paceDistanceCannotRemoveLast);
      return;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(AppStrings.paceDistanceRemoveTitle(event.name)),
          children: [
            for (final distance in event.distances)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, distance.name),
                child: Text(
                  AppStrings.paceDistanceOption(
                    distance.name,
                    distance.checkpoints,
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    final wasSelected =
        event.name == _controller.selectedEvent &&
        _controller.selectedDistance == result;
    _update(() {
      _saveCurrentTable();
      _controller.removeDistance(event, result);
      if (wasSelected) _loadCurrentTable();
    });
    await _deleteRemovedTracks();
  }

  /// Удаляет каталоги треков удалённых дистанций. Ошибки файловой системы
  /// не блокируют интерфейс: трек просто останется до следующей очистки.
  Future<void> _deleteRemovedTracks() async {
    final files = _trackFiles;
    for (final (event, distance) in _controller.takeRemovedDistances()) {
      final distanceKey = trackDistanceKey(event, distance);
      // Разобранный трек удалённой дистанции больше не должен занимать память.
      _parsedTrackCache.removeWhere(
        (cachedKey, _) => cachedKey.startsWith('$distanceKey/'),
      );
      if (files == null) continue;
      try {
        await files.deleteDistance(distanceKey);
      } catch (error) {
        debugPrint(
          'uRunCalc: не удалось удалить трек $event/$distance: $error',
        );
      }
    }
  }
}
