import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/home/notifier/auto_url_test_notifier.dart';
import 'package:hiddify/features/home/widget/cloud_glass_home.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('cloudGlassDelayColor', () {
    for (final brightness in Brightness.values) {
      test('maps <100 green, 100..199 yellow, >=200 red (${brightness.name})', () {
        final palette = CloudGlassPalette.of(brightness);
        expect(cloudGlassDelayColor(42, GlassDelayStatus.measured, palette), palette.delayGreen);
        expect(cloudGlassDelayColor(99, GlassDelayStatus.measured, palette), palette.delayGreen);
        expect(cloudGlassDelayColor(100, GlassDelayStatus.measured, palette), palette.delayYellow);
        expect(cloudGlassDelayColor(199, GlassDelayStatus.measured, palette), palette.delayYellow);
        expect(cloudGlassDelayColor(200, GlassDelayStatus.measured, palette), palette.delayRed);
        expect(cloudGlassDelayColor(null, GlassDelayStatus.timeout, palette), palette.delayRed);
        expect(cloudGlassDelayColor(null, GlassDelayStatus.unknown, palette), palette.textSecondary);
        expect(cloudGlassDelayColor(null, GlassDelayStatus.testing, palette), palette.textSecondary);
      });
    }
  });

  group('CloudGlassHome widget', () {
    testWidgets('renders without AppBar, positions МТС БС below VPN switch, and fires callbacks', (tester) async {
      var toggledVpn = false;
      var toggledMtsBs = false;
      String? selectedId;
      var testedActive = false;
      var added = false;
      var openedSettings = false;
      int? selectedInterval;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('ru'),
          home: CloudGlassHome(
            strings: CloudGlassStrings.forLocale(const Locale('ru')),
            profiles: const [
              GlassProfile(id: 'p1', name: 'Norway Main', delayMs: 65, delayStatus: GlassDelayStatus.measured),
              GlassProfile(id: 'p2', name: 'Turkey Backup', protocolBadge: 'qWDTT'),
            ],
            activeId: 'p1',
            connected: true,
            busy: false,
            autoTest: true,
            mtsBsEnabled: false,
            download: '12.4 MB/s',
            upload: '3.1 MB/s',
            onToggle: (_) => toggledVpn = true,
            onToggleMtsBs: () => toggledMtsBs = true,
            onAutoTest: (_) {},
            onSelect: (id) => selectedId = id,
            onTestActive: () => testedActive = true,
            onAdd: () => added = true,
            onSettings: () => openedSettings = true,
            onIntervalChanged: (sec) => selectedInterval = sec,
          ),
        ),
      );

      // No AppBar on Home.
      expect(find.byType(AppBar), findsNothing);
      // Metrics and URL-test label present.
      expect(find.text('12.4 MB/s'), findsOneWidget);
      expect(find.text('3.1 MB/s'), findsOneWidget);
      expect(find.text('URL-test'), findsOneWidget);
      expect(find.text('65 мс'), findsNWidgets(2));
      expect(find.text('● LIVE'), findsOneWidget);
      expect(find.text('qWDTT'), findsOneWidget);

      // МТС БС toggle is directly below the main VPN switch.
      final switchRect = tester.getRect(find.byKey(const ValueKey('cloud_glass_vpn_switch')));
      final mtsRect = tester.getRect(find.byKey(const ValueKey('mts_bs_toggle')));
      expect(mtsRect.top, greaterThanOrEqualTo(switchRect.bottom));

      await tester.tap(find.byKey(const ValueKey('mts_bs_toggle')));
      expect(toggledMtsBs, isTrue);

      await tester.tap(find.byKey(const ValueKey('cloud_glass_vpn_switch')));
      expect(toggledVpn, isTrue);

      await tester.tap(find.byKey(const ValueKey('auto_test_interval_5')));
      expect(selectedInterval, 5);

      await tester.ensureVisible(find.byKey(const ValueKey('profile_add_button')));
      await tester.tap(find.byKey(const ValueKey('profile_add_button')));
      expect(added, isTrue);

      await tester.scrollUntilVisible(find.text('Turkey Backup'), 150);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turkey Backup'));
      expect(selectedId, 'p2');

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('cloud_glass_test_active_button')));
      await tester.tap(find.byKey(const ValueKey('cloud_glass_test_active_button')));
      expect(testedActive, isTrue);

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byIcon(Icons.settings_outlined));
      await tester.tap(find.byIcon(Icons.settings_outlined));
      expect(openedSettings, isTrue);
    });

    testWidgets('renders cleanly in light theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          locale: const Locale('en'),
          home: CloudGlassHome(
            profiles: const [],
            activeId: null,
            connected: false,
            busy: false,
            autoTest: false,
            mtsBsEnabled: true,
            onToggle: (_) {},
            onToggleMtsBs: () {},
            onAutoTest: (_) {},
            onSelect: (_) {},
            onTestActive: () {},
            onAdd: () {},
            onSettings: () {},
          ),
        ),
      );

      expect(find.text('МТС БС'), findsOneWidget);
      expect(find.text('Add a profile to connect.'), findsOneWidget);
    });
  });

  group('AutoUrlTestController', () {
    test('defaults to 3s, switches 1/3/5/10, guards against overlapping runs, and pauses in background', () async {
      var activeRuns = 0;
      var maxConcurrent = 0;
      var totalRuns = 0;
      Completer<bool>? gate;

      final container = ProviderContainer(
        overrides: [
          autoUrlTestProvider.overrideWith(
            () => AutoUrlTestController(
              timeout: const Duration(milliseconds: 200),
              runnerOverride: () async {
                activeRuns++;
                totalRuns++;
                if (activeRuns > maxConcurrent) maxConcurrent = activeRuns;
                final currentGate = gate;
                if (currentGate != null) {
                  await currentGate.future;
                }
                activeRuns--;
                return true;
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(autoUrlTestProvider.notifier);
      expect(container.read(autoUrlTestProvider).intervalSeconds, 3);

      // Interval switching validates allowed set 1/3/5/10.
      notifier.setIntervalSeconds(1);
      expect(container.read(autoUrlTestProvider).intervalSeconds, 1);
      notifier.setIntervalSeconds(5);
      expect(container.read(autoUrlTestProvider).intervalSeconds, 5);
      notifier.setIntervalSeconds(10);
      expect(container.read(autoUrlTestProvider).intervalSeconds, 10);
      notifier.setIntervalSeconds(7); // ignored
      expect(container.read(autoUrlTestProvider).intervalSeconds, 10);

      // Non-overlapping concurrency guard.
      gate = Completer<bool>();
      final first = notifier.runOnce();
      final second = notifier.runOnce();
      expect(container.read(autoUrlTestProvider).isTesting, isTrue);
      gate.complete(true);
      await Future.wait([first, second]);
      expect(maxConcurrent, 1);
      expect(totalRuns, 1);
      expect(container.read(autoUrlTestProvider).isTesting, isFalse);

      // Pause on background stops scheduling.
      notifier.setLifecyclePaused(true);
      expect(container.read(autoUrlTestProvider).pausedByLifecycle, isTrue);
      notifier.setEnabled(true);
      expect(totalRuns, 1);
    });

    test('marks lastTimedOut when runner exceeds timeout', () async {
      final container = ProviderContainer(
        overrides: [
          autoUrlTestProvider.overrideWith(
            () => AutoUrlTestController(
              timeout: const Duration(milliseconds: 30),
              runnerOverride: () async {
                await Future<void>.delayed(const Duration(milliseconds: 150));
                return true;
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(autoUrlTestProvider.notifier).runOnce();
      final state = container.read(autoUrlTestProvider);
      expect(state.isTesting, isFalse);
      expect(state.lastTimedOut, isTrue);
    });
  });
}
