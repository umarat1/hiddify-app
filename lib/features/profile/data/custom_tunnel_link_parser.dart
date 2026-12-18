import 'dart:convert';

/// Protocol kind for custom tunnel URI schemes recognized by nova's profile layer.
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

  /// True when this link can be launched by the embedded Android `libqwdtt.so` runner.
  bool get isQwdttTunnel => kind == CustomTunnelKind.qwdtt || kind == CustomTunnelKind.wdtt;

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

  List<CustomTunnelLink> get qwdttLinks => links.where((l) => l.isQwdttTunnel).toList(growable: false);
  List<CustomTunnelLink> get unsupportedLinks => links.where((l) => !l.isQwdttTunnel).toList(growable: false);

  bool get hasQwdttLinks => links.any((l) => l.isQwdttTunnel);
  bool get isOnlyUnsupportedVkTeam => standardLines.isEmpty && !hasQwdttLinks && unsupportedLinks.isNotEmpty;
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
  static const headerQwdttUris = 'x-custom-tunnel-qwdtt-uris';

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

    // Handle legacy WDTT colon-delimited links:
    // wdtt://<server_ip>:<dtls_port>:<wg_port>:<local_port>:<password>:<vk_hash>
    if (scheme == 'wdtt' && !afterScheme.contains('?')) {
      final hashIdx = afterScheme.indexOf('#');
      final body = hashIdx >= 0 ? afterScheme.substring(0, hashIdx) : afterScheme;
      final fragment = hashIdx >= 0 ? _safeDecode(afterScheme.substring(hashIdx + 1)) : '';
      final parts = body.split(':');
      if (parts.length >= 6) {
        final ip = parts[0].trim();
        final dtlsPort = parts[1].trim();
        final localPort = int.tryParse(parts[3].trim());
        final password = parts[4].trim();
        final hashesRaw = parts.sublist(5).join(':').trim();
        if (ip.isEmpty || password.isEmpty) return null;
        final hashes = hashesRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty && e != '-').toList();
        final endpoint = dtlsPort.isNotEmpty ? '$ip:$dtlsPort' : ip;
        return CustomTunnelLink(
          kind: CustomTunnelKind.wdtt,
          scheme: scheme,
          rawUri: trimmed,
          name: fragment.isNotEmpty ? fragment : 'WDTT ($endpoint)',
          endpoint: endpoint,
          localPort: localPort,
          workers: 9,
          vkHashesCount: hashes.length,
        );
      }
    }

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
    final hashes = hashesRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty && e != '-').toList();

    final hasAuthOrTarget =
        (endpoint != null && endpoint.isNotEmpty) ||
        hashes.isNotEmpty ||
        (params['max']?.trim().isNotEmpty ?? false) ||
        (params['call']?.trim().isNotEmpty ?? false) ||
        (params['token']?.trim().isNotEmpty ?? false);

    if (!hasAuthOrTarget) return null;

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
    final qwdttUris = links.where((l) => l.isQwdttTunnel).map((l) => l.rawUri).toList(growable: false);
    return {
      headerKinds: kinds.join(', '),
      headerCount: links.length,
      headerSummary: links.first.summary,
      headerUnsupportedCore: coreUnsupportedOnly,
      if (qwdttUris.isNotEmpty) headerQwdttUris: qwdttUris,
    };
  }

  /// Returns true ONLY when the profile contains unsupported VK Team links
  /// (mrtt://, csqtt://, etc.) and has neither standard outbounds nor qWDTT/WDTT links.
  /// Also treats existing DB profiles with qWDTT/WDTT kinds as supported so users
  /// upgrading from v6.0.0-cloud-glass.2 don't need to re-import.
  static bool isCoreUnsupportedProfile(Map<String, dynamic>? populatedHeaders) {
    if (populatedHeaders == null) return false;
    final raw = populatedHeaders[headerUnsupportedCore];
    final flagged = raw == true || raw == 'true';
    if (!flagged) return false;
    final kinds = (populatedHeaders[headerKinds]?.toString() ?? '').toLowerCase();
    if (kinds.contains('qwdtt') || kinds.contains('wdtt')) {
      return false;
    }
    return true;
  }

  static List<String> qwdttUrisFromHeaders(Map<String, dynamic>? populatedHeaders) {
    final raw = populatedHeaders?[headerQwdttUris];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList(growable: false);
    }
    return const [];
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
    if (uri.host.isNotEmpty && uri.host != 'config') {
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
