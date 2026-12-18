import 'dart:convert';

/// Configuration constants for the `МТС БС` proxy chain.
abstract final class MtsBsChainConfig {
  static const proxyTag = 'mts-bs-proxy';
  static const proxyHost = '192.168.192.192';
  static const proxyPort = 80;
  static const autoGroupTag = 'mts-bs-auto';
  static const mainSelectorTag = 'proxy';
  static const directTag = 'direct';
  static const supportedOutboundTypes = <String>{'anytls', 'vless'};
}

/// Result of building a sing-box proxy chain for `МТС БС`.
class MtsBsChainBuildResult {
  const MtsBsChainBuildResult({
    required this.configJson,
    required this.chainedOutboundTags,
    required this.sourceProtocols,
  });

  final Map<String, dynamic> configJson;
  final List<String> chainedOutboundTags;
  final Set<String> sourceProtocols;

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(configJson);
}

/// Builds a sing-box configuration that chains all `anytls` and `vless`
/// outbounds from the user's profiles through the local HTTP proxy
/// `192.168.192.192:80` and uses a `urltest` group to automatically select
/// the first working outbound.
abstract final class MtsBsChainBuilder {
  /// Builds the chained sing-box config from raw profile contents (each entry
  /// may be sing-box JSON, newline-separated URIs, or base64-encoded URIs).
  ///
  /// Returns `null` if no `anytls` or `vless` outbound is found.
  static MtsBsChainBuildResult? buildFromProfileContents(List<String> profileContents) {
    final extracted = <Map<String, dynamic>>[];
    final protocols = <String>{};
    final seenSignatures = <String>{};

    for (final raw in profileContents) {
      for (final outbound in extractCompatibleOutbounds(raw)) {
        final type = (outbound['type'] as String?)?.toLowerCase();
        if (type == null || !MtsBsChainConfig.supportedOutboundTypes.contains(type)) {
          continue;
        }
        final sig = _dedupSignature(outbound);
        if (!seenSignatures.add(sig)) continue;
        extracted.add(outbound);
        protocols.add(type);
      }
    }

    if (extracted.isEmpty) return null;

    final chainedOutbounds = <Map<String, dynamic>>[];
    final chainedTags = <String>[];

    for (var i = 0; i < extracted.length; i++) {
      final copy = Map<String, dynamic>.from(extracted[i]);
      final baseTag = ((copy['tag'] as String?) ?? '${copy['type']}-${i + 1}')
          .replaceAll(RegExp(r'[\r\n]+'), ' ')
          .trim();
      final uniqueTag = 'mts-bs-${i + 1}-${baseTag.isEmpty ? copy['type'] : baseTag}';
      copy['tag'] = uniqueTag;
      copy['detour'] = MtsBsChainConfig.proxyTag;
      chainedOutbounds.add(copy);
      chainedTags.add(uniqueTag);
    }

    final httpDetourOutbound = <String, dynamic>{
      'type': 'http',
      'tag': MtsBsChainConfig.proxyTag,
      'server': MtsBsChainConfig.proxyHost,
      'server_port': MtsBsChainConfig.proxyPort,
    };

    final urlTestOutbound = <String, dynamic>{
      'type': 'urltest',
      'tag': MtsBsChainConfig.autoGroupTag,
      'outbounds': chainedTags,
      'url': 'https://www.gstatic.com/generate_204',
      'interval': '3m',
      'tolerance': 50,
    };

    final selectorOutbound = <String, dynamic>{
      'type': 'selector',
      'tag': MtsBsChainConfig.mainSelectorTag,
      'outbounds': [MtsBsChainConfig.autoGroupTag, ...chainedTags],
      'default': MtsBsChainConfig.autoGroupTag,
    };

    final directOutbound = <String, dynamic>{'type': 'direct', 'tag': MtsBsChainConfig.directTag};

    final config = <String, dynamic>{
      'outbounds': <Map<String, dynamic>>[
        selectorOutbound,
        urlTestOutbound,
        ...chainedOutbounds,
        httpDetourOutbound,
        directOutbound,
      ],
    };

    return MtsBsChainBuildResult(configJson: config, chainedOutboundTags: chainedTags, sourceProtocols: protocols);
  }

  /// Extracts `anytls` and `vless` outbounds from either sing-box JSON or
  /// plain/base64 URI lists.
  static List<Map<String, dynamic>> extractCompatibleOutbounds(String rawContent) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) return const [];

    // 1. Try sing-box JSON format.
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final outbounds = decoded['outbounds'];
          if (outbounds is List) {
            return outbounds
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .where((e) => MtsBsChainConfig.supportedOutboundTypes.contains((e['type'] as String?)?.toLowerCase()))
                .toList();
          }
        }
      } catch (_) {
        // Fall through to URI line parser.
      }
    }

    // 2. Try plain or base64-encoded URI list.
    final text = _maybeDecodeBase64(trimmed);
    final result = <Map<String, dynamic>>[];
    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final lower = line.toLowerCase();
      if (lower.startsWith('vless://')) {
        final ob = _parseVlessUri(line);
        if (ob != null) result.add(ob);
      } else if (lower.startsWith('anytls://')) {
        final ob = _parseAnyTlsUri(line);
        if (ob != null) result.add(ob);
      }
    }
    return result;
  }

  static Map<String, dynamic>? _parseVlessUri(String line) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty) return null;
    final uuid = Uri.decodeComponent(uri.userInfo.split(':').first);
    if (uuid.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final tag = uri.hasFragment ? _safeDecode(uri.fragment) : 'vless-${uri.host}';

    final ob = <String, dynamic>{
      'type': 'vless',
      'tag': tag.isNotEmpty ? tag : 'vless-${uri.host}',
      'server': uri.host,
      'server_port': port,
      'uuid': uuid,
    };

    final flow = q['flow']?.trim();
    if (flow != null && flow.isNotEmpty) {
      ob['flow'] = flow;
    }

    final security = (q['security'] ?? '').toLowerCase();
    if (security == 'tls' || security == 'reality') {
      final tls = <String, dynamic>{
        'enabled': true,
        'server_name': (q['sni']?.isNotEmpty ?? false) ? q['sni'] : uri.host,
        if (q['allowInsecure'] == '1' || q['insecure'] == '1' || q['insecure'] == 'true') 'insecure': true,
      };
      final alpn = q['alpn']?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (alpn != null && alpn.isNotEmpty) tls['alpn'] = alpn;
      final fp = q['fp']?.trim();
      if (fp != null && fp.isNotEmpty) {
        tls['utls'] = {'enabled': true, 'fingerprint': fp};
      }
      if (security == 'reality') {
        tls['reality'] = {
          'enabled': true,
          if (q['pbk'] != null) 'public_key': q['pbk'],
          if (q['sid'] != null) 'short_id': q['sid'],
        };
      }
      ob['tls'] = tls;
    }

    final netType = (q['type'] ?? 'tcp').toLowerCase();
    if (netType == 'ws') {
      ob['transport'] = {
        'type': 'ws',
        'path': q['path'] ?? '/',
        if (q['host'] != null && q['host']!.isNotEmpty) 'headers': {'Host': q['host']},
      };
    } else if (netType == 'grpc') {
      ob['transport'] = {'type': 'grpc', 'service_name': q['serviceName'] ?? q['path'] ?? ''};
    } else if (netType == 'httpupgrade') {
      ob['transport'] = {
        'type': 'httpupgrade',
        'path': q['path'] ?? '/',
        if (q['host'] != null && q['host']!.isNotEmpty) 'host': q['host'],
      };
    }

    return ob;
  }

  static Map<String, dynamic>? _parseAnyTlsUri(String line) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty) return null;
    final password = Uri.decodeComponent(uri.userInfo);
    if (password.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final tag = uri.hasFragment ? _safeDecode(uri.fragment) : 'anytls-${uri.host}';

    final tls = <String, dynamic>{
      'enabled': true,
      'server_name': (q['sni']?.isNotEmpty ?? false) ? q['sni'] : uri.host,
      if (q['insecure'] == '1' || q['insecure'] == 'true' || q['allowInsecure'] == '1') 'insecure': true,
    };
    final alpn = q['alpn']?.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (alpn != null && alpn.isNotEmpty) tls['alpn'] = alpn;
    final fp = q['fp']?.trim();
    if (fp != null && fp.isNotEmpty) {
      tls['utls'] = {'enabled': true, 'fingerprint': fp};
    }

    return <String, dynamic>{
      'type': 'anytls',
      'tag': tag.isNotEmpty ? tag : 'anytls-${uri.host}',
      'server': uri.host,
      'server_port': port,
      'password': password,
      'tls': tls,
    };
  }

  static String _dedupSignature(Map<String, dynamic> ob) =>
      '${ob['type']}|${ob['server']}|${ob['server_port']}|${ob['uuid'] ?? ob['password'] ?? ''}';

  static String _safeDecode(String value) {
    try {
      return Uri.decodeComponent(value).trim();
    } catch (_) {
      return value.trim();
    }
  }

  static String _maybeDecodeBase64(String input) {
    if (input.contains('://')) return input;
    final normalized = input.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[A-Za-z0-9_\-+/]+=*$').hasMatch(normalized)) return input;
    try {
      final padded = normalized.padRight((normalized.length + 3) ~/ 4 * 4, '=');
      final bytes = base64Url.decode(padded.replaceAll('+', '-').replaceAll('/', '_'));
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.contains('://')) return text;
    } catch (_) {}
    return input;
  }
}
