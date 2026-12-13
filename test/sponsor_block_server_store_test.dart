import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/utils/sponsor_block_server_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeUrl', () {
    test('normalizes scheme, host, trailing slashes, and default ports', () {
      expect(
        SponsorBlockServerStore.normalizeUrl('https://bsb.0doo.dev/'),
        'https://bsb.0doo.dev',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('HTTPS://BSB.PRTS.CC:443///'),
        'https://bsb.prts.cc',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('https://example.com/bsb/'),
        'https://example.com/bsb',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('bsb.prts.cc'),
        'https://bsb.prts.cc',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('http://192.168.1.10:8080/'),
        'http://192.168.1.10:8080',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('http://localhost:80/'),
        'http://localhost',
      );
    });

    test('enforces httpsOnly and blocks private/local hosts for remote list', () {
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://bsb.prts.cc/',
          httpsOnly: true,
        ),
        'https://bsb.prts.cc',
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'http://bsb.prts.cc',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'bsb.prts.cc',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://localhost',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://127.0.0.1',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://192.168.1.1',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://10.0.0.1',
          httpsOnly: true,
        ),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl(
          'https://[::1]',
          httpsOnly: true,
        ),
        null,
      );
    });

    test('rejects malformed URLs, credentials, query, fragment, and whitespace', () {
      expect(SponsorBlockServerStore.normalizeUrl(''), null);
      expect(SponsorBlockServerStore.normalizeUrl('   '), null);
      expect(SponsorBlockServerStore.normalizeUrl('ftp://bsb.prts.cc'), null);
      expect(
        SponsorBlockServerStore.normalizeUrl('https://user:pass@bsb.prts.cc'),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('https://bsb.prts.cc?a=1'),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('https://bsb.prts.cc#hash'),
        null,
      );
      expect(
        SponsorBlockServerStore.normalizeUrl('https://bsb.prts.cc /api'),
        null,
      );
    });
  });

  group('isLegacyDefaultServer', () {
    test('matches old bsbsb.top default URLs only', () {
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer('https://www.bsbsb.top'),
        true,
      );
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer('https://www.bsbsb.top/'),
        true,
      );
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer('https://bsbsb.top'),
        true,
      );
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer('http://www.bsbsb.top'),
        true,
      );
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer('https://bsb.prts.cc'),
        false,
      );
      expect(
        SponsorBlockServerStore.isLegacyDefaultServer(
          'https://my.bsbsb.top',
        ),
        false,
      );
    });
  });

  group('parseServers', () {
    test('orders primaries before mirrors, normalizes URLs, deduplicates, and ignores unknown schemaVersion', () {
      final parsed = SponsorBlockServerStore.parseServers({
        'schemaVersion': 99,
        'servers': [
          {
            'owner': 'mirror1',
            'url': 'https://bsb.0doo.dev/',
            'role': 'mirror',
            'region': 'Cloudflare',
            'mode': 'upstream-first',
            'ipStack': 'All',
            'provider': {'name': 'Mirror One', 'url': ''},
          },
          {
            'owner': 'dup',
            'url': 'https://bsb.0doo.dev',
            'role': 'mirror',
          },
          {
            'owner': 'bad-http',
            'url': 'http://insecure.example.com',
            'role': 'mirror',
          },
          {
            'owner': 'bad-local',
            'url': 'https://127.0.0.1',
            'role': 'mirror',
          },
          {
            'owner': 'BilibiliSponsorBlock',
            'url': 'https://bsb.prts.cc',
            'role': 'primary',
            'region': 'SG',
            'mode': 'read-write',
            'ipStack': 'IPv4',
            'provider': {'name': 'Re:BilibiliSponsorBlock', 'url': ''},
          },
        ],
      });

      expect(parsed, isNotNull);
      expect(parsed!.length, 2);
      expect(parsed[0].isPrimary, true);
      expect(parsed[0].url, 'https://bsb.prts.cc');
      expect(parsed[0].title, 'Re:BilibiliSponsorBlock · SG');
      expect(parsed[0].metaSummary, '主站 · 可读写 · IPv4');
      expect(parsed[1].isPrimary, false);
      expect(parsed[1].url, 'https://bsb.0doo.dev');
      expect(parsed[1].title, 'Mirror One · Cloudflare');
      expect(parsed[1].metaSummary, '镜像 · 上游优先 · IPv4/IPv6');
    });

    test('returns null when payload is invalid or has no valid servers', () {
      expect(SponsorBlockServerStore.parseServers(null), null);
      expect(SponsorBlockServerStore.parseServers([]), null);
      expect(SponsorBlockServerStore.parseServers({'servers': []}), null);
      expect(
        SponsorBlockServerStore.parseServers({
          'servers': [
            {'url': 'http://only-http.example.com'},
          ],
        }),
        null,
      );
    });
  });

  group('bundled snapshot asset', () {
    test('assets/sponsor_block_servers.json parses cleanly and contains default primary', () {
      final raw = File('assets/sponsor_block_servers.json').readAsStringSync();
      final servers = SponsorBlockServerStore.parseServers(jsonDecode(raw));
      expect(servers, isNotNull);
      expect(servers!.isNotEmpty, true);
      expect(
        servers.any((s) => s.url == HttpString.sponsorBlockBaseUrl && s.isPrimary),
        true,
      );
      for (final server in servers) {
        expect(server.url.endsWith('/'), false);
      }
    });
  });
}
