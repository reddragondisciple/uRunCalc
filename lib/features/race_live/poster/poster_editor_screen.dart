/// Редактор экрана итогов: фон-фото или карта, показатели, стиль и режим
/// скриншота без элементов управления.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_strings.dart';
import '../../../theme/app_colors.dart';
import '../../map/map_basemap.dart';
import 'poster_canvas.dart';
import 'poster_data.dart';
import 'poster_map_background.dart';
import 'poster_options.dart';
import 'poster_photo.dart';
import 'poster_photo_background.dart';
import 'poster_photo_math.dart';
import 'poster_photo_picker.dart';
import 'poster_track.dart';
import 'poster_track_loader.dart';

/// Подмена сетевого слоя тайлов в тестах.
typedef PosterTileProviderBuilder = TileProvider Function(MapBasemap basemap);

enum _PosterBackground { photo, map }

class PosterEditorScreen extends StatefulWidget {
  const PosterEditorScreen({
    super.key,
    required this.data,
    this.personalTrackId,
    this.trackLoader,
    this.pickPhoto,
    this.tileProviderBuilder,
  });

  final PosterData data;
  final String? personalTrackId;
  final PosterTrackLoader? trackLoader;
  final PosterPhotoPick? pickPhoto;
  final PosterTileProviderBuilder? tileProviderBuilder;

  @override
  State<PosterEditorScreen> createState() => _PosterEditorScreenState();
}

class _PosterEditorScreenState extends State<PosterEditorScreen> {
  late final Set<PosterField> _selected;
  PosterStyle _style = PosterStyle.bottom;
  PosterAspectPreset _aspectPreset = PosterAspectPreset.screen;
  _PosterBackground? _background;
  bool _backgroundTouched = false;
  bool _trackLoading = true;
  PosterTrackSource? _trackSource;
  PosterPhotoData? _photo;
  bool _photoBusy = false;
  String? _photoError;
  PosterPhotoMode _photoMode = PosterPhotoMode.fit;
  PosterCropState _crop = PosterCropState.identity;
  MapBasemap _basemap = MapBasemap.cyclOsm;
  bool _clean = false;
  Size _canvasSize = const Size(360, 640);

  final MapController _mapController = MapController();

  /// Отдельный контроллер для полноэкранного режима: карта пересоздаётся, и
  /// одному контроллеру нельзя одновременно жить в двух деревьях.
  final MapController _cleanMapController = MapController();
  final Map<MapBasemap, TileProvider> _tileProviders = {};
  LatLng? _cameraCenter;
  double? _cameraZoom;
  double _cameraRotation = 0;

  @override
  void initState() {
    super.initState();
    _selected = posterDefaultFields(widget.data).take(posterMaxFields).toSet();
    unawaited(_loadTrack());
  }

  @override
  void dispose() {
    if (_clean) _setSystemUi(false);
    for (final provider in _tileProviders.values) {
      provider.dispose();
    }
    _mapController.dispose();
    _cleanMapController.dispose();
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _loadTrack() async {
    PosterTrackSource? source;
    try {
      final loader = widget.trackLoader ?? PosterTrackLoader();
      source = await loader.load(
        personalTrackId: widget.personalTrackId,
        eventName: widget.data.eventName,
        distanceName: widget.data.distanceName,
      );
    } catch (_) {
      source = null;
    }
    if (!mounted) return;
    setState(() {
      _trackSource = source;
      _trackLoading = false;
      if (!_backgroundTouched) {
        _background = source == null ? null : _PosterBackground.map;
      }
    });
  }

  Future<void> _pickPhoto() async {
    if (_photoBusy) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    Uint8List? bytes;
    try {
      final picker = widget.pickPhoto ?? GalleryPhotoPicker.pick;
      bytes = await picker();
    } on GalleryPhotoTooLargeException {
      if (!mounted) return;
      setState(() {
        _photoBusy = false;
        _photoError = AppStrings.raceLivePosterPhotoTooLarge;
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _photoBusy = false;
        _photoError = AppStrings.raceLivePosterPhotoPickFailed;
      });
      return;
    }
    if (bytes == null) {
      if (mounted) setState(() => _photoBusy = false);
      return;
    }
    PosterPhotoData photo;
    try {
      photo = await decodePosterPhoto(bytes);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _photoBusy = false;
        _photoError = AppStrings.raceLivePosterPhotoReadFailed;
      });
      return;
    }
    if (!mounted) {
      photo.dispose();
      return;
    }
    final previous = _photo;
    setState(() {
      _photo = photo;
      _photoBusy = false;
      _photoError = null;
      _photoMode = PosterPhotoMode.fit;
      _crop = PosterCropState.identity;
      _background = _PosterBackground.photo;
      _backgroundTouched = true;
    });
    previous?.dispose();
  }

  void _chooseBackground(_PosterBackground background) {
    if (background == _PosterBackground.map && _trackSource == null) return;
    if (background == _PosterBackground.photo && _photo == null) {
      unawaited(_pickPhoto());
      return;
    }
    setState(() {
      _background = background;
      _backgroundTouched = true;
    });
  }

  void _setPhotoMode(PosterPhotoMode mode) {
    setState(() {
      _photoMode = mode;
      _crop = PosterCropState.identity;
    });
  }

  void _setStyle(PosterStyle style) {
    if (style == _style) return;
    setState(() => _style = style);
    _refitAfterLayout();
  }

  void _setAspect(PosterAspectPreset aspect) {
    if (aspect == _aspectPreset) return;
    setState(() => _aspectPreset = aspect);
    _refitAfterLayout();
  }

  void _setBasemap(MapBasemap basemap) {
    if (basemap.id == _basemap.id) return;
    setState(() => _basemap = basemap);
  }

  void _toggleField(PosterField field) {
    setState(() {
      if (_selected.contains(field)) {
        _selected.remove(field);
      } else if (_selected.length < posterMaxFields) {
        _selected.add(field);
      }
    });
  }

  void _refitAfterLayout() {
    if (_background != _PosterBackground.map || _trackSource == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitTrack();
    });
  }

  void _rememberCamera(MapCamera camera) {
    _cameraCenter = camera.center;
    _cameraZoom = camera.zoom;
    _cameraRotation = camera.rotation;
  }

  void _captureCamera() {
    try {
      final controller = _clean ? _cleanMapController : _mapController;
      _rememberCamera(controller.camera);
    } catch (_) {
      // Карта ещё не построена — оставляем последние известные значения.
    }
  }

  void _fitTrack() {
    final source = _trackSource;
    if (source == null || _background != _PosterBackground.map) return;
    final bounds = source.geometry.bounds;
    if (bounds == null || !bounds.isValid) return;
    try {
      if (bounds.hasArea) {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds(
              LatLng(bounds.south, bounds.west),
              LatLng(bounds.north, bounds.east),
            ),
            padding: _mapPaddingForStyle(_canvasSize, _style),
            maxZoom: 16,
          ),
        );
      } else {
        _mapController.move(LatLng(bounds.centerLat, bounds.centerLon), 14);
      }
    } catch (_) {
      // Карта ещё не готова; повторное нажатие сработает после отрисовки.
    }
  }

  void _zoomBy(double delta) {
    try {
      final camera = _mapController.camera;
      _mapController.move(
        camera.center,
        (camera.zoom + delta).clamp(1.0, 20.0),
      );
    } catch (_) {
      // Карта ещё не готова.
    }
  }

  void _rotateBy(double delta) {
    try {
      _mapController.rotate(_mapController.camera.rotation + delta);
    } catch (_) {
      // Карта ещё не готова.
    }
  }

  void _resetRotation() {
    try {
      _mapController.rotate(0);
    } catch (_) {
      // Карта ещё не готова.
    }
  }

  void _enterClean() {
    if (_clean || _background == null) return;
    _captureCamera();
    setState(() => _clean = true);
    _setSystemUi(true);
  }

  void _exitClean() {
    if (!_clean) return;
    _captureCamera();
    setState(() => _clean = false);
    _setSystemUi(false);
  }

  void _setSystemUi(bool clean) {
    if (kIsWeb) return;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        clean ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  TileProvider? _tileProviderFor(MapBasemap basemap) {
    if (!basemap.hasTiles) return null;
    return _tileProviders.putIfAbsent(basemap, () {
      final builder = widget.tileProviderBuilder;
      if (builder != null) return builder(basemap);
      return createPosterNetworkTileProvider();
    });
  }

  String get _attribution {
    if (_background != _PosterBackground.map || _trackSource == null) {
      return '';
    }
    return _basemap.hasTiles ? _basemap.attribution : '';
  }

  bool get _canPrepare => _background != null;

  @override
  Widget build(BuildContext context) {
    final aspect = posterAspectRatio(_aspectPreset, MediaQuery.sizeOf(context));
    return PopScope(
      canPop: !_clean,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _clean) _exitClean();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _clean
            ? null
            : AppBar(
                title: const Text(AppStrings.raceLivePosterTitle),
                actions: [
                  IconButton(
                    key: const ValueKey('poster-prepare-action'),
                    onPressed: _canPrepare ? _enterClean : null,
                    tooltip: AppStrings.raceLivePosterPrepare,
                    icon: const Icon(Icons.fullscreen),
                  ),
                ],
              ),
        body: _clean ? _buildClean(aspect) : _buildEditor(context, aspect),
      ),
    );
  }

  Widget _buildClean(double aspect) {
    return GestureDetector(
      key: const ValueKey('poster-clean-view'),
      behavior: HitTestBehavior.opaque,
      onTap: _exitClean,
      child: ColoredBox(
        color: Colors.black,
        child: AbsorbPointer(
          child: SizedBox.expand(
            child: Center(
              child: AspectRatio(
                aspectRatio: aspect,
                child: _buildCanvas(interactive: false),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditor(BuildContext context, double aspect) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= 760 &&
            constraints.maxWidth > constraints.maxHeight;
        final preview = _buildPreview(aspect);
        final controls = _buildControls();
        if (wide) {
          return Row(
            children: [
              Expanded(child: preview),
              SizedBox(width: 360, child: controls),
            ],
          );
        }
        final controlsHeight = (constraints.maxHeight * 0.46).clamp(
          250.0,
          430.0,
        );
        return Column(
          children: [
            Expanded(child: preview),
            SizedBox(height: controlsHeight, child: controls),
          ],
        );
      },
    );
  }

  Widget _buildPreview(double aspect) {
    return ColoredBox(
      color: const Color(0xFF0B0B0C),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = math.max(1.0, constraints.maxWidth - 24);
          final availableHeight = math.max(1.0, constraints.maxHeight - 24);
          var width = availableWidth;
          var height = width / aspect;
          if (height > availableHeight) {
            height = availableHeight;
            width = height * aspect;
          }
          _canvasSize = Size(width, height);
          return Center(
            child: SizedBox(
              width: width,
              height: height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white12),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 16,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: _buildCanvas(interactive: true),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCanvas({required bool interactive}) {
    return PosterCanvas(
      data: widget.data,
      selectedFields: _selected,
      style: _style,
      background: _buildBackground(interactive: interactive),
      attribution: _attribution,
    );
  }

  Widget _buildBackground({required bool interactive}) {
    switch (_background) {
      case _PosterBackground.map:
        final source = _trackSource;
        if (source == null) return _buildPlaceholder();
        final map = PosterMapBackground(
          geometry: source.geometry,
          mapController: _clean ? _cleanMapController : _mapController,
          basemap: _basemap,
          tileProvider: _tileProviderFor(_basemap),
          interactive: interactive,
          initialCenter: _cameraCenter,
          initialZoom: _cameraZoom,
          initialRotation: _cameraRotation,
          initialFitPadding: _mapPaddingForStyle(_canvasSize, _style),
          onCameraChanged: _rememberCamera,
          tileColorFilter: posterMapMuteFilter,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            map,
            const IgnorePointer(child: ColoredBox(color: Color(0x26000000))),
          ],
        );
      case _PosterBackground.photo:
        final photo = _photo;
        if (photo == null) return _buildPlaceholder();
        return PosterPhotoBackground(
          key: const ValueKey('poster-photo'),
          photo: photo,
          mode: _photoMode,
          crop: _crop,
          interactive: interactive,
          onCropChanged: (next) {
            if (mounted) setState(() => _crop = next);
          },
        );
      case null:
        return _buildPlaceholder();
    }
  }

  Widget _buildPlaceholder() {
    return ColoredBox(
      key: const ValueKey('poster-placeholder'),
      color: const Color(0xFF17191D),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.photo_camera_outlined,
                size: 36,
                color: Colors.white30,
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.raceLivePosterNoBackground,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Material(
      color: AppColors.surface,
      child: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: AppStrings.raceLivePosterBackgroundTab),
                Tab(text: AppStrings.raceLivePosterDataTab),
                Tab(text: AppStrings.raceLivePosterViewTab),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildBackgroundTab(),
                  _buildDataTab(),
                  _buildViewTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackgroundTab() {
    final selected = _background;
    final mapSelected = selected == _PosterBackground.map;
    final photoSelected = selected == _PosterBackground.photo;
    return ListView(
      key: const ValueKey('poster-background-list'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const ValueKey('poster-bg-photo'),
              avatar: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text(AppStrings.raceLivePosterPhoto),
              selected: photoSelected,
              onSelected: _photoBusy
                  ? null
                  : (_) => _chooseBackground(_PosterBackground.photo),
            ),
            ChoiceChip(
              key: const ValueKey('poster-bg-map'),
              avatar: const Icon(Icons.map_outlined, size: 18),
              label: const Text(AppStrings.raceLivePosterMap),
              selected: mapSelected,
              onSelected: _trackSource == null
                  ? null
                  : (_) => _chooseBackground(_PosterBackground.map),
            ),
          ],
        ),
        if (_photoBusy) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_photoError != null) ...[
          const SizedBox(height: 8),
          Text(
            _photoError!,
            key: const ValueKey('poster-photo-error'),
            style: const TextStyle(color: AppColors.danger, fontSize: 12),
          ),
        ],
        if (_trackLoading && _trackSource == null) ...[
          const SizedBox(height: 12),
          const Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Text(
                AppStrings.raceLivePosterTrackLoading,
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
        ],
        if (photoSelected && _photo != null) ...[
          const SizedBox(height: 14),
          _buildPhotoControls(),
        ],
        if (mapSelected && _trackSource != null) ...[
          const SizedBox(height: 14),
          _buildMapControls(),
        ],
        if (!_trackLoading &&
            _trackSource == null &&
            !photoSelected &&
            selected == null) ...[
          const SizedBox(height: 12),
          Text(
            widget.personalTrackId == null
                ? AppStrings.raceLivePosterNoTrack
                : AppStrings.raceLivePosterTrackNoGeometry,
            key: const ValueKey('poster-no-track'),
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('poster-pick-photo-empty'),
              onPressed: _photoBusy ? null : _pickPhoto,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text(AppStrings.raceLivePosterPickPhoto),
            ),
          ),
        ],
        if (photoSelected && _photo != null) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('poster-pick-photo'),
              onPressed: _photoBusy ? null : _pickPhoto,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text(AppStrings.raceLivePosterChangePhoto),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPhotoControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in PosterPhotoMode.values)
              ChoiceChip(
                key: ValueKey('poster-crop-${mode.name}'),
                label: Text(posterPhotoModeLabel(mode)),
                selected: _photoMode == mode,
                onSelected: (_) => _setPhotoMode(mode),
              ),
          ],
        ),
        if (_photoMode == PosterPhotoMode.frame &&
            _crop != PosterCropState.identity) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('poster-crop-reset'),
              onPressed: () => setState(() => _crop = PosterCropState.identity),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text(AppStrings.raceLivePosterCropReset),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          posterPhotoModeHint(_photoMode),
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildMapControls() {
    final source = _trackSource!;
    final sourceLabel = source.origin == PosterTrackOrigin.personal
        ? AppStrings.raceLivePosterPersonalTrack
        : AppStrings.raceLivePosterOfficialTrack;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          sourceLabel,
          key: const ValueKey('poster-track-source'),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.accent,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          AppStrings.raceLivePosterBasemap,
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final basemap in MapBasemap.values)
              ChoiceChip(
                key: ValueKey('poster-basemap-${basemap.id}'),
                label: Text(basemap.label),
                selected: _basemap.id == basemap.id,
                onSelected: (_) => _setBasemap(basemap),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('poster-fit-track'),
              onPressed: _fitTrack,
              icon: const Icon(Icons.fit_screen, size: 18),
              label: const Text(AppStrings.raceLivePosterFitTrack),
            ),
            IconButton(
              key: const ValueKey('poster-zoom-in'),
              onPressed: () => _zoomBy(1),
              tooltip: AppStrings.raceLivePosterZoomIn,
              icon: const Icon(Icons.add),
            ),
            IconButton(
              key: const ValueKey('poster-zoom-out'),
              onPressed: () => _zoomBy(-1),
              tooltip: AppStrings.raceLivePosterZoomOut,
              icon: const Icon(Icons.remove),
            ),
            IconButton(
              key: const ValueKey('poster-rotate-left'),
              onPressed: () => _rotateBy(-15),
              tooltip: AppStrings.raceLivePosterRotateLeft,
              icon: const Icon(Icons.rotate_left),
            ),
            IconButton(
              key: const ValueKey('poster-rotate-right'),
              onPressed: () => _rotateBy(15),
              tooltip: AppStrings.raceLivePosterRotateRight,
              icon: const Icon(Icons.rotate_right),
            ),
            IconButton(
              key: const ValueKey('poster-reset-rotation'),
              onPressed: _resetRotation,
              tooltip: AppStrings.raceLivePosterResetRotation,
              icon: const Icon(Icons.explore_off_outlined),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          AppStrings.raceLivePosterMapHint,
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _buildDataTab() {
    final valueByField = {
      for (final field in PosterField.values)
        field: posterFieldValue(field, widget.data),
    };
    final atLimit = _selected.length >= posterMaxFields;
    return ListView(
      key: const ValueKey('poster-data-list'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
      children: [
        if (atLimit)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              AppStrings.raceLivePosterMaxFieldsHint,
              key: ValueKey('poster-fields-limit'),
              style: TextStyle(fontSize: 11, color: AppColors.warning),
            ),
          ),
        for (final group in PosterFieldGroup.values) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text(
              posterFieldGroupLabel(group),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white70,
              ),
            ),
          ),
          for (final field in PosterField.values)
            if (field.group == group)
              _fieldTile(field, valueByField[field], atLimit),
        ],
      ],
    );
  }

  Widget _fieldTile(PosterField field, String? value, bool atLimit) {
    final available = value != null;
    final checked = _selected.contains(field);
    final enabled = available && (checked || !atLimit);
    return CheckboxListTile(
      key: ValueKey('poster-field-${field.name}'),
      value: checked,
      onChanged: enabled ? (_) => _toggleField(field) : null,
      title: Text(posterFieldLabel(field)),
      subtitle: Text(
        available ? value : AppStrings.raceLivePosterNoValue,
        style: TextStyle(
          fontSize: 12,
          color: available ? Colors.white60 : Colors.white38,
        ),
      ),
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
    );
  }

  Widget _buildViewTab() {
    return ListView(
      key: const ValueKey('poster-view-list'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      children: [
        const Text(
          AppStrings.raceLivePosterStyleTitle,
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final style in PosterStyle.values)
              ChoiceChip(
                key: ValueKey('poster-style-${style.name}'),
                label: Text(posterStyleLabel(style)),
                selected: _style == style,
                onSelected: (_) => _setStyle(style),
              ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          AppStrings.raceLivePosterFormatTitle,
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in PosterAspectPreset.values)
              ChoiceChip(
                key: ValueKey('poster-aspect-${preset.name}'),
                label: Text(posterAspectLabel(preset)),
                selected: _aspectPreset == preset,
                onSelected: (_) => _setAspect(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('poster-prepare'),
          onPressed: _canPrepare ? _enterClean : null,
          icon: const Icon(Icons.fullscreen),
          label: const Text(AppStrings.raceLivePosterPrepare),
        ),
        const SizedBox(height: 6),
        const Text(
          AppStrings.raceLivePosterPrepareHint,
          style: TextStyle(fontSize: 12, color: Colors.white60),
        ),
      ],
    );
  }
}

EdgeInsets _mapPaddingForStyle(Size canvas, PosterStyle style) {
  final horizontal = math.max(24.0, canvas.width * 0.09);
  return switch (style) {
    PosterStyle.top => EdgeInsets.fromLTRB(
      horizontal,
      canvas.height * 0.38,
      horizontal,
      canvas.height * 0.08,
    ),
    PosterStyle.bottom => EdgeInsets.fromLTRB(
      horizontal,
      canvas.height * 0.08,
      horizontal,
      canvas.height * 0.40,
    ),
    PosterStyle.edges => EdgeInsets.fromLTRB(
      horizontal,
      canvas.height * 0.20,
      horizontal,
      canvas.height * 0.25,
    ),
  };
}
