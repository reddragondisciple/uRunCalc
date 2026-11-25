import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/worldcover_provider.dart';

const double stepM = 30;

double _hav(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final la1 = lat1 * math.pi / 180;
  final la2 = lat2 * math.pi / 180;
  final dla = la2 - la1;
  final dlo = (lon2 - lon1) * math.pi / 180;
  final h =
      math.sin(dla / 2) * math.sin(dla / 2) +
      math.cos(la1) * math.cos(la2) * math.sin(dlo / 2) * math.sin(dlo / 2);
  return 2 * r * math.asin(math.sqrt(h));
}

Future<void> main(List<String> args) async {
  final reader = CogWorldCoverTileReader(timeout: const Duration(seconds: 120));
  for (final path in args) {
    final file = File(path);
    final track = parseGpx(file.readAsStringSync());
    final segStarts = track.segmentStarts.toSet();
    final samples = <TrackSamplePoint>[];
    var acc = 0.0;
    var total = 0.0;
    for (var i = 0; i < track.length; i++) {
      if (i == 0 || segStarts.contains(i)) {
        samples.add(
          TrackSamplePoint(
            index: i,
            distanceM: total,
            lat: track.lats[i],
            lon: track.lons[i],
            elevationM: track.eles[i],
          ),
        );
        acc = 0;
        continue;
      }
      final d = _hav(
        track.lats[i - 1],
        track.lons[i - 1],
        track.lats[i],
        track.lons[i],
      );
      total += d;
      acc += d;
      if (acc >= stepM) {
        samples.add(
          TrackSamplePoint(
            index: i,
            distanceM: total,
            lat: track.lats[i],
            lon: track.lons[i],
            elevationM: track.eles[i],
          ),
        );
        acc = 0;
      }
    }

    final byTile = <String, List<int>>{};
    for (var i = 0; i < samples.length; i++) {
      byTile
          .putIfAbsent(
            worldCoverTileName(samples[i].lat, samples[i].lon),
            () => [],
          )
          .add(i);
    }
    final codes = List<int?>.filled(samples.length, null);
    for (final entry in byTile.entries) {
      stderr.writeln(
        '${file.path.split('/').last}: ${entry.key} '
        '(${entry.value.length} точек)',
      );
      final tileCodes = await reader.readTile(
        tile: entry.key,
        points: [for (final i in entry.value) samples[i]],
      );
      for (var j = 0; j < entry.value.length; j++) {
        codes[entry.value[j]] = j < tileCodes.length ? tileCodes[j] : null;
      }
    }

    final rows = <Map<String, Object?>>[];
    for (var i = 0; i < samples.length; i++) {
      final p = samples[i];
      final idx = p.index;
      final t = idx < track.timesSec.length ? track.timesSec[idx] : null;
      rows.add({
        'lat': p.lat,
        'lon': p.lon,
        'ele': p.elevationM.isNaN ? null : p.elevationM,
        't': t == null || t.isNaN ? null : t,
        'dist': p.distanceM,
        'wc': codes[i],
      });
    }
    stdout.writeln(
      jsonEncode({
        'file': file.path.split('/').last,
        'points': track.length,
        'km': total / 1000,
        'samples': rows,
      }),
    );
  }
}
