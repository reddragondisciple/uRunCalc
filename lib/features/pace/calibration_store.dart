/// Хранение сводок личных треков в `SharedPreferences`.
///
/// После разбора достаточно агрегатов по покрытиям, поэтому сырой GPX
/// хранится отдельно и только для неразобранных треков
/// (`personal_track_source_store.dart`).
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'calibration.dart';
import 'reference_tracks.dart';

class CalibrationTrackStore {
  /// Личные треки: вид трека и разобранные покрытия.
  static const String tracksKey = 'calibration_tracks_v2';

  /// Старые сводки с разделами-сценариями. Читаются только для миграции.
  static const String legacyTracksKeyV1 = 'calibration_tracks_v1';
  static const String personalModelSelectionKey = 'personal_model_selection_v1';

  Future<List<CalibrationTrack>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getString(tracksKey);
      if (current != null) return _parse(current);
      final legacy = prefs.getString(legacyTracksKeyV1);
      if (legacy == null || legacy.isEmpty) return [];
      final migrated = _parse(legacy);
      if (migrated.isNotEmpty) {
        await prefs.setString(
          tracksKey,
          jsonEncode([for (final track in migrated) track.toJson()]),
        );
      }
      return migrated;
    } catch (_) {
      return [];
    }
  }

  static List<CalibrationTrack> _parse(String raw) {
    if (raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    final tracks = <CalibrationTrack>[];
    for (final item in decoded) {
      final track = CalibrationTrack.tryFromJson(item);
      if (track != null) tracks.add(track);
    }
    return tracks;
  }

  Future<void> save(List<CalibrationTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      tracksKey,
      jsonEncode([for (final track in tracks) track.toJson()]),
    );
  }

  Future<PersonalModelSelection> loadPersonalModelSelection() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(personalModelSelectionKey);
      for (final value in PersonalModelSelection.values) {
        if (value.name == raw) return value;
      }
      return PersonalModelSelection.standard;
    } catch (_) {
      return PersonalModelSelection.standard;
    }
  }

  Future<void> savePersonalModelSelection(
    PersonalModelSelection selection,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(personalModelSelectionKey, selection.name);
  }
}
