import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/app_log.dart';
import 'core/app_reload.dart';
import 'core/log_file.dart';
import 'features/calculator/calculator_page.dart';
import 'features/pace/environment_disk_cache.dart';
import 'features/pace/race_time.dart';
import 'features/tour/tour_config.dart';
import 'features/tour/tour_overlay.dart';
import 'theme/app_colors.dart';
import 'widgets/app_error_view.dart';

export 'features/gpx/track_parse_async.dart' show debugParseTrackSynchronously;
export 'features/map/track_map_screen.dart' show debugMapTileCacheOverride;
export 'features/tour/tour_config.dart'
    show debugUltraTourEnvironmentJson, debugUltraTourGpxContent;
export 'features/pace/pace_view.dart'
    show
        debugElevationLookupOverride,
        debugEnvironmentServiceOverride,
        debugPaceStateLoaderOverride,
        debugTrackFileStoreOverride,
        debugUltraTourAutostart;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _installErrorHandlers();
  ultraTourAutostartEnabled = true;
  // Каталог кэша окружения задаём до первого расчёта: `path_provider` не
  // должен вызываться из сетевого сервиса, иначе старт зависит от плагина.
  if (!kIsWeb) {
    try {
      final support = await getApplicationSupportDirectory();
      configureLogFile('${support.path}/logs');
      configureEnvironmentDiskCacheRoot(
        '${support.path}/environment_network_cache',
      );
    } catch (error) {
      debugPrint('uRunCalc: диск-кэш окружения выключен: $error');
      configureLogFile(null);
    }
  }
  ensureTimeZones();
  AppLog.info('uRunCalc запущен: ${kIsWeb ? 'web' : 'нативное приложение'}');
  runApp(const CalculatorApp());
}

/// Ловит ошибки Flutter и асинхронные исключения, пишет их в журнал и
/// заменяет серый экран на понятный [AppErrorView].
void _installErrorHandlers() {
  final previousDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    previousDebugPrint(message, wrapWidth: wrapWidth);
    if (message != null && message.isNotEmpty) AppLog.debug(message);
  };

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLog.error('FlutterError: ${details.exceptionAsString()}', details.stack);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    AppLog.error('Unhandled: $error', stack);
    return true;
  };

  ErrorWidget.builder = (details) => AppErrorView(details: details);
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
      home: ValueListenableBuilder<int>(
        valueListenable: AppReload.instance.revision,
        builder: (context, revision, _) =>
            CalculatorPage(key: ValueKey<int>(revision)),
      ),
    );
  }
}
