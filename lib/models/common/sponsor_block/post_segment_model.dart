import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';

class PostSegmentModel {
  PostSegmentModel({
    required this.segment,
    required this.category,
    required this.actionType,
    this.subCategory,
  });
  Pair<double, double> segment;
  SegmentType category;
  SegmentSubCategory? subCategory;
  ActionType actionType;

  /// 提交到服务端的真实 category ID（类别组必须提交子项 ID）
  String get wireCategory {
    if (category.isGroup) {
      final sub = subCategory;
      if (sub != null && sub.group == category) {
        return sub.name;
      }
      return category.subCategories.first.name;
    }
    return category.name;
  }
}
