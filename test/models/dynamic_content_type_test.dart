import 'dart:typed_data';

import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Draw items carry img_src; opus pictures carry url or src.
final drawPic = <String, dynamic>{'img_src': 'https://i0.hdslb.com/a.jpg'};
final pic = <String, dynamic>{'url': 'https://i0.hdslb.com/a.jpg'};

Map<String, dynamic> dyn(
  String type, {
  String? text,
  List<dynamic>? nodes,
  Map<String, dynamic>? major,
  Map<String, dynamic>? orig,
}) => {
  'id_str': '1',
  'type': type,
  'modules': <String, dynamic>{
    'module_dynamic': <String, dynamic>{
      'major': ?major,
      'desc': ?(text == null && nodes == null
          ? null
          : <String, dynamic>{'text': ?text, 'rich_text_nodes': ?nodes}),
    },
  },
  'orig': ?orig,
};

Map<String, dynamic> word(String text, {List<dynamic>? nodes}) =>
    dyn('DYNAMIC_TYPE_WORD', text: text, nodes: nodes);

Map<String, dynamic> draw(List<dynamic> items, {String? text}) =>
    dyn('DYNAMIC_TYPE_DRAW', text: text, major: {
      'type': 'MAJOR_TYPE_DRAW',
      'draw': <String, dynamic>{'items': items},
    });

Map<String, dynamic> opusMajor(List<dynamic>? pics, [String? text]) => {
  'type': 'MAJOR_TYPE_OPUS',
  'opus': <String, dynamic>{
    'pics': ?pics,
    'summary': ?(text == null ? null : <String, dynamic>{'text': text}),
  },
};

Map<String, dynamic> opusWord(List<dynamic>? pics, [String? text]) =>
    dyn('DYNAMIC_TYPE_WORD', text: text, major: opusMajor(pics, text));

DynamicContentType? typeOf(Map<String, dynamic> json) =>
    DynamicItemModel.fromJson(json).contentType;

void main() {
  // GlobalData() is a singleton that reads Pref on construction: the setting box
  // supplies the filter mode, and the local cache box the blacklist. The widget
  // binding is reached through Pref.dynamicsWaterfallFlow -> DeviceUtils.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GStorage.setting = await Hive.openBox('settings', bytes: Uint8List(0));
    GStorage.localCache = await Hive.openBox('cache', bytes: Uint8List(0));
  });
  tearDownAll(Hive.close);

  group('content type', () {
    test('reliable evidence yields text or image', () {
      final cases = <(Map<String, dynamic>, DynamicContentType)>[
        (word('hello'), .text),
        // Rich text wording alone is still plain text.
        (word('hi', nodes: [{'orig_text': 'hi'}]), .text),
        (draw([drawPic]), .image),
        // An opus is text only when its picture list is explicitly empty.
        (opusWord([], 'plain'), .text),
        (opusWord([pic], 'caption'), .image),
        (word('hi', nodes: [
          {'type': 'RICH_TEXT_NODE_TYPE_VIEW_PICTURE', 'pics': [pic]},
        ]), .image),
      ];
      for (final (json, expected) in cases) {
        expect(typeOf(json), expected);
      }
    });

    test('missing, contradictory or foreign data stays unclassified', () {
      for (final json in [
        // A blank picture slot is not a picture.
        draw([{'img_src': '  '}], text: 'hi'),
        opusWord([<String, dynamic>{}], 'caption'),
        opusWord([]),
        opusWord(null, 'caption'),
        // A picture node without usable pictures must not degrade into text.
        word('hi', nodes: [{'type': 'RICH_TEXT_NODE_TYPE_VIEW_PICTURE'}]),
        // Types outside the text/image split, including an image-bearing
        // column article, are never classified.
        for (final type in [
          'DYNAMIC_TYPE_AV',
          'DYNAMIC_TYPE_LIVE',
          'DYNAMIC_TYPE_PGC',
          'DYNAMIC_TYPE_NONE',
        ])
          dyn(type),
        dyn('DYNAMIC_TYPE_ARTICLE', major: opusMajor([pic], 'article')),
        // The expired placeholder keeps its own wording instead of a type.
        dyn('DYNAMIC_TYPE_WORD', text: 'hi', major: {
          'type': 'MAJOR_TYPE_NONE',
          'none': {'tips': '已失效'},
        }),
      ]) {
        expect(typeOf(json), isNull);
      }
    });

    test('forward inherits the original classification', () {
      expect(
        typeOf(dyn('DYNAMIC_TYPE_FORWARD', orig: word('hi'))),
        DynamicContentType.text,
      );
      expect(
        typeOf(dyn('DYNAMIC_TYPE_FORWARD', orig: draw([drawPic]))),
        DynamicContentType.image,
      );
      // Unknown or absent original stays unclassified.
      expect(
        typeOf(dyn('DYNAMIC_TYPE_FORWARD', orig: dyn('DYNAMIC_TYPE_AV'))),
        isNull,
      );
      expect(typeOf(dyn('DYNAMIC_TYPE_FORWARD')), isNull);
    });
  });

  group('dynamic type filter', () {
    Map<String, dynamic> item(String id, int mid, Map<String, dynamic> json) {
      json['id_str'] = id;
      // An author is required for the blacklist and whitelist paths.
      (json['modules'] as Map<String, dynamic>)['module_author'] = {'mid': mid};
      return json;
    }

    final text = item('text', 1, word('text'));
    final image = item('image', 2, draw([drawPic]));
    // Any type outside this text/image split stays visible.
    final video = item('video', 3, dyn('DYNAMIC_TYPE_AV', text: 'video'));

    Future<void> setMode(DynamicFilterMode mode) =>
        GStorage.setting.put(SettingBoxKey.dynamicFilterMode, mode.index);

    void expectIds(List<String> expected) {
      final result = DynamicsDataModel.fromJson({
        'items': [text, image, video],
        'has_more': true,
        'offset': 'next',
      });
      expect(result.items!.map((e) => e.idStr).toList(), expected);
      // Filtering never rewrites the upstream cursor.
      expect(result.offset, 'next');
      expect(result.hasMore, isTrue);
    }

    tearDown(() async {
      await GStorage.setting.delete(SettingBoxKey.dynamicFilterMode);
      GlobalData().whitelistMids = {};
      DynamicsDataModel.dynamicsBlockedMids = {};
    });

    test(
      'three modes filter the existing list without changing its cursor',
      () async {
        for (final (mode, expected) in [
          (DynamicFilterMode.disabled, ['text', 'image', 'video']),
          (DynamicFilterMode.textOnly, ['image', 'video']),
          (DynamicFilterMode.imageAndText, ['video']),
        ]) {
          await setMode(mode);
          expectIds(expected);
        }
      },
    );

    test(
      'whitelist bypasses type filtering but not the existing blacklist',
      () async {
        await setMode(DynamicFilterMode.imageAndText);
        GlobalData().whitelistMids = {1: 'text author', 2: 'image author'};
        expectIds(['text', 'image', 'video']);
        // The pre-existing blacklist keeps its priority over the whitelist.
        DynamicsDataModel.dynamicsBlockedMids = {1};
        expectIds(['image', 'video']);
      },
    );

    test(
      'fully filtered page inherits loadNext and keeps its offset',
      () async {
        await setMode(DynamicFilterMode.imageAndText);
        for (final hasMore in [true, false]) {
          final result = DynamicsDataModel.fromJson({
            'items': [text, image],
            'has_more': hasMore,
            'offset': 'next',
          });
          expect(result.items, isEmpty);
          expect(result.loadNext, hasMore);
          expect(result.offset, 'next');
        }
      },
    );
  });

  group('filter settings', () {
    tearDown(() => GStorage.setting.delete(SettingBoxKey.dynamicFilterMode));

    test('defaults to disabled and falls back from unusable values', () async {
      // The mode is persisted by index, so the declared order is part of the contract.
      expect(DynamicFilterMode.values, const [
        DynamicFilterMode.imageAndText,
        DynamicFilterMode.textOnly,
        DynamicFilterMode.disabled,
      ]);
      expect(Pref.dynamicFilterMode, DynamicFilterMode.disabled);
      for (final mode in DynamicFilterMode.values) {
        await GStorage.setting.put(SettingBoxKey.dynamicFilterMode, mode.index);
        expect(Pref.dynamicFilterMode, mode);
      }
      for (final stored in <Object>[
        DynamicFilterMode.values.length,
        -1,
        'textOnly',
        true,
      ]) {
        await GStorage.setting.put(SettingBoxKey.dynamicFilterMode, stored);
        expect(Pref.dynamicFilterMode, DynamicFilterMode.disabled);
      }
    });
  });
}