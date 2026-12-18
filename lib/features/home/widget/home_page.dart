import 'dart:async';

import 'package:dartx/dartx.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/connection/data/mts_bs_chain_builder.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/connection/notifier/mts_bs_notifier.dart';
import 'package:hiddify/features/home/model/cloud_glass_wallpaper.dart';
import 'package:hiddify/features/home/notifier/auto_url_test_notifier.dart';
import 'package:hiddify/features/home/widget/cloud_glass_home.dart';
import 'package:hiddify/features/home/widget/cloud_glass_wallpaper_sheet.dart';
import 'package:hiddify/features/profile/data/custom_tunnel_link_parser.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hiddify/utils/number_formatters.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class HomePage extends HookConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final locale = Localizations.localeOf(context);
    final isRu = locale.languageCode.toLowerCase() == 'ru';

    final profiles = ref.watch(profilesNotifierProvider).asData?.value ?? const <ProfileEntity>[];
    final activeProfile = ref.watch(activeProfileProvider).asData?.value;
    final connectionAsync = ref.watch(connectionNotifierProvider);
    final connectionStatus = connectionAsync.asData?.value ?? const Disconnected();
    final serviceRunning = ref.watch(serviceRunningProvider);
    final mtsBsEnabled = ref.watch(mtsBsEnabledProvider);
    final wallpaper = ref.watch(cloudGlassWallpaperProvider);
    final autoTestState = ref.watch(autoUrlTestProvider);

    final (uplink, downlink) = ref.watch(
      statsNotifierProvider.select((stats) {
        final s = stats.asData?.value;
        return s == null ? (0, 0) : (s.uplink.toInt(), s.downlink.toInt());
      }),
    );

    final activeProxy = ref.watch(activeProxyNotifierProvider).asData?.value;
    final activeDelayMs = activeProxy?.urlTestDelay;

    // Pause periodic URL-tests when the app moves to background or loses screen visibility.
    final lifecycleObserver = useMemoized(
      () => _HomeLifecycleObserver(
        onPausedChanged: (paused) => ref.read(autoUrlTestProvider.notifier).setLifecyclePaused(paused),
      ),
      const [],
    );
    useEffect(() {
      WidgetsBinding.instance.addObserver(lifecycleObserver);
      return () {
        WidgetsBinding.instance.removeObserver(lifecycleObserver);
      };
    }, [lifecycleObserver]);

    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    useEffect(() {
      Future.microtask(() {
        if (context.mounted) {
          ref.read(autoUrlTestProvider.notifier).setLifecyclePaused(!tickerEnabled);
        }
      });
      return null;
    }, [tickerEnabled]);

    final isBusy =
        connectionAsync.isLoading ||
        connectionStatus is Connecting ||
        connectionStatus is Disconnecting ||
        connectionStatus is HotReloading;
    final isConnected = serviceRunning || connectionStatus is Connected || connectionStatus is Waiting;

    Future<void> handleToggleMtsBs() async {
      final targetEnabled = !mtsBsEnabled;
      if (targetEnabled) {
        final resolver = ref.read(profilePathResolverProvider);
        final contents = <String>[];
        for (final p in profiles) {
          final file = resolver.file(p.id);
          if (await file.exists()) {
            contents.add(await file.readAsString());
          }
        }
        final built = MtsBsChainBuilder.buildFromProfileContents(contents);
        if (built == null) {
          ref
              .read(inAppNotificationControllerProvider)
              .showErrorToast(
                isRu
                    ? 'МТС БС: не найдено ни одного профиля или узла AnyTLS / VLESS.'
                    : 'МТС БС: no AnyTLS or VLESS outbounds found in your profiles.',
              );
          return;
        }
      }

      await ref.read(mtsBsEnabledProvider.notifier).update(targetEnabled);
      if (isConnected && activeProfile != null) {
        await ref.read(connectionNotifierProvider.notifier).reconnect(activeProfile);
      }
    }

    final inactiveDelayTooltip = isRu
        ? 'URL-test через ядро доступен только для активного подключённого профиля без переключения туннеля'
        : 'Core URL-test is only available for the active connected profile without switching the tunnel';

    final glassProfiles = <GlassProfile>[
      for (final p in profiles)
        _mapProfile(
          context: context,
          ref: ref,
          t: t,
          profile: p,
          isActive: p.id == activeProfile?.id,
          isConnected: isConnected,
          activeDelayMs: activeDelayMs,
          autoTestState: autoTestState,
          inactiveDelayTooltip: inactiveDelayTooltip,
          isRu: isRu,
        ),
    ];

    final statusSubtitle = mtsBsEnabled ? 'МТС БС: 192.168.192.192:80 → AnyTLS/VLESS' : null;

    return CloudGlassHome(
      profiles: glassProfiles,
      activeId: activeProfile?.id,
      connected: isConnected,
      busy: isBusy,
      autoTest: autoTestState.enabled,
      mtsBsEnabled: mtsBsEnabled,
      intervalSeconds: autoTestState.intervalSeconds,
      activeTesting: autoTestState.isTesting,
      download: downlink.speed(),
      upload: uplink.speed(),
      statusSubtitle: statusSubtitle,
      onToggle: (_) => unawaited(ref.read(connectionNotifierProvider.notifier).toggleConnection()),
      onToggleMtsBs: () => unawaited(handleToggleMtsBs()),
      onAutoTest: (enabled) => ref.read(autoUrlTestProvider.notifier).setEnabled(enabled),
      onIntervalChanged: (sec) => ref.read(autoUrlTestProvider.notifier).setIntervalSeconds(sec),
      onSelect: (id) => unawaited(ref.read(profilesNotifierProvider.notifier).selectActiveProfile(id)),
      onTestActive: () => unawaited(ref.read(autoUrlTestProvider.notifier).runOnce()),
      onAdd: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
      onProxies: () => context.goNamed('proxies'),
      onSettings: () => context.goNamed('settings'),
      wallpaper: wallpaper,
      onOpenWallpaper: () => showCloudGlassWallpaperSheet(
        context,
        current: () => ref.read(cloudGlassWallpaperProvider),
        onSelected: (value) => ref.read(cloudGlassWallpaperProvider.notifier).update(value),
        strings: CloudGlassStrings.forLocale(locale),
        ru: isRu,
      ),
    );
  }

  GlassProfile _mapProfile({
    required BuildContext context,
    required WidgetRef ref,
    required TranslationsEn t,
    required ProfileEntity profile,
    required bool isActive,
    required bool isConnected,
    required int? activeDelayMs,
    required AutoUrlTestState autoTestState,
    required String inactiveDelayTooltip,
    required bool isRu,
  }) {
    final customBadge = CustomTunnelLinkParser.customKindsBadge(profile.populatedHeaders);
    final isCoreUnsupported = CustomTunnelLinkParser.isCoreUnsupportedProfile(profile.populatedHeaders);

    GlassDelayStatus delayStatus = GlassDelayStatus.unknown;
    int? delayValue;
    if (isActive && isConnected) {
      if (autoTestState.isTesting) {
        delayStatus = GlassDelayStatus.testing;
      } else if (activeDelayMs != null && ConnectionConst.isValidDelay(activeDelayMs)) {
        delayStatus = GlassDelayStatus.measured;
        delayValue = activeDelayMs;
      } else if (autoTestState.lastTimedOut || (activeDelayMs != null && activeDelayMs >= 65000)) {
        delayStatus = GlassDelayStatus.timeout;
      }
    }

    final subInfo = switch (profile) {
      RemoteProfileEntity(:final subInfo) => subInfo,
      LocalProfileEntity() => null,
    };

    final detailParts = <String>[];
    if (profile.populatedHeaders?[CustomTunnelLinkParser.headerSummary] case final String summary
        when summary.isNotEmpty) {
      detailParts.add(summary);
    }

    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (profile is RemoteProfileEntity)
          IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            tooltip: t.pages.profiles.update,
            icon: const Icon(Icons.sync_rounded),
            onPressed: () => ref.read(updateProfileNotifierProvider(profile.id).notifier).updateProfile(profile),
          ),
        ProfileActionsMenu(
          profile,
          (ctx, toggleVisibility, _) => IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            tooltip: MaterialLocalizations.of(ctx).showMenuTooltip,
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: toggleVisibility,
          ),
        ),
      ],
    );

    return GlassProfile(
      id: profile.id,
      name: profile.name,
      detail: detailParts.join(' · '),
      delayMs: delayValue,
      delayStatus: delayStatus,
      delayTooltip: isActive ? 'URL-test' : inactiveDelayTooltip,
      protocolBadge: customBadge,
      coreUnsupportedNotice: isCoreUnsupported
          ? (isRu
                ? 'Ссылки qWDTT / WDTT / VK Team сохранены, но встроенное ядро hiddify-core (sing-box) не содержит нативного транспорта для них.'
                : 'qWDTT / WDTT / VK Team links are stored, but precompiled hiddify-core (sing-box) does not include native dialers for them.')
          : null,
      extraContent: subInfo == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RemainingTrafficIndicator(subInfo.ratio),
                const SizedBox(height: 4),
                ProfileSubscriptionInfo(subInfo),
              ],
            ),
      trailingActions: trailing,
    );
  }
}

class _HomeLifecycleObserver with WidgetsBindingObserver {
  _HomeLifecycleObserver({required this.onPausedChanged});

  final ValueChanged<bool> onPausedChanged;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state != AppLifecycleState.resumed;
    onPausedChanged(paused);
  }
}

/// Kept for compatibility with existing widget tests; not rendered on Cloud Glass [HomePage].
class HomeTitle extends ConsumerWidget {
  const HomeTitle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    return Row(
      children: [
        Assets.images.logo.svg(width: 24, height: 24),
        const Gap(8),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: t.common.appTitle),
              const TextSpan(text: ' '),
              const WidgetSpan(child: AppVersionLabel(), alignment: PlaceholderAlignment.middle),
            ],
          ),
        ),
      ],
    );
  }
}

class AppVersionLabel extends HookConsumerWidget {
  const AppVersionLabel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);

    final version = ref.watch(appInfoProvider).requireValue.presentVersion;
    if (version.isBlank) return const SizedBox();

    return Semantics(
      label: t.common.version,
      button: false,
      child: Container(
        decoration: BoxDecoration(color: theme.colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(4)),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text(
          version,
          textDirection: TextDirection.ltr,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
