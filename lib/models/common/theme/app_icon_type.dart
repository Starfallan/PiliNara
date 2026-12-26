import 'dart:io' show Platform;

import 'package:PiliPlus/common/assets.dart';
import 'package:material_ui/material_ui.dart';

enum AppIconType {
  defaultIcon(
    id: 'default',
    label: '默认图标',
    androidDesc: '跟随系统取色',
    iosDesc: '经典默认',
    previewAsset: null,
    accentColor: Color(0xFF5CB67B),
  ),
  tvPink(
    id: 'tv_pink',
    label: '小电视 · 粉',
    androidDesc: '樱花粉复古电视',
    iosDesc: '樱花粉复古电视',
    previewAsset: Assets.logoPresetTvPink,
    accentColor: Color(0xFFFB7299),
  ),
  tvGreen(
    id: 'tv_green',
    label: '小电视 · 绿',
    androidDesc: '亮翠绿复古电视',
    iosDesc: '亮翠绿复古电视',
    previewAsset: Assets.logoPresetTvGreen,
    accentColor: Color(0xFF15BF8B),
  ),
  wordmarkPink(
    id: 'wordmark_pink',
    label: '字母标 · 粉',
    androidDesc: '樱花粉手绘字母',
    iosDesc: '樱花粉手绘字母',
    previewAsset: Assets.logoPresetWordmarkPink,
    accentColor: Color(0xFFFB7299),
  ),
  wordmarkGreen(
    id: 'wordmark_green',
    label: '字母标 · 绿',
    androidDesc: '亮翠绿手绘字母',
    iosDesc: '亮翠绿手绘字母',
    previewAsset: Assets.logoPresetWordmarkGreen,
    accentColor: Color(0xFF15BF8B),
  );

  const AppIconType({
    required this.id,
    required this.label,
    required this.androidDesc,
    required this.iosDesc,
    required this.previewAsset,
    required this.accentColor,
  });

  final String id;
  final String label;
  final String androidDesc;
  final String iosDesc;
  final String? previewAsset;
  final Color accentColor;

  String get description => Platform.isAndroid ? androidDesc : iosDesc;

  static AppIconType fromId(String? id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return defaultIcon;
  }
}
