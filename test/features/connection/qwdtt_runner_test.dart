import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/connection/data/qwdtt_runner.dart';
import 'package:hiddify/features/profile/data/custom_tunnel_link_parser.dart';

void main() {
  group('QwdttConfigRewriter', () {
    test('rewrites standalone qwdtt:// profile into sing-box SOCKS5 JSON', () {
      const raw = 'qwdtt://config?peer=1.2.3.4:56000&pass=secret&hashes=h1&name=Turkey%20qWDTT';
      final extracted = CustomTunnelLinkParser.extractFromContent(raw);
      final res = QwdttConfigRewriter.rewrite(
        rawContent: raw,
        qwdttLinks: extracted.qwdttLinks,
        socksPorts: const [18081],
      );

      expect(res.isJson, isTrue);
      expect(res.outboundTags, ['Turkey qWDTT']);
      final decoded = jsonDecode(res.content) as Map<String, dynamic>;
      final outbounds = decoded['outbounds'] as List<dynamic>;
      final socks = outbounds.first as Map<String, dynamic>;
      expect(socks['type'], 'socks');
      expect(socks['tag'], 'Turkey qWDTT');
      expect(socks['server'], '127.0.0.1');
      expect(socks['server_port'], 18081);
      expect(socks['version'], '5');
    });

    test('rewrites multiple qwdtt/wdtt links with selector group', () {
      const raw = '''
qwdtt://config?peer=1.2.3.4:56000&pass=p1&hashes=h1&name=Node%20A
wdtt://5.6.7.8:56000:56001:9000:p2:h2#Node%20B
''';
      final extracted = CustomTunnelLinkParser.extractFromContent(raw);
      final res = QwdttConfigRewriter.rewrite(
        rawContent: raw,
        qwdttLinks: extracted.qwdttLinks,
        socksPorts: const [19001, 19002],
      );

      expect(res.isJson, isTrue);
      expect(res.outboundTags, ['Node A', 'Node B']);
      final decoded = jsonDecode(res.content) as Map<String, dynamic>;
      final outbounds = decoded['outbounds'] as List<dynamic>;
      final selector = outbounds.first as Map<String, dynamic>;
      expect(selector['type'], 'selector');
      expect(selector['outbounds'], ['Node A', 'Node B']);
    });

    test('rewrites mixed URI list preserving standard lines and converting qwdtt to socks://', () {
      const raw = '''
vless://11111111-1111-1111-1111-111111111111@no.example.com:443?security=tls#Norway
qwdtt://config?peer=1.2.3.4:56000&pass=secret&hashes=h1&name=UAE%20qWDTT
''';
      final extracted = CustomTunnelLinkParser.extractFromContent(raw);
      final res = QwdttConfigRewriter.rewrite(
        rawContent: raw,
        qwdttLinks: extracted.qwdttLinks,
        socksPorts: const [20456],
      );

      expect(res.isJson, isFalse);
      final lines = res.content.split('\n');
      expect(lines.length, 2);
      expect(lines[0], startsWith('vless://'));
      expect(lines[1], 'socks://127.0.0.1:20456#UAE%20qWDTT');
    });

    test('injects SOCKS5 outbounds into existing sing-box JSON and selector groups', () {
      final existingJson = jsonEncode({
        'outbounds': [
          {
            'type': 'selector',
            'tag': 'proxy',
            'outbounds': ['vless-1'],
          },
          {'type': 'vless', 'tag': 'vless-1', 'server': 'example.com', 'server_port': 443},
        ],
      });
      final link = CustomTunnelLinkParser.parseLine(
        'qwdtt://config?peer=1.2.3.4:56000&pass=secret&hashes=h1&name=qWDTT%20Bridge',
      )!;
      final res = QwdttConfigRewriter.rewrite(rawContent: existingJson, qwdttLinks: [link], socksPorts: const [21000]);

      expect(res.isJson, isTrue);
      final decoded = jsonDecode(res.content) as Map<String, dynamic>;
      final outbounds = decoded['outbounds'] as List<dynamic>;
      final selector = outbounds.first as Map<String, dynamic>;
      expect(selector['outbounds'], ['vless-1', 'qWDTT Bridge']);
      final added = outbounds.last as Map<String, dynamic>;
      expect(added['type'], 'socks');
      expect(added['server_port'], 21000);
    });
  });
}
