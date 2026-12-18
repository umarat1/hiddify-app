import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:hiddify/features/home/model/cloud_glass_wallpaper.dart';
import 'package:hiddify/features/home/widget/cloud_glass_home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Copies a gallery image into app storage so it survives cache cleanup.
Future<String> persistCloudGlassCustomWallpaper(String sourcePath) async {
  final dir = await getApplicationSupportDirectory();
  final folder = Directory('${dir.path}/cloud_glass_wallpapers');
  if (!folder.existsSync()) folder.createSync(recursive: true);
  final dot = sourcePath.lastIndexOf('.');
  final ext = dot >= 0 && sourcePath.length - dot <= 5 ? sourcePath.substring(dot).toLowerCase() : '.jpg';
  final target = '${folder.path}/custom_${DateTime.now().millisecondsSinceEpoch}$ext';
  await File(sourcePath).copy(target);
  // Drop older custom copies.
  for (final f in folder.listSync()) {
    if (f is File && f.path != target) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
  }
  return target;
}

/// Opens the dark frosted-glass wallpaper picker bottom sheet.
Future<void> showCloudGlassWallpaperSheet(
  BuildContext context, {
  required String Function() current,
  required ValueChanged<String> onSelected,
  required CloudGlassStrings strings,
  required bool ru,
  Future<String?> Function()? pickGalleryImage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => CloudGlassWallpaperSheet(
      initial: current(),
      onSelected: onSelected,
      strings: strings,
      ru: ru,
      pickGalleryImage: pickGalleryImage ?? _pickFromGallery,
    ),
  );
}

Future<String?> _pickFromGallery() async {
  final picked = await FilePicker.pickFile(type: FileType.image);
  final path = picked?.path;
  if (path == null) return null;
  return persistCloudGlassCustomWallpaper(path);
}

class CloudGlassWallpaperSheet extends StatefulWidget {
  const CloudGlassWallpaperSheet({
    super.key,
    required this.initial,
    required this.onSelected,
    required this.strings,
    required this.ru,
    required this.pickGalleryImage,
  });

  final String initial;
  final ValueChanged<String> onSelected;
  final CloudGlassStrings strings;
  final bool ru;
  final Future<String?> Function() pickGalleryImage;

  @override
  State<CloudGlassWallpaperSheet> createState() => _CloudGlassWallpaperSheetState();
}

class _CloudGlassWallpaperSheetState extends State<CloudGlassWallpaperSheet> {
  late String _selected = CloudGlassWallpaper.normalize(widget.initial);
  bool _picking = false;

  void _select(String value) {
    setState(() => _selected = value);
    widget.onSelected(value);
  }

  Future<void> _pickGallery() async {
    setState(() => _picking = true);
    try {
      final path = await widget.pickGalleryImage();
      if (path != null && mounted) _select(CloudGlassWallpaper.custom(path));
    } catch (_) {
      // Picker cancelled or failed: keep the current wallpaper.
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = CloudGlassPalette.of(Brightness.dark);
    final custom = CloudGlassWallpaper.isCustom(_selected);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          key: const ValueKey('cloud_glass_wallpaper_sheet'),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xe6121a2a), Color(0xe61e2a42)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    widget.strings.wallpaperTitle,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: palette.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 190,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: CloudGlassWallpaper.presets.length + (custom ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        if (index == CloudGlassWallpaper.presets.length) {
                          return _WallpaperThumb(
                            id: 'custom',
                            label: widget.strings.wallpaperFromGallery,
                            selected: true,
                            palette: palette,
                            onTap: () {},
                            child: Image.file(
                              File(CloudGlassWallpaper.customPath(_selected)!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => CustomPaint(painter: CloudGlassPainter(palette: palette)),
                            ),
                          );
                        }
                        final id = CloudGlassWallpaper.presets[index];
                        final asset = CloudGlassWallpaper.assetFor(id);
                        return _WallpaperThumb(
                          id: id,
                          label: CloudGlassWallpaper.label(id, ru: widget.ru),
                          selected: _selected == id,
                          palette: palette,
                          onTap: () => _select(id),
                          child: asset == null
                              ? CustomPaint(painter: CloudGlassPainter(palette: palette))
                              : Image.asset(asset, fit: BoxFit.cover, cacheWidth: 240),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    key: const ValueKey('cloud_glass_wallpaper_gallery_button'),
                    onPressed: _picking ? null : _pickGallery,
                    icon: _picking
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.photo_library_outlined),
                    label: Text(widget.strings.wallpaperFromGallery),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: custom ? const Color(0xffd6f7ff) : palette.textPrimary,
                      backgroundColor: custom
                          ? const Color(0xff6fd8ee).withValues(alpha: 0.22)
                          : const Color(0xff22304a).withValues(alpha: 0.55),
                      side: BorderSide(color: custom ? const Color(0xff8fe3f2) : Colors.white.withValues(alpha: 0.18)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WallpaperThumb extends StatelessWidget {
  const _WallpaperThumb({
    required this.id,
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
    required this.child,
  });

  final String id;
  final String label;
  final bool selected;
  final CloudGlassPalette palette;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final border = selected ? const Color(0xff8fe3f2) : Colors.white.withValues(alpha: 0.16);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: ValueKey('cloud_glass_wallpaper_option_$id'),
        onTap: onTap,
        child: SizedBox(
          width: 104,
          child: Column(
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border, width: selected ? 2.2 : 1),
                    boxShadow: selected ? [BoxShadow(color: border.withValues(alpha: 0.4), blurRadius: 14)] : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child,
                        if (selected)
                          const Positioned(
                            top: 6,
                            right: 6,
                            child: Icon(Icons.check_circle_rounded, size: 20, color: Color(0xff8fe3f2)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? const Color(0xffd6f7ff) : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
