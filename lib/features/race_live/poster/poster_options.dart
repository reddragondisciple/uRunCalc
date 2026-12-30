/// Варианты оформления экрана итогов: расположение данных и формат кадра.
library;

import 'dart:ui' show Size;

import '../../../core/app_strings.dart';

/// Куда ставим выбранные показатели.
enum PosterStyle { top, bottom, edges }

/// Формат кадра. «Экран» следует пропорциям текущего устройства.
enum PosterAspectPreset { screen, ratio45, ratio916, ratio11 }

double posterAspectRatio(PosterAspectPreset preset, Size screenSize) {
  final safeScreen = screenSize.width > 0 && screenSize.height > 0
      ? screenSize.width / screenSize.height
      : 9 / 16;
  return switch (preset) {
    PosterAspectPreset.screen => safeScreen,
    PosterAspectPreset.ratio45 => 4 / 5,
    PosterAspectPreset.ratio916 => 9 / 16,
    PosterAspectPreset.ratio11 => 1,
  };
}

String posterStyleLabel(PosterStyle style) => switch (style) {
  PosterStyle.top => AppStrings.raceLivePosterStyleTop,
  PosterStyle.bottom => AppStrings.raceLivePosterStyleBottom,
  PosterStyle.edges => AppStrings.raceLivePosterStyleEdges,
};

String posterAspectLabel(PosterAspectPreset preset) => switch (preset) {
  PosterAspectPreset.screen => AppStrings.raceLivePosterFormatScreen,
  PosterAspectPreset.ratio45 => AppStrings.raceLivePosterFormat45,
  PosterAspectPreset.ratio916 => AppStrings.raceLivePosterFormat916,
  PosterAspectPreset.ratio11 => AppStrings.raceLivePosterFormat11,
};

/// Как показывать фотографию в кадре.
enum PosterPhotoMode { fit, cover, frame }

String posterPhotoModeLabel(PosterPhotoMode mode) => switch (mode) {
  PosterPhotoMode.fit => AppStrings.raceLivePosterCropFit,
  PosterPhotoMode.cover => AppStrings.raceLivePosterCropCover,
  PosterPhotoMode.frame => AppStrings.raceLivePosterCropFrame,
};

String posterPhotoModeHint(PosterPhotoMode mode) => switch (mode) {
  PosterPhotoMode.fit => AppStrings.raceLivePosterCropFitHint,
  PosterPhotoMode.cover => AppStrings.raceLivePosterCropCoverHint,
  PosterPhotoMode.frame => AppStrings.raceLivePosterCropFrameHint,
};
