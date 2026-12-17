/// Хранение сводок треков калибровки в `SharedPreferences`.
///
/// Сырые GPX не сохраняем: после импорта достаточно агрегатов по покрытиям.
/// Так история калибровки переживает перезапуск и остаётся маленькой.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'calibration.dart';
import 'reference_tracks.dart';

class CalibrationTrackStore {
  static const String tracksKey = 'calibration_tracks_v1';
  static const String autoSurfaceKey = 'calibration_auto_surface_v1';
  static const String personalModelSelectionKey = 'personal_model_selection_v1';

  Future<List<CalibrationTrack>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(tracksKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final tracks = <CalibrationTrack>[];
      for (final item in decoded) {
        final track = CalibrationTrack.tryFromJson(item);
        if (track != null) tracks.add(track);
      }
      return tracks;
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<CalibrationTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      tracksKey,
      jsonEncode([for (final track in tracks) track.toJson()]),
    );
  }

  Future<bool> loadAutoSurface() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(autoSurfaceKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> saveAutoSurface(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(autoSurfaceKey, value);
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
