import 'package:flutter/material.dart';

import 'features/calculator/calculator_page.dart';
import 'features/tour/tour_config.dart';
import 'features/tour/tour_overlay.dart';
import 'theme/app_colors.dart';

export 'features/gpx/track_parse_async.dart' show debugParseTrackSynchronously;
export 'features/map/track_map_screen.dart' show debugMapTileCacheOverride;
export 'features/tour/tour_config.dart' show debugUltraTourGpxContent;
export 'features/pace/pace_view.dart'
    show
        debugEnvironmentServiceOverride,
        debugPaceStateLoaderOverride,
        debugTrackFileStoreOverride,
        debugUltraTourAutostart;

void main() {
  ultraTourAutostartEnabled = true;
  runApp(const CalculatorApp());
}

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'uRunCalc',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: Brightness.dark,
        ),
      ),
      builder: (context, child) =>
          TourHost(child: child ?? const SizedBox.shrink()),
      home: const CalculatorPage(),
    );
  }
}
