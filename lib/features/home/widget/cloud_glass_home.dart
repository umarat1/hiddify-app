import 'dart:ui';

import 'package:hiddify/features/home/notifier/auto_url_test_notifier.dart';
import 'package:material_ui/material_ui.dart';

/// Delay state for a profile row or the active tunnel metric.
enum GlassDelayStatus {
  /// No measurement yet, disconnected, or inactive profile (core only tests active tunnel).
  unknown,

  /// URL-test is currently running.
  testing,

  /// URL-test timed out or returned no valid response.
  timeout,

  /// Valid URL-test latency in milliseconds.
  measured,
}

/// UI-only adapter model representing a profile on [CloudGlassHome].
class GlassProfile {
  const GlassProfile({
    required this.id,
    required this.name,
    this.detail = '',
    this.delayMs,
    this.delayStatus = GlassDelayStatus.unknown,
    this.delayTooltip,
    this.protocolBadge,
    this.coreUnsupportedNotice,
    this.extraContent,
    this.trailingActions,
  });

  final String id;
  final String name;
  final String detail;
  final int? delayMs;
  final GlassDelayStatus delayStatus;
  final String? delayTooltip;
  final String? protocolBadge;
  final String? coreUnsupportedNotice;

  /// Optional embedded widget (e.g. subscription traffic bar & expiry info).
  final Widget? extraContent;

  /// Optional trailing action widgets (e.g. update button & ProfileActionsMenu).
  final Widget? trailingActions;

  bool get testing => delayStatus == GlassDelayStatus.testing;
  bool get unreachable => delayStatus == GlassDelayStatus.timeout;
}

/// Theme-aware palette for Cloud Glass UI supporting both dark and light themes
/// with accessible contrast.
class CloudGlassPalette {
  const CloudGlassPalette({
    required this.isDark,
    required this.scaffoldBg,
    required this.skyGradient,
    required this.cloudColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.delayGreen,
    required this.delayYellow,
    required this.delayRed,
    required this.cardGradientStart,
    required this.cardGradientSelectedStart,
    required this.cardGradientEnd,
    required this.cardBorder,
    required this.cardBorderSelected,
    required this.divider,
    required this.mtsActiveBg,
    required this.mtsActiveBorder,
    required this.mtsActiveText,
  });

  final bool isDark;
  final Color scaffoldBg;
  final List<Color> skyGradient;
  final Color cloudColor;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color delayGreen;
  final Color delayYellow;
  final Color delayRed;
  final Color cardGradientStart;
  final Color cardGradientSelectedStart;
  final Color cardGradientEnd;
  final Color cardBorder;
  final Color cardBorderSelected;
  final Color divider;
  final Color mtsActiveBg;
  final Color mtsActiveBorder;
  final Color mtsActiveText;

  factory CloudGlassPalette.of(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return CloudGlassPalette(
        isDark: true,
        scaffoldBg: const Color(0xff283c60),
        skyGradient: const [Color(0xff526d99), Color(0xff809bbd), Color(0xff4d6289), Color(0xff252e50)],
        cloudColor: const Color(0x65eef4ff),
        textPrimary: Colors.white,
        textSecondary: Colors.white70,
        accent: const Color(0xffa9e8da),
        delayGreen: const Color(0xffb6ffdc),
        delayYellow: const Color(0xffffdfa0),
        delayRed: const Color(0xffffb5bf),
        cardGradientStart: Colors.white.withValues(alpha: 0.18),
        cardGradientSelectedStart: Colors.white.withValues(alpha: 0.28),
        cardGradientEnd: Colors.white.withValues(alpha: 0.06),
        cardBorder: Colors.white.withValues(alpha: 0.28),
        cardBorderSelected: Colors.white.withValues(alpha: 0.78),
        divider: Colors.white24,
        mtsActiveBg: const Color(0xffa9e8da).withValues(alpha: 0.24),
        mtsActiveBorder: const Color(0xffb6ffdc).withValues(alpha: 0.85),
        mtsActiveText: const Color(0xffd7fff0),
      );
    }

    return CloudGlassPalette(
      isDark: false,
      scaffoldBg: const Color(0xffc9daf0),
      skyGradient: const [Color(0xffe6f0fb), Color(0xffcbdcf1), Color(0xffaec6e4), Color(0xff8faed4)],
      cloudColor: const Color(0x99ffffff),
      textPrimary: const Color(0xff132238),
      textSecondary: const Color(0xff38506e),
      accent: const Color(0xff0b7a68),
      delayGreen: const Color(0xff0d7a4a),
      delayYellow: const Color(0xff9a6200),
      delayRed: const Color(0xffb82339),
      cardGradientStart: Colors.white.withValues(alpha: 0.68),
      cardGradientSelectedStart: Colors.white.withValues(alpha: 0.86),
      cardGradientEnd: Colors.white.withValues(alpha: 0.42),
      cardBorder: Colors.white.withValues(alpha: 0.75),
      cardBorderSelected: const Color(0xff1f5d99).withValues(alpha: 0.78),
      divider: const Color(0xff132238).withValues(alpha: 0.14),
      mtsActiveBg: const Color(0xff0b7a68).withValues(alpha: 0.18),
      mtsActiveBorder: const Color(0xff0b7a68).withValues(alpha: 0.75),
      mtsActiveText: const Color(0xff07594b),
    );
  }
}

/// Returns the semantic color for a URL-test delay:
/// < 100 ms green, 100..199 ms yellow, >= 200 ms red.
Color cloudGlassDelayColor(int? ms, GlassDelayStatus status, CloudGlassPalette palette) {
  if (status == GlassDelayStatus.timeout) return palette.delayRed;
  if (status != GlassDelayStatus.measured || ms == null) {
    return palette.textSecondary;
  }
  if (ms < 100) return palette.delayGreen;
  if (ms < 200) return palette.delayYellow;
  return palette.delayRed;
}

/// Localized labels for [CloudGlassHome].
class CloudGlassStrings {
  const CloudGlassStrings({
    required this.vpnConnectionHeader,
    required this.connected,
    required this.disconnected,
    required this.busy,
    required this.noProfileSelected,
    required this.mtsBsLabel,
    required this.mtsBsTooltip,
    required this.downloadLabel,
    required this.uploadLabel,
    required this.urlTestLabel,
    required this.profilesTitle,
    required this.addProfileTooltip,
    required this.autoTestTitle,
    required this.autoTestOff,
    required this.autoTestIntervalPrefix,
    required this.autoTestIntervalSuffix,
    required this.autoTestActiveOnlyNote,
    required this.emptyProfilesMessage,
    required this.testActiveButton,
    required this.timeoutLabel,
    required this.msUnit,
    required this.proxiesTooltip,
    required this.settingsTooltip,
    required this.homeTooltip,
  });

  final String vpnConnectionHeader;
  final String connected;
  final String disconnected;
  final String busy;
  final String noProfileSelected;
  final String mtsBsLabel;
  final String mtsBsTooltip;
  final String downloadLabel;
  final String uploadLabel;
  final String urlTestLabel;
  final String profilesTitle;
  final String addProfileTooltip;
  final String autoTestTitle;
  final String autoTestOff;
  final String autoTestIntervalPrefix;
  final String autoTestIntervalSuffix;
  final String autoTestActiveOnlyNote;
  final String emptyProfilesMessage;
  final String testActiveButton;
  final String timeoutLabel;
  final String msUnit;
  final String proxiesTooltip;
  final String settingsTooltip;
  final String homeTooltip;

  factory CloudGlassStrings.forLocale(Locale locale) {
    final isRu = locale.languageCode.toLowerCase() == 'ru';
    if (isRu) {
      return const CloudGlassStrings(
        vpnConnectionHeader: 'VPN СОЕДИНЕНИЕ',
        connected: 'Подключено',
        disconnected: 'Отключено',
        busy: 'Подождите…',
        noProfileSelected: 'Профиль не выбран',
        mtsBsLabel: 'МТС БС',
        mtsBsTooltip: 'Прокси-цепочка через 192.168.192.192:80 + автовыбор AnyTLS / VLESS',
        downloadLabel: '↓ Загрузка',
        uploadLabel: '↑ Отдача',
        urlTestLabel: 'URL-test',
        profilesTitle: 'Профили',
        addProfileTooltip: 'Добавить профиль',
        autoTestTitle: 'Автопроверка URL-test',
        autoTestOff: 'Выключена',
        autoTestIntervalPrefix: 'Интервал:',
        autoTestIntervalSuffix: 'сек.',
        autoTestActiveOnlyNote:
            'URL-test (не ICMP): ядро измеряет только активный подключённый профиль без переключения туннеля.',
        emptyProfilesMessage: 'Добавьте профиль для подключения.',
        testActiveButton: 'Проверить активный профиль (URL-test)',
        timeoutLabel: 'Нет ответа',
        msUnit: 'мс',
        proxiesTooltip: 'Прокси',
        settingsTooltip: 'Настройки',
        homeTooltip: 'Главная',
      );
    }
    return const CloudGlassStrings(
      vpnConnectionHeader: 'VPN CONNECTION',
      connected: 'Connected',
      disconnected: 'Disconnected',
      busy: 'Please wait…',
      noProfileSelected: 'No profile selected',
      mtsBsLabel: 'МТС БС',
      mtsBsTooltip: 'Proxy chain via 192.168.192.192:80 + auto-selected AnyTLS / VLESS',
      downloadLabel: '↓ Download',
      uploadLabel: '↑ Upload',
      urlTestLabel: 'URL-test',
      profilesTitle: 'Profiles',
      addProfileTooltip: 'Add profile',
      autoTestTitle: 'Auto URL-test',
      autoTestOff: 'Off',
      autoTestIntervalPrefix: 'Interval:',
      autoTestIntervalSuffix: 's',
      autoTestActiveOnlyNote:
          'URL-test (not ICMP): core tests only the active connected profile without switching the tunnel.',
      emptyProfilesMessage: 'Add a profile to connect.',
      testActiveButton: 'Run URL-test (active profile)',
      timeoutLabel: 'Timeout',
      msUnit: 'ms',
      proxiesTooltip: 'Proxies',
      settingsTooltip: 'Settings',
      homeTooltip: 'Home',
    );
  }
}

/// Cloud Glass Home screen presentation widget.
///
/// Contains no AppBar, no app title, no logo, and no circular shield button.
/// All state and callbacks are supplied by [HomePage] from real Riverpod providers.
class CloudGlassHome extends StatelessWidget {
  const CloudGlassHome({
    super.key,
    required this.profiles,
    required this.activeId,
    required this.connected,
    required this.busy,
    required this.autoTest,
    required this.onToggle,
    required this.onAutoTest,
    required this.onSelect,
    required this.onTestActive,
    required this.onAdd,
    required this.onSettings,
    required this.mtsBsEnabled,
    required this.onToggleMtsBs,
    this.onProxies,
    this.onIntervalChanged,
    this.download = '—',
    this.upload = '—',
    this.intervalSeconds = kDefaultAutoUrlTestIntervalSeconds,
    this.activeTesting = false,
    this.statusSubtitle,
    this.strings,
  });

  final List<GlassProfile> profiles;
  final String? activeId;
  final bool connected;
  final bool busy;
  final bool autoTest;
  final bool mtsBsEnabled;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onAutoTest;
  final ValueChanged<String> onSelect;
  final VoidCallback onTestActive;
  final VoidCallback onAdd;
  final VoidCallback onSettings;
  final VoidCallback onToggleMtsBs;
  final VoidCallback? onProxies;
  final ValueChanged<int>? onIntervalChanged;
  final String download;
  final String upload;
  final int intervalSeconds;
  final bool activeTesting;
  final String? statusSubtitle;
  final CloudGlassStrings? strings;

  String _formatDelay(GlassProfile? p, CloudGlassStrings s) {
    if (p == null) return '—';
    return switch (p.delayStatus) {
      GlassDelayStatus.testing => '…',
      GlassDelayStatus.timeout => s.timeoutLabel,
      GlassDelayStatus.unknown => '—',
      GlassDelayStatus.measured => p.delayMs == null ? '—' : '${p.delayMs} ${s.msUnit}',
    };
  }

  Widget _glassCard(
    CloudGlassPalette palette,
    Widget child, {
    bool selected = false,
    double radius = 22,
    EdgeInsets padding = const EdgeInsets.all(16),
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: selected ? palette.cardBorderSelected : palette.cardBorder,
              width: selected ? 1.4 : 1.0,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                if (selected) palette.cardGradientSelectedStart else palette.cardGradientStart,
                palette.cardGradientEnd,
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _metric(CloudGlassPalette palette, String label, String value, {Color? color}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: palette.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.w600, color: color ?? palette.textPrimary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final palette = CloudGlassPalette.of(brightness);
    final s = strings ?? CloudGlassStrings.forLocale(Localizations.localeOf(context));

    GlassProfile? active;
    for (final p in profiles) {
      if (p.id == activeId) {
        active = p;
        break;
      }
    }

    final activeDelayColor = connected && active != null
        ? cloudGlassDelayColor(active.delayMs, active.delayStatus, palette)
        : palette.textSecondary;

    return Scaffold(
      backgroundColor: palette.scaffoldBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: CloudGlassPainter(palette: palette)),
          ),
          SafeArea(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: palette.textPrimary),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
                children: [
                  // Top Cloud Glass VPN Connection Card
                  _glassCard(
                    palette,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.vpnConnectionHeader,
                                    style: TextStyle(
                                      fontSize: 11,
                                      letterSpacing: 1.4,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    busy
                                        ? s.busy
                                        : connected
                                        ? s.connected
                                        : s.disconnected,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w600,
                                      color: palette.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    active?.name ?? s.noProfileSelected,
                                    style: TextStyle(color: palette.accent, fontWeight: FontWeight.w500),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (statusSubtitle != null && statusSubtitle!.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(statusSubtitle!, style: TextStyle(fontSize: 12, color: palette.textSecondary)),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Right side: Main VPN switch + compact МТС БС glass toggle directly below it
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Semantics(
                                  toggled: connected,
                                  label: s.vpnConnectionHeader,
                                  child: Transform.scale(
                                    scale: 1.15,
                                    child: Switch(
                                      key: const ValueKey('cloud_glass_vpn_switch'),
                                      value: connected,
                                      activeThumbColor: palette.accent,
                                      onChanged: busy || active == null ? null : onToggle,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Tooltip(
                                  message: s.mtsBsTooltip,
                                  child: Semantics(
                                    button: true,
                                    toggled: mtsBsEnabled,
                                    label: s.mtsBsLabel,
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        key: const ValueKey('mts_bs_toggle'),
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: busy ? null : onToggleMtsBs,
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 180),
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(18),
                                            color: mtsBsEnabled ? palette.mtsActiveBg : palette.cardGradientEnd,
                                            border: Border.all(
                                              color: mtsBsEnabled ? palette.mtsActiveBorder : palette.cardBorder,
                                              width: mtsBsEnabled ? 1.3 : 1.0,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 7,
                                                height: 7,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: mtsBsEnabled
                                                      ? palette.delayGreen
                                                      : palette.textSecondary.withValues(alpha: 0.55),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                s.mtsBsLabel,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: mtsBsEnabled ? palette.mtsActiveText : palette.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (active?.coreUnsupportedNotice case final notice?) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: palette.delayYellow.withValues(alpha: 0.16),
                              border: Border.all(color: palette.delayYellow.withValues(alpha: 0.45)),
                            ),
                            child: Text(notice, style: TextStyle(fontSize: 12, color: palette.textPrimary)),
                          ),
                        ],
                        Divider(height: 30, color: palette.divider),
                        Row(
                          children: [
                            _metric(palette, s.downloadLabel, connected ? download : '—'),
                            _metric(palette, s.uploadLabel, connected ? upload : '—'),
                            _metric(
                              palette,
                              s.urlTestLabel,
                              connected ? _formatDelay(active, s) : '—',
                              color: activeDelayColor,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Profiles Header + Add Button
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.profilesTitle}  ${profiles.length}',
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: palette.textPrimary),
                        ),
                      ),
                      if (autoTest && connected)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            '● LIVE',
                            style: TextStyle(color: palette.delayGreen, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      Semantics(
                        key: const ValueKey('profile_add_button'),
                        button: true,
                        label: s.addProfileTooltip,
                        child: IconButton(
                          onPressed: onAdd,
                          icon: Icon(Icons.add_rounded, color: palette.textPrimary),
                          tooltip: s.addProfileTooltip,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  // Auto URL-test Card (interval 1/3/5/10, default 3s)
                  _glassCard(
                    palette,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.autoTestTitle,
                                    style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    autoTest
                                        ? '${s.autoTestIntervalPrefix} $intervalSeconds ${s.autoTestIntervalSuffix}'
                                        : s.autoTestOff,
                                    style: TextStyle(color: palette.textSecondary, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              key: const ValueKey('cloud_glass_auto_test_switch'),
                              value: autoTest,
                              activeThumbColor: palette.accent,
                              onChanged: onAutoTest,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final sec in kAutoUrlTestIntervals)
                              ChoiceChip(
                                key: ValueKey('auto_test_interval_$sec'),
                                label: Text('$sec ${s.autoTestIntervalSuffix}'),
                                selected: intervalSeconds == sec,
                                onSelected: onIntervalChanged == null ? null : (_) => onIntervalChanged!(sec),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(
                                  color: intervalSeconds == sec ? palette.cardBorderSelected : palette.cardBorder,
                                ),
                                backgroundColor: palette.cardGradientEnd,
                                selectedColor: palette.mtsActiveBg,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textPrimary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(s.autoTestActiveOnlyNote, style: TextStyle(fontSize: 11, color: palette.textSecondary)),
                      ],
                    ),
                    radius: 20,
                  ),

                  const SizedBox(height: 12),

                  if (profiles.isEmpty)
                    _glassCard(palette, Text(s.emptyProfilesMessage, style: TextStyle(color: palette.textPrimary))),

                  // Profile List Cards
                  for (final p in profiles)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _glassCard(
                        palette,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => onSelect(p.id),
                              child: Row(
                                children: [
                                  Icon(
                                    p.id == activeId ? Icons.radio_button_checked : Icons.radio_button_off,
                                    size: 20,
                                    color: p.id == activeId ? palette.accent : palette.textSecondary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                p.name,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.textPrimary,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (p.protocolBadge case final badge?) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(10),
                                                  color: palette.mtsActiveBg,
                                                  border: Border.all(color: palette.mtsActiveBorder),
                                                ),
                                                child: Text(
                                                  badge,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.mtsActiveText,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (p.detail.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              p.detail,
                                              style: TextStyle(color: palette.textSecondary, fontSize: 12),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Tooltip(
                                    message: p.delayTooltip ?? s.urlTestLabel,
                                    child: Text(
                                      _formatDelay(p, s),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                        color: cloudGlassDelayColor(p.delayMs, p.delayStatus, palette),
                                      ),
                                    ),
                                  ),
                                  if (p.trailingActions != null) ...[const SizedBox(width: 4), p.trailingActions!],
                                ],
                              ),
                            ),
                            if (p.extraContent != null) ...[const SizedBox(height: 8), p.extraContent!],
                          ],
                        ),
                        selected: p.id == activeId,
                        radius: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),

                  // Manual URL-test Trigger Button
                  _glassCard(
                    palette,
                    TextButton.icon(
                      key: const ValueKey('cloud_glass_test_active_button'),
                      onPressed: !connected || active == null || activeTesting ? null : onTestActive,
                      icon: Icon(Icons.refresh_rounded, color: palette.textPrimary),
                      label: Text(
                        s.testActiveButton,
                        style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600),
                      ),
                    ),
                    radius: 18,
                    padding: const EdgeInsets.all(4),
                  ),

                  const SizedBox(height: 16),

                  // Bottom Glass Quick-Route Bar (preserves real go_router routes)
                  _glassCard(
                    palette,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Tooltip(
                          message: s.homeTooltip,
                          child: Icon(Icons.home_rounded, color: palette.accent),
                        ),
                        if (onProxies != null)
                          IconButton(
                            onPressed: onProxies,
                            icon: Icon(Icons.flash_on_outlined, color: palette.textPrimary),
                            tooltip: s.proxiesTooltip,
                          ),
                        IconButton(
                          onPressed: onAdd,
                          icon: Icon(Icons.add_circle_outline_rounded, color: palette.textPrimary),
                          tooltip: s.addProfileTooltip,
                        ),
                        IconButton(
                          onPressed: onSettings,
                          icon: Icon(Icons.settings_outlined, color: palette.textPrimary),
                          tooltip: s.settingsTooltip,
                        ),
                      ],
                    ),
                    radius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CloudGlassPainter extends CustomPainter {
  const CloudGlassPainter({required this.palette});

  final CloudGlassPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.skyGradient,
        ).createShader(rect),
    );
    for (final cloud in const [Offset(0.1, 0.09), Offset(0.75, 0.14), Offset(0.05, 0.44), Offset(0.9, 0.65)]) {
      final r = Rect.fromCenter(
        center: Offset(cloud.dx * size.width, cloud.dy * size.height),
        width: size.width * 0.95,
        height: size.height * 0.23,
      );
      canvas.drawOval(
        r,
        Paint()
          ..color = palette.cloudColor
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CloudGlassPainter oldDelegate) => oldDelegate.palette.isDark != palette.isDark;
}
