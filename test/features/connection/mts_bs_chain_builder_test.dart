import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/connection/data/mts_bs_chain_builder.dart';

void main() {
  group('MtsBsChainBuilder', () {
    test('builds HTTP 192.168.192.192:80 detour chain over anytls and vless from sing-box JSON and URIs', () {
      final singboxProfile = jsonEncode({
        'outbounds': [
          {
            'type': 'anytls',
            'tag': 'Norway-AnyTLS',
            'server': 'no.example.com',
            'server_port': 443,
            'password': 'pw1',
            'tls': {'enabled': true, 'server_name': 'no.example.com'},
          },
          {
            'type': 'trojan',
            'tag': 'Should-Be-Ignored',
            'server': 'tr.example.com',
            'server_port': 443,
            'password': 'pw2',
          },
        ],
      });

      const uriProfile =
          'vless://11111111-1111-1111-1111-111111111111@ae.example.com:443?security=reality&sni=example.com&pbk=pub&sid=01&flow=xtls-rprx-vision#UAE-VLESS\n'
          'ss://YWVzLTI1Ni1nY206cGFzcw@ss.example.com:8388#Ignored-SS';

      final built = MtsBsChainBuilder.buildFromProfileContents([singboxProfile, uriProfile]);
      expect(built, isNotNull);
      expect(built!.chainedOutboundTags.length, 2);
      expect(built.sourceProtocols, containsAll(['anytls', 'vless']));

      final outbounds = (built.configJson['outbounds'] as List).cast<Map<String, dynamic>>();

      // 1. Verify HTTP proxy detour 192.168.192.192:80 exists.
      final httpProxy = outbounds.firstWhere((o) => o['tag'] == MtsBsChainConfig.proxyTag);
      expect(httpProxy['type'], 'http');
      expect(httpProxy['server'], '192.168.192.192');
      expect(httpProxy['server_port'], 80);

      // 2. Verify only anytls & vless were chained, each with detour = mts-bs-proxy.
      final chained = outbounds.where((o) => o['type'] == 'anytls' || o['type'] == 'vless').toList();
      expect(chained.length, 2);
      for (final ob in chained) {
        expect(ob['detour'], MtsBsChainConfig.proxyTag);
      }
      expect(outbounds.where((o) => o['type'] == 'trojan' || o['type'] == 'shadowsocks'), isEmpty);

      // 3. Verify urltest auto-selector includes all chained tags and is default in main selector.
      final urltest = outbounds.firstWhere((o) => o['tag'] == MtsBsChainConfig.autoGroupTag);
      expect(urltest['type'], 'urltest');
      expect(urltest['outbounds'], built.chainedOutboundTags);

      final selector = outbounds.firstWhere((o) => o['tag'] == MtsBsChainConfig.mainSelectorTag);
      expect(selector['type'], 'selector');
      expect(selector['default'], MtsBsChainConfig.autoGroupTag);
      expect((selector['outbounds'] as List).first, MtsBsChainConfig.autoGroupTag);
    });

    test('returns null when no anytls or vless outbounds exist', () {
      final onlyTrojan = jsonEncode({
        'outbounds': [
          {'type': 'trojan', 'tag': 't1', 'server': 'example.com', 'server_port': 443, 'password': 'x'},
        ],
      });
      expect(MtsBsChainBuilder.buildFromProfileContents([onlyTrojan, 'ss://abc@host:8388#s']), isNull);
    });
  });
}
