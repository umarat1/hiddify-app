import 'dart:convert';

/// Protocol kind for custom tunnel URI schemes that are recognized and stored
/// by Hiddify's profile layer even when precompiled hiddify-core (sing-box)
/// lacks native dialers for them.
enum CustomTunnelKind {
  qwdtt('qWDTT', 'qwdtt'),
  wdtt('WDTT', 'wdtt'),
  vkTeam('VK Team', 'mrtt');

  const CustomTunnelKind(this.label, this.canonicalScheme);

  final String label;
  final String canonicalScheme;
}

/// Parsed representation of a `qwdtt://`, `wdtt://`, `csqtt://`, `mrtt://`,
/// or `vkteam://` / `vk-team://` / `vkt://` tunnel link.
class CustomTunnelLink {
  const CustomTunnelLink({
    required this.kind,
    required this.scheme,
    required this.rawUri,
    required this.name,
    this.endpoint,
    this.localPort,
    this.workers,
    this.vkHashesCount = 0,
    this.isEncryptedPayload = false,
  });

  final CustomTunnelKind kind;
  final String scheme;
  final String rawUri;
  final String name;
  final String? endpoint;
  final int? localPort;
  final int? workers;
  final int vkHashesCount;
  final bool isEncryptedPayload;

  /// Human-readable subtitle for profile cards.
  String get summary {
    final parts = <String>[kind.label];
    if (endpoint != null && endpoint!.isNotEmpty) {
      parts.add(endpoint!);
    } else if (isEncryptedPayload) {
      parts.add('Encrypted VK Team / MRTT');
    }
    if (vkHashesCount > 0) {
      parts.add('VK×$vkHashesCount');
    }
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'scheme': scheme,
    'name': name,
    if (endpoint != null) 'endpoint': endpoint,
    if (localPort != null) 'localPort': localPort,
    if (workers != null) 'workers': workers,
    'vkHashesCount': vkHashesCount,
    'isEncryptedPayload': isEncryptedPayload,
  };
}

/// Result of inspecting a text/subscription payload for custom tunnel links.
class CustomTunnelExtractResult {
  const CustomTunnelExtractResult({required this.links, required this.standardLines});

  final List<CustomTunnelLink> links;
  final List<String> standardLines;

  bool get hasCustomLinks => links.isNotEmpty;
  bool get isOnlyCustomLinks => links.isNotEmpty && standardLines.isEmpty;
}

/// Parser & validator for `qwdtt://`, `wdtt://`, `csqtt://`, `mrtt://`,
/// and VK Team (`vkteam://`, `vk-team://`, `vkt://`) links.
abstract final class CustomTunnelLinkParser {
  static const supportedSchemes = <String>{'qwdtt', 'wdtt', 'csqtt', 'mrtt', 'vkteam', 'vk-team', 'vkt'};

  /// Metadata keys stored in [ProfileEntity.populatedHeaders] so UI can render
  /// badges and honest core-support notices without altering DB schema.
  static const headerKinds = 'x-custom-tunnel-kinds';
  static const headerCount = 'x-custom-tunnel-count';
  static const headerSummary = 'x-custom-tunnel-summary';
  static const headerUnsupportedCore = 'x-custom-tunnel-unsupported-core';

  static bool isSupportedScheme(String scheme) => supportedSchemes.contains(scheme.toLowerCase());

  static CustomTunnelKind? kindForScheme(String scheme) => switch (scheme.toLowerCase()) {
    'qwdtt' => CustomTunnelKind.qwdtt,
    'wdtt' => CustomTunnelKind.wdtt,
    'csqtt' || 'mrtt' || 'vkteam' || 'vk-team' || 'vkt' => CustomTunnelKind.vkTeam,
    _ => null,
  };

  /// Parses a single URI line if it matches a supported custom tunnel scheme.
  /// Returns `null` if the line is not one of the supported schemes or is malformed.
  static CustomTunnelLink? parseLine(String rawLine) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) return null;

    final schemeSep = trimmed.indexOf('://');
    if (schemeSep <= 0) return null;
    final scheme = trimmed.substring(0, schemeSep).toLowerCase();
    final kind = kindForScheme(scheme);
    if (kind == null) return null;

    final afterScheme = trimmed.substring(schemeSep + 3);
    if (afterScheme.isEmpty) return null;

    // Handle encrypted base64url mrtt:// links (MRTT 2.5+ format: mrtt://<base64url>).
    if (scheme == 'mrtt' && !afterScheme.startsWith('?') && !afterScheme.contains('?') && !afterScheme.contains(':')) {
      final hashIdx = afterScheme.indexOf('#');
      final payload = hashIdx >= 0 ? afterScheme.substring(0, hashIdx) : afterScheme;
      final fragment = hashIdx >= 0 ? _safeDecode(afterScheme.substring(hashIdx + 1)) : '';
      if (!_looksLikeBase64Url(payload) || payload.length < 16) return null;
      return CustomTunnelLink(
        kind: CustomTunnelKind.vkTeam,
        scheme: scheme,
        rawUri: trimmed,
        name: fragment.isNotEmpty ? fragment : 'VK Team (MRTT)',
        isEncryptedPayload: true,
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final params = uri.queryParameters;
    final fragment = uri.hasFragment ? _safeDecode(uri.fragment) : '';

    // Endpoint can live in `peer=host:port`, `host=...&peer=port`, or URI authority `host:port`.
    final endpoint = _extractEndpoint(uri, params);
    final hashesRaw = params['hashes'] ?? params['vk_hashes'] ?? params['vkhashes'] ?? params['vk'] ?? '';
    final hashes = hashesRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final hasAuthOrTarget =
        (endpoint != null && endpoint.isNotEmpty) ||
        hashes.isNotEmpty ||
        (params['max']?.trim().isNotEmpty ?? false) ||
        (params['call']?.trim().isNotEmpty ?? false) ||
        (params['token']?.trim().isNotEmpty ?? false);

    if (!hasAuthOrTarget) return null;

    // Upgrade wdtt/qwdtt display label when VK hashes are attached if scheme is VK-specific;
    // keep qwdtt/wdtt as their primary kind while recording vkHashesCount.
    final effectiveKind = (kind == CustomTunnelKind.vkTeam) ? CustomTunnelKind.vkTeam : kind;

    final paramName = (params['name'] ?? params['remark'] ?? params['title'] ?? '').trim();
    final displayName = paramName.isNotEmpty
        ? paramName
        : fragment.isNotEmpty
        ? fragment
        : endpoint != null && endpoint.isNotEmpty
        ? '${effectiveKind.label} ($endpoint)'
        : effectiveKind.label;

    return CustomTunnelLink(
      kind: effectiveKind,
      scheme: scheme,
      rawUri: trimmed,
      name: displayName,
      endpoint: endpoint,
      localPort: int.tryParse(params['port'] ?? params['clientPort'] ?? ''),
      workers: int.tryParse(params['workers'] ?? ''),
      vkHashesCount: hashes.length,
    );
  }

  /// Extracts all custom tunnel links and separates them from standard lines.
  /// Supports both plain newline-delimited lists and base64-encoded subscriptions.
  static CustomTunnelExtractResult extractFromContent(String content) {
    final decoded = _maybeDecodeBase64Subscription(content);
    final links = <CustomTunnelLink>[];
    final standardLines = <String>[];

    for (final rawLine in decoded.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parsed = parseLine(line);
      if (parsed != null) {
        links.add(parsed);
      } else {
        standardLines.add(line);
      }
    }

    return CustomTunnelExtractResult(links: links, standardLines: standardLines);
  }

  /// Builds metadata headers to merge into [ProfileEntity.populatedHeaders].
  static Map<String, dynamic> buildMetadataHeaders(List<CustomTunnelLink> links, {required bool coreUnsupportedOnly}) {
    final kinds = links.map((l) => l.kind.label).toSet().toList()..sort();
    return {
      headerKinds: kinds.join(', '),
      headerCount: links.length,
      headerSummary: links.first.summary,
      headerUnsupportedCore: coreUnsupportedOnly,
    };
  }

  static bool isCoreUnsupportedProfile(Map<String, dynamic>? populatedHeaders) {
    if (populatedHeaders == null) return false;
    final raw = populatedHeaders[headerUnsupportedCore];
    return raw == true || raw == 'true';
  }

  static String? customKindsBadge(Map<String, dynamic>? populatedHeaders) {
    final raw = populatedHeaders?[headerKinds];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  static String? _extractEndpoint(Uri uri, Map<String, String> params) {
    final peer = (params['peer'] ?? params['server'] ?? '').trim();
    final hostParam = (params['host'] ?? '').trim();
    if (hostParam.isNotEmpty && peer.isNotEmpty && !peer.contains(':')) {
      return '$hostParam:$peer';
    }
    if (peer.isNotEmpty) return peer;
    if (hostParam.isNotEmpty) return hostParam;
    if (uri.host.isNotEmpty) {
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return null;
  }

  static bool _looksLikeBase64Url(String value) => RegExp(r'^[A-Za-z0-9_\-+/]+=*$').hasMatch(value);

  static String _safeDecode(String value) {
    try {
      return Uri.decodeComponent(value).trim();
    } catch (_) {
      return value.trim();
    }
  }

  static String _maybeDecodeBase64Subscription(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || trimmed.contains('://') || trimmed.startsWith('{')) {
      return trimmed;
    }
    final normalized = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (!_looksLikeBase64Url(normalized)) return trimmed;
    try {
      final padded = normalized.padRight((normalized.length + 3) ~/ 4 * 4, '=');
      final bytes = base64Url.decode(padded.replaceAll('+', '-').replaceAll('/', '_'));
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.contains('://')) return text;
    } catch (_) {
      // Not base64; return original text.
    }
    return trimmed;
  }
}
