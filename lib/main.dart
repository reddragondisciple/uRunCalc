import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'features/calculator/calculator_page.dart';
import 'features/pace/environment_disk_cache.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ultraTourAutostartEnabled = true;
  // Каталог кэша окружения задаём до первого расчёта: `path_provider` не
  // должен вызываться из сетевого сервиса, иначе старт зависит от плагина.
  if (!kIsWeb) {
    try {
      final support = await getApplicationSupportDirectory();
      configureEnvironmentDiskCacheRoot(
        '${support.path}/environment_network_cache',
      );
    } catch (error) {
      debugPrint('uRunCalc: диск-кэш окружения выключен: $error');
    }
  }
  runApp(const CalculatorApp());
}

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'uRunCalc',
      debugShowCheckedModeBanner: false,
      // Приложение одноязычное. Локаль важна и для встроенных виджетов:
      // в русском календаре неделя начинается с понедельника.
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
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
