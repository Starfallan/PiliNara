import 'package:PiliPlus/models/common/enum_with_label.dart';

enum DynamicsTabType implements EnumWithLabel {
  all('全部'),
  video('投稿'),
  pgc('番剧'),
  article('专栏'),
  up('UP'),
  ;

  @override
  final String label;
  const DynamicsTabType(this.label);
}

// 枚举顺序与持久化索引一致。
enum DynamicFilterMode implements EnumWithLabel {
  imageAndText('图文'), // 同时过滤纯文字动态
  textOnly('仅文字'),
  disabled('禁用'),
  ;

  @override
  final String label;
  const DynamicFilterMode(this.label);
}
