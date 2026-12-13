import 'dart:ui';

import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SegmentType.aigc and SegmentSubCategory', () {
    test('matches BilibiliSponsorBlock plugin AIGC group definition', () {
      expect(SegmentType.aigc.title, 'AIGC内容');
      expect(SegmentType.aigc.shortTitle, 'AIGC');
      expect(SegmentType.aigc.color, const Color(0xFF7c4dff));
      expect(SegmentType.aigc.toActionType, const [ActionType.full]);
      expect(SegmentType.aigc.isFullVideoOnly, true);
      expect(SegmentType.aigc.isGroup, true);
      expect(
        SegmentType.aigc.subCategories.map((e) => e.name).toList(),
        const [
          'aigc_voiceover',
          'aigc_script',
          'aigc_video',
          'aigc_overall',
        ],
      );
      expect(SegmentType.exclusive_access.isFullVideoOnly, true);
      expect(SegmentType.exclusive_access.isGroup, false);
      expect(SegmentType.sponsor.isFullVideoOnly, false);
    });

    test('resolves sub-categories, single categories, and ignores unknown', () {
      final resolved = SegmentType.resolveCategory('aigc_voiceover');
      expect(resolved, isNotNull);
      expect(resolved!.type, SegmentType.aigc);
      expect(resolved.sub, SegmentSubCategory.aigc_voiceover);
      expect(resolved.sub!.title, 'AIGC内容 · 配音');
      expect(resolved.sub!.shortTitle, 'AIGC · 配音');

      final sponsor = SegmentType.resolveCategory('sponsor');
      expect(sponsor, isNotNull);
      expect(sponsor!.type, SegmentType.sponsor);
      expect(sponsor.sub, isNull);

      expect(SegmentType.resolveCategory('future_unknown_category'), isNull);
    });

    test('displayTitleOf formats sub-categories and falls back safely', () {
      expect(SegmentType.displayTitleOf('aigc_voiceover'), 'AIGC内容 · 配音');
      expect(SegmentType.displayTitleOf('aigc_script'), 'AIGC内容 · 文案');
      expect(SegmentType.displayTitleOf('aigc_video'), 'AIGC内容 · 视频');
      expect(SegmentType.displayTitleOf('aigc_overall'), 'AIGC内容 · 整体');
      expect(SegmentType.displayTitleOf('sponsor'), '赞助/恰饭');
      expect(SegmentType.displayTitleOf('custom_unknown'), 'custom_unknown');
    });

    test('normalizes full-video-only skip types to showOnly or disable', () {
      expect(SegmentType.aigc.defaultSkipType, SkipType.showOnly);
      expect(SegmentType.exclusive_access.defaultSkipType, SkipType.showOnly);
      expect(SegmentType.sponsor.defaultSkipType, SkipType.skipOnce);

      expect(
        SegmentType.aigc.normalizeSkipType(SkipType.alwaysSkip),
        SkipType.showOnly,
      );
      expect(
        SegmentType.aigc.normalizeSkipType(SkipType.skipOnce),
        SkipType.showOnly,
      );
      expect(
        SegmentType.aigc.normalizeSkipType(SkipType.disable),
        SkipType.disable,
      );
      expect(
        SegmentType.sponsor.normalizeSkipType(SkipType.alwaysSkip),
        SkipType.alwaysSkip,
      );
    });
  });

  group('PostSegmentModel.wireCategory', () {
    test('always emits sub-category wire ID for category groups', () {
      final defaultAigc = PostSegmentModel(
        segment: Pair(first: 0, second: 0),
        category: SegmentType.aigc,
        actionType: ActionType.full,
      );
      expect(defaultAigc.wireCategory, 'aigc_voiceover');

      final videoAigc = PostSegmentModel(
        segment: Pair(first: 0, second: 0),
        category: SegmentType.aigc,
        subCategory: SegmentSubCategory.aigc_video,
        actionType: ActionType.full,
      );
      expect(videoAigc.wireCategory, 'aigc_video');

      final sponsor = PostSegmentModel(
        segment: Pair(first: 10, second: 30),
        category: SegmentType.sponsor,
        actionType: ActionType.skip,
      );
      expect(sponsor.wireCategory, 'sponsor');
    });
  });
}
