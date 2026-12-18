import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/home/model/cloud_glass_wallpaper.dart';
import 'package:hiddify/features/home/widget/cloud_glass_home.dart';
import 'package:hiddify/features/home/widget/cloud_glass_wallpaper_sheet.dart';
import 'package:material_ui/material_ui.dart';

Widget _home({String wallpaper = CloudGlassWallpaper.defaultCloud, VoidCallback? onOpenWallpaper}) {
  return MaterialApp(
    theme: ThemeData.dark(),
    locale: const Locale('ru'),
    home: CloudGlassHome(
      strings: CloudGlassStrings.forLocale(const Locale('ru')),
      profiles: const [],
      activeId: null,
      connected: false,
      busy: false,
      autoTest: false,
      mtsBsEnabled: false,
      wallpaper: wallpaper,
      onOpenWallpaper: onOpenWallpaper,
      onToggle: (_) {},
      onToggleMtsBs: () {},
      onAutoTest: (_) {},
      onSelect: (_) {},
      onTestActive: () {},
      onAdd: () {},
      onSettings: () {},
    ),
  );
}

void main() {
  group('CloudGlassWallpaper model', () {
    test('maps presets to bundled assets and normalizes unknown values', () {
      expect(CloudGlassWallpaper.presets, hasLength(5));
      for (final id in CloudGlassWallpaper.photoPresets) {
        expect(CloudGlassWallpaper.assetFor(id), 'assets/images/wallpapers/$id.jpg');
      }
      expect(CloudGlassWallpaper.assetFor(CloudGlassWallpaper.defaultCloud), isNull);
      expect(CloudGlassWallpaper.normalize('bogus'), CloudGlassWallpaper.defaultCloud);
      expect(CloudGlassWallpaper.normalize('custom:'), CloudGlassWallpaper.defaultCloud);
      final custom = CloudGlassWallpaper.custom('/tmp/a.jpg');
      expect(CloudGlassWallpaper.isCustom(custom), isTrue);
      expect(CloudGlassWallpaper.customPath(custom), '/tmp/a.jpg');
      expect(CloudGlassWallpaper.label(CloudGlassWallpaper.nordicAurora, ru: true), 'Северное сияние');
      expect(CloudGlassWallpaper.label(CloudGlassWallpaper.twilightClouds, ru: false), 'Twilight Clouds');
    });
  });

  group('CloudGlassBackground', () {
    testWidgets('default renders the painted gradient without scrim', (tester) async {
      await tester.pumpWidget(_home());
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_default_cloud')), findsOneWidget);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_scrim')), findsNothing);
    });

    for (final id in CloudGlassWallpaper.photoPresets) {
      testWidgets('photo preset $id renders asset image with scrim', (tester) async {
        await tester.pumpWidget(_home(wallpaper: id));
        await tester.pump();
        final image = tester.widget<Image>(find.byKey(ValueKey('cloud_glass_wallpaper_$id')));
        expect((image.image as AssetImage).assetName, 'assets/images/wallpapers/$id.jpg');
        expect(image.fit, BoxFit.cover);
        expect(find.byKey(const ValueKey('cloud_glass_wallpaper_scrim')), findsOneWidget);
      });
    }

    testWidgets('missing custom file falls back to the default gradient', (tester) async {
      await tester.pumpWidget(_home(wallpaper: 'custom:/nonexistent/wallpaper.jpg'));
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_default_cloud')), findsOneWidget);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_scrim')), findsNothing);
    });
  });

  group('Wallpaper picker', () {
    testWidgets('button opens sheet with 5 presets and switches instantly', (tester) async {
      var selected = CloudGlassWallpaper.defaultCloud;
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: StatefulBuilder(
            builder: (context, setState) => CloudGlassHome(
              strings: CloudGlassStrings.forLocale(const Locale('ru')),
              profiles: const [],
              activeId: null,
              connected: false,
              busy: false,
              autoTest: false,
              mtsBsEnabled: false,
              wallpaper: selected,
              onOpenWallpaper: () {
                opened++;
                showCloudGlassWallpaperSheet(
                  context,
                  current: () => selected,
                  onSelected: (v) => setState(() => selected = v),
                  strings: CloudGlassStrings.forLocale(const Locale('ru')),
                  ru: true,
                  pickGalleryImage: () async => null,
                );
              },
              onToggle: (_) {},
              onToggleMtsBs: () {},
              onAutoTest: (_) {},
              onSelect: (_) {},
              onTestActive: () {},
              onAdd: () {},
              onSettings: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('cloud_glass_wallpaper_button')));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_sheet')), findsOneWidget);
      expect(find.text('Фоновые обои'), findsOneWidget);
      for (final id in CloudGlassWallpaper.presets) {
        expect(find.byKey(ValueKey('cloud_glass_wallpaper_option_$id')), findsOneWidget);
      }
      expect(find.text('Ночные облака'), findsOneWidget);
      expect(find.text('Горный туман'), findsOneWidget);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_gallery_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cloud_glass_wallpaper_option_liquid_glass')));
      await tester.pumpAndSettle();
      expect(selected, CloudGlassWallpaper.liquidGlass);
      // Background switched while the sheet is still open.
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_liquid_glass')), findsOneWidget);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_sheet')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cloud_glass_wallpaper_option_default_cloud')));
      await tester.pumpAndSettle();
      expect(selected, CloudGlassWallpaper.defaultCloud);
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_default_cloud')), findsOneWidget);
    });

    testWidgets('button is hidden when no callback is supplied', (tester) async {
      await tester.pumpWidget(_home());
      expect(find.byKey(const ValueKey('cloud_glass_wallpaper_button')), findsNothing);
    });
  });
}
