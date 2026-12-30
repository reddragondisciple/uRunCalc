/// Интерактивный фон-карта с треком для экрана итогов.
library;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../map/map_basemap.dart';
import 'poster_track.dart';

/// User-Agent запросов к серверам тайлов.
const String posterMapUserAgent =
    'uRunCalc/2.0 (com.reddragondisciple.uruncalc)';

/// Сетевой провайдер тайлов для фона-карты.
///
/// Карта заголовков должна быть изменяемой: `TileLayer` вызывает для неё
/// `putIfAbsent`, и на `const`-карте это падает с «Cannot modify unmodifiable
/// map» ещё до загрузки тайлов.
NetworkTileProvider createPosterNetworkTileProvider() {
  return NetworkTileProvider(
    headers: <String, String>{'User-Agent': posterMapUserAgent},
  );
}

/// Приглушение растровых тайлов под данные: линия трека остаётся яркой.
const ColorFilter posterMapMuteFilter = ColorFilter.matrix(<double>[
  0.397,
  0.275,
  0.028,
  0,
  0,
  0.082,
  0.590,
  0.028,
  0,
  0,
  0.082,
  0.275,
  0.343,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
]);

class PosterMapBackground extends StatelessWidget {
  const PosterMapBackground({
    super.key,
    required this.geometry,
    required this.mapController,
    required this.basemap,
    required this.tileProvider,
    this.interactive = true,
    this.initialCenter,
    this.initialZoom,
    this.initialRotation = 0,
    this.initialFitPadding,
    this.onCameraChanged,
    this.tileColorFilter,
  });

  final PosterTrackGeometry geometry;
  final MapController mapController;
  final MapBasemap basemap;
  final TileProvider? tileProvider;
  final bool interactive;
  final LatLng? initialCenter;
  final double? initialZoom;
  final double initialRotation;
  final EdgeInsets? initialFitPadding;
  final ValueChanged<MapCamera>? onCameraChanged;

  /// Приглушение только растровых тайлов: линия трека остаётся яркой.
  final ColorFilter? tileColorFilter;

  @override
  Widget build(BuildContext context) {
    final bounds = geometry.bounds;
    final latLngBounds = bounds != null && bounds.isValid
        ? LatLngBounds(
            LatLng(bounds.south, bounds.west),
            LatLng(bounds.north, bounds.east),
          )
        : null;
    final canFit =
        initialCenter == null &&
        bounds != null &&
        bounds.isValid &&
        bounds.hasArea;
    final center =
        initialCenter ??
        (bounds != null && bounds.isValid
            ? LatLng(bounds.centerLat, bounds.centerLon)
            : const LatLng(0, 0));
    final zoom = initialZoom ?? (canFit ? 12 : 14);
    final polylines = <Polyline>[
      for (final segment in geometry.segments)
        if (segment.length >= 2)
          Polyline(
            points: [for (final point in segment) LatLng(point.lat, point.lon)],
            strokeWidth: 4.5,
            color: AppColors.accent,
            borderStrokeWidth: 2.2,
            borderColor: Colors.black.withValues(alpha: 0.72),
          ),
    ];
    final markers = <Marker>[];
    final start = geometry.start;
    final finish = geometry.finish;
    if (start != null) {
      markers.add(
        Marker(
          point: LatLng(start.lat, start.lon),
          width: 15,
          height: 15,
          child: const _TrackEndMarker(color: AppColors.focus),
        ),
      );
    }
    if (finish != null) {
      markers.add(
        Marker(
          point: LatLng(finish.lat, finish.lon),
          width: 15,
          height: 15,
          child: const _TrackEndMarker(color: AppColors.danger),
        ),
      );
    }
    return FlutterMap(
      key: const ValueKey('poster-map'),
      mapController: mapController,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        initialRotation: initialRotation,
        initialCameraFit: canFit
            ? CameraFit.bounds(
                bounds: latLngBounds!,
                padding: initialFitPadding ?? const EdgeInsets.all(28),
                maxZoom: 16,
              )
            : null,
        minZoom: 1,
        maxZoom: 20,
        backgroundColor: const Color(0xFF15171A),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
        ),
        onPositionChanged: (camera, _) => onCameraChanged?.call(camera),
      ),
      children: [
        if (basemap.hasTiles && tileProvider != null)
          if (tileColorFilter == null)
            _buildTileLayer()
          else
            ColorFiltered(
              colorFilter: tileColorFilter!,
              child: _buildTileLayer(),
            ),
        PolylineLayer(polylines: polylines),
        if (markers.isNotEmpty) MarkerLayer(markers: markers),
      ],
    );
  }

  Widget _buildTileLayer() {
    return TileLayer(
      urlTemplate: basemap.urlTemplate,
      subdomains: basemap.subdomains,
      maxNativeZoom: basemap.maxNativeZoom,
      maxZoom: 20,
      userAgentPackageName: 'com.reddragondisciple.uruncalc',
      tileProvider: tileProvider,
    );
  }
}

class _TrackEndMarker extends StatelessWidget {
  const _TrackEndMarker({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 4, spreadRadius: 1),
        ],
      ),
    );
  }
}
