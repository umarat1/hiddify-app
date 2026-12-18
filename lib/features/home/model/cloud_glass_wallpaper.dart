import 'package:hiddify/core/utils/preferences_utils.dart';

/// Background wallpaper selection for the Cloud Glass home screen.
///
/// Stored values: [defaultCloud], one of the bundled photo preset ids, or
/// `custom:<absolute local file path>` for an image picked from the gallery.
abstract final class CloudGlassWallpaper {
  static const defaultCloud = 'default_cloud';
  static const twilightClouds = 'twilight_clouds';
  static const nordicAurora = 'nordic_aurora';
  static const liquidGlass = 'liquid_glass';
  static const alpineMist = 'alpine_mist';
  static const customPrefix = 'custom:';

  /// Bundled photo presets in picker order (after the default gradient).
  static const photoPresets = <String>[twilightClouds, nordicAurora, liquidGlass, alpineMist];

  /// All built-in choices in picker order.
  static const presets = <String>[defaultCloud, ...photoPresets];

  static const _assets = <String, String>{
    twilightClouds: 'assets/images/wallpapers/twilight_clouds.jpg',
    nordicAurora: 'assets/images/wallpapers/nordic_aurora.jpg',
    liquidGlass: 'assets/images/wallpapers/liquid_glass.jpg',
    alpineMist: 'assets/images/wallpapers/alpine_mist.jpg',
  };

  /// Asset path of a bundled photo preset, or null for the default/custom.
  static String? assetFor(String value) => _assets[value];

  static bool isCustom(String value) => value.startsWith(customPrefix) && value.length > customPrefix.length;

  static String? customPath(String value) => isCustom(value) ? value.substring(customPrefix.length) : null;

  static String custom(String path) => '$customPrefix$path';

  /// Normalizes unknown/corrupt stored values back to the default gradient.
  static String normalize(String value) {
    if (presets.contains(value) || isCustom(value)) return value;
    return defaultCloud;
  }

  static String label(String value, {required bool ru}) {
    if (isCustom(value)) return ru ? 'Из галереи' : 'From gallery';
    return switch (value) {
      twilightClouds => ru ? 'Ночные облака' : 'Twilight Clouds',
      nordicAurora => ru ? 'Северное сияние' : 'Nordic Aurora',
      liquidGlass => ru ? 'Жидкое стекло' : 'Liquid Glass',
      alpineMist => ru ? 'Горный туман' : 'Alpine Mist',
      _ => ru ? 'Cloud Glass' : 'Cloud Glass',
    };
  }
}

/// Persisted Cloud Glass wallpaper choice.
final cloudGlassWallpaperProvider = PreferencesNotifier.create<String, String>(
  'cloud_glass_wallpaper',
  CloudGlassWallpaper.defaultCloud,
);
