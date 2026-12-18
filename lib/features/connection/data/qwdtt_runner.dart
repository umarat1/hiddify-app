import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hiddify/features/profile/data/custom_tunnel_link_parser.dart';

/// Abstraction over the embedded Android `libqwdtt.so` runner MethodChannel.
abstract interface class QwdttRunner {
  bool get isSupported;
  Future<List<int>> startTunnels(List<String> uris, {Duration timeout = const Duration(seconds: 35)});
  Future<void> stopAll();
}

class AndroidQwdttRunner implements QwdttRunner {
  AndroidQwdttRunner({MethodChannel? channel}) : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'app.hiddify.com/qwdtt_runner';

  final MethodChannel _channel;

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<List<int>> startTunnels(List<String> uris, {Duration timeout = const Duration(seconds: 35)}) async {
    if (!isSupported || uris.isEmpty) return const [];
    final result = await _channel.invokeMethod<List<dynamic>>('startTunnels', <String, dynamic>{
      'uris': uris,
      'timeoutMs': timeout.inMilliseconds,
    });
    if (result == null || result.length != uris.length) {
      throw StateError('qwdtt runner returned unexpected port list: $result');
    }
    return result.map((e) => (e as num).toInt()).toList(growable: false);
  }

  @override
  Future<void> stopAll() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('stopAll');
    } catch (_) {
      // Ignore shutdown errors if platform channel is unavailable (e.g. unit tests).
    }
  }
}

/// Result of rewriting a profile containing `qwdtt://` or `wdtt://` links into
/// a sing-box-compatible config pointing at local SOCKS5 ports.
class QwdttRewriteResult {
  const QwdttRewriteResult({required this.content, required this.isJson, required this.outboundTags});

  final String content;
  final bool isJson;
  final List<String> outboundTags;
}

/// Rewrites standalone or mixed profiles containing `qwdtt://` / `wdtt://` links
/// into valid local SOCKS5 outbounds (`127.0.0.1:<port>`) for `hiddify-core`.
abstract final class QwdttConfigRewriter {
  static QwdttRewriteResult rewrite({
    required String rawContent,
    required List<CustomTunnelLink> qwdttLinks,
    required List<int> socksPorts,
  }) {
    if (qwdttLinks.length != socksPorts.length) {
      throw ArgumentError(
        'qwdttLinks (${qwdttLinks.length}) and socksPorts (${socksPorts.length}) must have equal length',
      );
    }
    if (qwdttLinks.isEmpty) {
      return QwdttRewriteResult(
        content: rawContent,
        isJson: rawContent.trimLeft().startsWith('{'),
        outboundTags: const [],
      );
    }

    final trimmed = rawContent.trim();

    // Case 1: Existing sing-box JSON config (e.g. validated mixed subscription).
    if (trimmed.startsWith('{')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final outbounds = (decoded['outbounds'] is List)
            ? List<dynamic>.from(decoded['outbounds'] as List)
            : <dynamic>[];
        final existingTags = outbounds
            .whereType<Map>()
            .map((e) => e['tag']?.toString() ?? '')
            .where((t) => t.isNotEmpty)
            .toSet();
        final addedTags = <String>[];
        final addedOutbounds = <Map<String, dynamic>>[];

        for (var i = 0; i < qwdttLinks.length; i++) {
          final tag = _uniqueTag(qwdttLinks[i].name, existingTags, i);
          existingTags.add(tag);
          addedTags.add(tag);
          addedOutbounds.add(_socksOutbound(tag: tag, port: socksPorts[i]));
        }

        // Append new tags to existing selector/urltest groups so they appear in UI.
        for (final entry in outbounds) {
          if (entry is Map) {
            final type = entry['type']?.toString().toLowerCase();
            if ((type == 'selector' || type == 'urltest') && entry['outbounds'] is List) {
              final groupOutbounds = List<dynamic>.from(entry['outbounds'] as List);
              for (final tag in addedTags) {
                if (!groupOutbounds.contains(tag)) {
                  groupOutbounds.add(tag);
                }
              }
              entry['outbounds'] = groupOutbounds;
            }
          }
        }

        outbounds.addAll(addedOutbounds);
        decoded['outbounds'] = outbounds;
        return QwdttRewriteResult(
          content: const JsonEncoder.withIndent('  ').convert(decoded),
          isJson: true,
          outboundTags: addedTags,
        );
      }
    }

    // Case 2: Standalone qwdtt/wdtt profile (no standard lines) -> clean sing-box JSON.
    final extracted = CustomTunnelLinkParser.extractFromContent(rawContent);
    if (extracted.standardLines.isEmpty) {
      final usedTags = <String>{'proxy', 'auto', 'direct'};
      final socksOutbounds = <Map<String, dynamic>>[];
      final tags = <String>[];
      for (var i = 0; i < qwdttLinks.length; i++) {
        final tag = _uniqueTag(qwdttLinks[i].name, usedTags, i);
        usedTags.add(tag);
        tags.add(tag);
        socksOutbounds.add(_socksOutbound(tag: tag, port: socksPorts[i]));
      }

      final outbounds = <Map<String, dynamic>>[
        if (socksOutbounds.length > 1) {'type': 'selector', 'tag': 'proxy', 'outbounds': tags, 'default': tags.first},
        ...socksOutbounds,
        {'type': 'direct', 'tag': 'direct'},
      ];

      return QwdttRewriteResult(
        content: const JsonEncoder.withIndent('  ').convert(<String, dynamic>{'outbounds': outbounds}),
        isJson: true,
        outboundTags: tags,
      );
    }

    // Case 3: Mixed plain/base64 URI list -> replace qwdtt/wdtt lines with socks://127.0.0.1:<port>#<name>.
    final tags = <String>[];
    final lines = <String>[...extracted.standardLines];
    for (var i = 0; i < qwdttLinks.length; i++) {
      final name = _sanitizeTag(qwdttLinks[i].name, i);
      tags.add(name);
      lines.add('socks://127.0.0.1:${socksPorts[i]}#${Uri.encodeComponent(name)}');
    }
    return QwdttRewriteResult(content: lines.join('\n'), isJson: false, outboundTags: tags);
  }

  static Map<String, dynamic> _socksOutbound({required String tag, required int port}) => <String, dynamic>{
    'type': 'socks',
    'tag': tag,
    'server': '127.0.0.1',
    'server_port': port,
    'version': '5',
  };

  static String _sanitizeTag(String raw, int index) {
    final cleaned = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    return cleaned.isEmpty ? 'qWDTT-${index + 1}' : cleaned;
  }

  static String _uniqueTag(String raw, Set<String> used, int index) {
    final base = _sanitizeTag(raw, index);
    if (!used.contains(base)) return base;
    var n = 2;
    while (used.contains('$base ($n)')) {
      n++;
    }
    return '$base ($n)';
  }
}
