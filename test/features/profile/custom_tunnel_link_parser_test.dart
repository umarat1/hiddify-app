import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/profile/data/custom_tunnel_link_parser.dart';

void main() {
  group('CustomTunnelLinkParser', () {
    test('parses qwdtt://config link with peer, hashes, workers, port, and name', () {
      const link =
          'qwdtt://config?peer=fra.example.com:56000&pass=secretpass&hashes=h1,h2,h3&port=9000&workers=16&name=France%205';
      final parsed = CustomTunnelLinkParser.parseLine(link);
      expect(parsed, isNotNull);
      expect(parsed!.kind, CustomTunnelKind.qwdtt);
      expect(parsed.isQwdttTunnel, isTrue);
      expect(parsed.scheme, 'qwdtt');
      expect(parsed.endpoint, 'fra.example.com:56000');
      expect(parsed.localPort, 9000);
      expect(parsed.workers, 16);
      expect(parsed.vkHashesCount, 3);
      expect(parsed.name, 'France 5');
    });

    test('parses legacy colon-delimited wdtt:// link', () {
      const link = 'wdtt://1.2.3.4:56000:56001:9000:mypass:vkhash1#Legacy%20WDTT';
      final parsed = CustomTunnelLinkParser.parseLine(link);
      expect(parsed, isNotNull);
      expect(parsed!.kind, CustomTunnelKind.wdtt);
      expect(parsed.isQwdttTunnel, isTrue);
      expect(parsed.endpoint, '1.2.3.4:56000');
      expect(parsed.localPort, 9000);
      expect(parsed.vkHashesCount, 1);
      expect(parsed.name, 'Legacy WDTT');
    });

    test('parses wdtt:// link with authority and fragment', () {
      const link = 'wdtt://norway.example.com:443?pass=abc#Norway%20WDTT';
      final parsed = CustomTunnelLinkParser.parseLine(link);
      expect(parsed, isNotNull);
      expect(parsed!.kind, CustomTunnelKind.wdtt);
      expect(parsed.isQwdttTunnel, isTrue);
      expect(parsed.endpoint, 'norway.example.com:443');
      expect(parsed.name, 'Norway WDTT');
    });

    test('parses encrypted MRTT VK Team link (mrtt://<base64url>)', () {
      const link = 'mrtt://QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo0NTY3ODkw#VK%20Team%20Node';
      final parsed = CustomTunnelLinkParser.parseLine(link);
      expect(parsed, isNotNull);
      expect(parsed!.kind, CustomTunnelKind.vkTeam);
      expect(parsed.isQwdttTunnel, isFalse);
      expect(parsed.isEncryptedPayload, isTrue);
      expect(parsed.name, 'VK Team Node');
    });

    test('parses csqtt:// and vkteam:// VK Team links', () {
      const csqtt = 'csqtt://?v=2&host=tr.example.com&peer=46000&password=pw&hashes=a1,b2';
      final p1 = CustomTunnelLinkParser.parseLine(csqtt);
      expect(p1, isNotNull);
      expect(p1!.kind, CustomTunnelKind.vkTeam);
      expect(p1.endpoint, 'tr.example.com:46000');
      expect(p1.vkHashesCount, 2);

      const vkteam = 'vkteam://?host=ae.example.com&peer=443&hashes=x1#UAE%20VK';
      final p2 = CustomTunnelLinkParser.parseLine(vkteam);
      expect(p2, isNotNull);
      expect(p2!.kind, CustomTunnelKind.vkTeam);
      expect(p2.name, 'UAE VK');
    });

    test('rejects unknown or malformed links', () {
      expect(CustomTunnelLinkParser.parseLine('vless://uuid@host:443#test'), isNull);
      expect(CustomTunnelLinkParser.parseLine('qwdtt://'), isNull);
      expect(CustomTunnelLinkParser.parseLine('mrtt://short'), isNull);
      expect(CustomTunnelLinkParser.parseLine('not a link'), isNull);
    });

    test('marks qWDTT-only profiles as supported and VK Team-only as unsupported', () {
      const qwdttOnly = 'qwdtt://config?peer=1.2.3.4:56000&pass=secret&hashes=h1&name=MyNode';
      final qwdttExt = CustomTunnelLinkParser.extractFromContent(qwdttOnly);
      expect(qwdttExt.isOnlyUnsupportedVkTeam, isFalse);
      expect(qwdttExt.qwdttLinks.length, 1);
      final qwdttHeaders = CustomTunnelLinkParser.buildMetadataHeaders(
        qwdttExt.links,
        coreUnsupportedOnly: qwdttExt.isOnlyUnsupportedVkTeam,
      );
      expect(CustomTunnelLinkParser.isCoreUnsupportedProfile(qwdttHeaders), isFalse);
      expect(CustomTunnelLinkParser.qwdttUrisFromHeaders(qwdttHeaders), [qwdttOnly]);

      // Legacy v6.0.0-cloud-glass.2 DB row that had unsupportedCore=true for qWDTT:
      expect(
        CustomTunnelLinkParser.isCoreUnsupportedProfile({
          CustomTunnelLinkParser.headerUnsupportedCore: true,
          CustomTunnelLinkParser.headerKinds: 'qWDTT',
        }),
        isFalse,
      );

      // VK Team-only profile stays flagged as unsupported:
      const mrttOnly = 'mrtt://QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo0NTY3ODkw#VK%20Bridge';
      final mrttExt = CustomTunnelLinkParser.extractFromContent(mrttOnly);
      expect(mrttExt.isOnlyUnsupportedVkTeam, isTrue);
      final mrttHeaders = CustomTunnelLinkParser.buildMetadataHeaders(
        mrttExt.links,
        coreUnsupportedOnly: mrttExt.isOnlyUnsupportedVkTeam,
      );
      expect(CustomTunnelLinkParser.isCoreUnsupportedProfile(mrttHeaders), isTrue);
    });

    test('extracts custom tunnel links from base64 mixed subscription cleanly', () {
      const plain = '''
vless://11111111-1111-1111-1111-111111111111@no.example.com:443?security=tls#Norway
qwdtt://?peer=tr.example.com:56000&pass=secret&hashes=h1&name=Turkey%20qWDTT
mrtt://QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo0NTY3ODkw#VK%20Bridge
''';
      final b64 = base64Encode(utf8.encode(plain));
      final extracted = CustomTunnelLinkParser.extractFromContent(b64);
      expect(extracted.links.length, 2);
      expect(extracted.qwdttLinks.length, 1);
      expect(extracted.standardLines.length, 1);
      expect(extracted.isOnlyCustomLinks, isFalse);
      expect(extracted.isOnlyUnsupportedVkTeam, isFalse);

      final headers = CustomTunnelLinkParser.buildMetadataHeaders(
        extracted.links,
        coreUnsupportedOnly: extracted.isOnlyUnsupportedVkTeam,
      );
      expect(CustomTunnelLinkParser.isCoreUnsupportedProfile(headers), isFalse);
      expect(CustomTunnelLinkParser.customKindsBadge(headers), 'VK Team, qWDTT');
    });
  });
}
