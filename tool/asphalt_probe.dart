import 'dart:io';
import 'dart:math' as math;

import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';

void main(List<String> args) {
  final points = <(double km, double pace)>[];
  for (final path in args) {
    final file = File(path);
    final parsed = parseTrackContent(
      content: file.readAsStringSync(),
      withCandidates: false,
    ).parsed;
    if (parsed == null) {
      stderr.writeln('$path: parse error');
      continue;
    }
    final built = buildCalibrationTrack(
      id: path,
      name: path.split('/').last,
      scenario: CalibrationScenario.city,
      parsed: parsed,
    );
    final t = built.track;
    if (t == null) {
      stderr.writeln('$path: ${built.error}');
      continue;
    }
    final pace = t.flatPaceSecPerKm;
    final km = t.movingKm;
    points.add((km, pace));
    stdout.writeln(
      '${t.name}: ${km.toStringAsFixed(2)} km, '
      'pace ${pace.toStringAsFixed(1)} s/km '
      '(${(pace ~/ 60)}:${(pace % 60).round().toString().padLeft(2, '0')}), '
      'ascent ${t.ascentM.round()} m',
    );
  }
  if (points.length < 2) return;
  // weighted least squares log T = a + k log D
  var sw = 0.0, sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
  for (final (km, pace) in points) {
    final x = math.log(km);
    final y = math.log(pace * km);
    final w = 1.0;
    sw += w;
    sx += w * x;
    sy += w * y;
    sxx += w * x * x;
    sxy += w * x * y;
  }
  final k = (sw * sxy - sx * sy) / (sw * sxx - sx * sx);
  final a = (sy - k * sx) / sw;
  stdout.writeln('fit k=${k.toStringAsFixed(3)} a=${math.exp(a).toStringAsFixed(3)}');
  for (final target in [21.097, 42.195, 50.0, 70.0, 100.0, 165.0]) {
    final t = math.exp(a + k * math.log(target));
    final p = t / target;
    stdout.writeln(
      'target ${target.toStringAsFixed(1)} km -> '
      '${(t / 3600).toStringAsFixed(2)} h, '
      'pace ${(p ~/ 60)}:${(p % 60).round().toString().padLeft(2, '0')}',
    );
  }
}
