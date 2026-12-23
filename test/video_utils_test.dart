import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    // 静态字段先赋值，避免触发 Pref/Hive 的惰性初始化
    VideoUtils.cdnService = CDNService.ali;
    VideoUtils.customCDNUrl = null;
    VideoUtils.disableAudioCDN = false;
  });

  group('normalizeCustomCDNHost', () {
    test('extracts host from full URL', () {
      expect(
        VideoUtils.normalizeCustomCDNHost('https://example.cdn.test/path?a=1'),
        'example.cdn.test',
      );
    });

    test('accepts bare host with surrounding spaces', () {
      expect(
        VideoUtils.normalizeCustomCDNHost(' example.cdn.test '),
        'example.cdn.test',
      );
    });

    test('rejects host with path/query and blank input', () {
      expect(VideoUtils.normalizeCustomCDNHost('example.cdn.test/'), null);
      expect(VideoUtils.normalizeCustomCDNHost('a.b/c?d=1'), null);
      expect(VideoUtils.normalizeCustomCDNHost(''), null);
      expect(VideoUtils.normalizeCustomCDNHost('   '), null);
      expect(VideoUtils.normalizeCustomCDNHost(null), null);
    });
  });

  group('getCdnUrl custom host', () {
    const mirrorUrl =
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s?e=1';
    const bcacheUrl =
        'https://cn-sh-ct-01-01.bilivideo.com/upgcxcode/12/34/video.m4s?e=1';

    test('replaces mirror host with explicit custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.cos,
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('replaces bcache upgcxcode host with custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [bcacheUrl],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('global custom host bypasses baseUrl/backupUrl semantics', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.baseUrl,
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.backupUrl,
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('applyCustomCDN: false ignores global custom host', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.cos,
          applyCustomCDN: false,
        ),
        'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('audio with disableAudioCDN ignores custom host', () {
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      VideoUtils.disableAudioCDN = true;
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.ali,
          isAudio: true,
        ),
        mirrorUrl,
      );
    });

    test('api-like urls are skipped', () {
      expect(
        VideoUtils.getCdnUrl(
          [
            'https://api.bilibili.com/x/player/playurl?cid=1',
            mirrorUrl,
          ],
          customHost: 'custom.cdn.test',
        ),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });

    test('blocked-prefix host falls back to builtin replacement', () {
      expect(
        VideoUtils.getCdnUrl(
          ['https://bvc1.akamaized.net/upgcxcode/12/34/video.m4s'],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s',
      );
    });

    test('forged suffix host is not replaced with custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          ['https://bilivideo.evil.com/upgcxcode/12/34/video.m4s'],
          defaultCDNService: CDNService.ali,
          customHost: 'custom.cdn.test',
        ),
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/12/34/video.m4s',
      );
    });

    test('without custom host keeps builtin behavior', () {
      expect(
        VideoUtils.getCdnUrl([mirrorUrl], defaultCDNService: CDNService.cos),
        'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/12/34/video.m4s?e=1',
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.backupUrl,
        ),
        mirrorUrl,
      );
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl],
          defaultCDNService: CDNService.baseUrl,
        ),
        mirrorUrl,
      );
    });

    test('custom host bypasses akamai enum semantics', () {
      VideoUtils.cdnService = CDNService.akamai;
      VideoUtils.customCDNUrl = 'custom.cdn.test';
      const akamaiUrl =
          'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/12/34/video.m4s?os=akam';
      expect(
        VideoUtils.getCdnUrl([mirrorUrl, akamaiUrl]),
        'https://custom.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
      VideoUtils.customCDNUrl = null;
      expect(
        VideoUtils.getCdnUrl(
          [mirrorUrl, akamaiUrl],
          customHost: 'probe.cdn.test',
        ),
        'https://probe.cdn.test/upgcxcode/12/34/video.m4s?e=1',
      );
    });
  });

  group('getCdnUrl mcdn port and fallback handling', () {
    const mcdnPortUrl =
        'https://xy1x2x3x4xy.mcdn.bilivideo.cn:4483/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali';
    const httpMcdnPortUrl =
        'http://xy1x2x3x4xy.mcdn.bilivideo.cn:4483/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali';
    const mcdnMirrorUrl =
        'https://upos-sz-mirrorcoso1.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=cos';
    const ipMcdnPortUrl =
        'https://114.114.114.114:4483/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn';

    test('strips non-standard port when replacing mcdn with builtin mirror', () {
      expect(
        VideoUtils.getCdnUrl(
          [mcdnPortUrl],
          defaultCDNService: CDNService.alib,
        ),
        'https://upos-sz-mirroralib.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali',
      );
    });

    test('strips non-standard port when backupUrl falls back to ali', () {
      expect(
        VideoUtils.getCdnUrl(
          [mcdnPortUrl],
          defaultCDNService: CDNService.backupUrl,
        ),
        'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali',
      );
    });

    test('strips non-standard port when replacing mcdn with custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [mcdnPortUrl],
          defaultCDNService: CDNService.backupUrl,
          customHost: 'cn-sh-ct-01-01.bilivideo.com',
        ),
        'https://cn-sh-ct-01-01.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali',
      );
    });

    test('normalizes http scheme and port to https default port', () {
      expect(
        VideoUtils.getCdnUrl(
          [httpMcdnPortUrl],
          defaultCDNService: CDNService.alib,
        ),
        'https://upos-sz-mirroralib.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=ali',
      );
      expect(
        VideoUtils.getCdnUrl(
          [ipMcdnPortUrl],
          defaultCDNService: CDNService.alib,
          customHost: 'cn-sh-ct-01-01.bilivideo.com',
        ),
        'https://upos-sz-mirroralib.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn',
      );
    });

    test('disableAudioCDN preserves original mcdn url including port', () {
      VideoUtils.disableAudioCDN = true;
      VideoUtils.customCDNUrl = 'cn-sh-ct-01-01.bilivideo.com';
      expect(
        VideoUtils.getCdnUrl(
          [mcdnPortUrl],
          defaultCDNService: CDNService.alib,
          isAudio: true,
        ),
        mcdnPortUrl,
      );
    });

    test('prefers mirror os=mcdn candidate regardless of order', () {
      const expected =
          'https://upos-sz-mirroralib.bilivideo.com/upgcxcode/72/61/44695816172/44695816172-1-30280.m4s?os=mcdn&og=cos';
      expect(
        VideoUtils.getCdnUrl(
          [mcdnMirrorUrl, mcdnPortUrl],
          defaultCDNService: CDNService.alib,
        ),
        expected,
      );
      expect(
        VideoUtils.getCdnUrl(
          [mcdnPortUrl, mcdnMirrorUrl],
          defaultCDNService: CDNService.alib,
        ),
        expected,
      );
    });

    const edgeTypeALr =
        'https://nqys06l.edge.mountaintoys.cn:4483/upgcxcode/08/52/44671895208/44671895208_qe1-1-30080.m4s'
        '?e=sig&deadline=1798047847&trid=0000ebee&os=mcdn&sche=lr&uparams=e,deadline,trid,os&upsig=abc';
    const edgeTypeARspull =
        'https://b-baaaz.edge.mountaintoys.cn:4483/upgcxcode/08/52/44671895208/44671895208_qe1-1-30080.m4s'
        '?e=sig&deadline=1798047847&trid=0000ebee&os=mcdn&sche=rspull&uparams=e,deadline,trid,os&upsig=abc';
    const edgeTypeBV1Resource =
        'https://xy120x222x159x49xy.edge.mountaintoys.cn:8082/v1/resource/upgcxcode/08/52/44671895208/44671895208_qe1-1-30280.m4s'
        '?e=sig%3D&deadline=1798047847&os=mcdn&sche=rspull&sign=fccd03&traceid=tr123&uparams=e%2Cdeadline%2Ctrid%2Cos&upsig=def';
    const missingTridUpgcxcode =
        'https://xy120x222x159x49xy.edge.mountaintoys.cn:4483/upgcxcode/08/52/44671895208/44671895208_qe1-1-30280.m4s'
        '?e=sig&deadline=1798047847&os=mcdn&uparams=e,deadline,trid,os&upsig=def';

    test('replaces edge.mountaintoys.cn subdomain type A with builtin or custom host', () {
      expect(
        VideoUtils.getCdnUrl(
          [edgeTypeALr],
          defaultCDNService: CDNService.hw_08c,
        ),
        'https://upos-sz-mirror08c.bilivideo.com/upgcxcode/08/52/44671895208/44671895208_qe1-1-30080.m4s'
        '?e=sig&deadline=1798047847&trid=0000ebee&os=mcdn&sche=lr&uparams=e,deadline,trid,os&upsig=abc',
      );
      expect(
        VideoUtils.getCdnUrl(
          [edgeTypeARspull],
          defaultCDNService: CDNService.backupUrl,
          customHost: 'cn-sh-ct-01-01.bilivideo.com',
        ),
        'https://cn-sh-ct-01-01.bilivideo.com/upgcxcode/08/52/44671895208/44671895208_qe1-1-30080.m4s'
        '?e=sig&deadline=1798047847&trid=0000ebee&os=mcdn&sche=rspull&uparams=e,deadline,trid,os&upsig=abc',
      );
    });

    test('skips v1/resource type B and selects later replaceable type A', () {
      expect(
        VideoUtils.getCdnUrl(
          [edgeTypeBV1Resource, edgeTypeALr],
          defaultCDNService: CDNService.hw_08c,
        ),
        'https://upos-sz-mirror08c.bilivideo.com/upgcxcode/08/52/44671895208/44671895208_qe1-1-30080.m4s'
        '?e=sig&deadline=1798047847&trid=0000ebee&os=mcdn&sche=lr&uparams=e,deadline,trid,os&upsig=abc',
      );
    });

    test('preserves v1/resource type B or missing-trid url when no replaceable candidate exists', () {
      expect(
        VideoUtils.getCdnUrl(
          [edgeTypeBV1Resource],
          defaultCDNService: CDNService.hw_08c,
        ),
        edgeTypeBV1Resource,
      );
      expect(
        VideoUtils.getCdnUrl(
          [missingTridUpgcxcode],
          defaultCDNService: CDNService.hw_08c,
        ),
        missingTridUpgcxcode,
      );
    });
  });

  group('openFailureHint', () {
    test('reports custom host when set', () {
      VideoUtils.cdnService = CDNService.alib;
      VideoUtils.customCDNUrl = 'cn-sh-ct-01-01.bilivideo.com';
      final (msg, duration) = VideoUtils.openFailureHint();
      expect(msg, contains('cn-sh-ct-01-01.bilivideo.com'));
      expect(duration, const Duration(milliseconds: 3000));
    });

    test('reports builtin non-baseUrl cdn service', () {
      VideoUtils.cdnService = CDNService.alib;
      VideoUtils.customCDNUrl = null;
      final (msg, duration) = VideoUtils.openFailureHint();
      expect(msg, contains(CDNService.alib.desc));
      expect(duration, const Duration(milliseconds: 3000));
    });

    test('keeps brief generic hint for baseUrl', () {
      VideoUtils.cdnService = CDNService.baseUrl;
      VideoUtils.customCDNUrl = null;
      final (msg, duration) = VideoUtils.openFailureHint();
      expect(msg, '视频链接打开失败，重试中');
      expect(duration, const Duration(milliseconds: 500));
    });
  });
}
