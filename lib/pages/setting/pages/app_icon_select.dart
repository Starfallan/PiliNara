import 'dart:io' show File, Platform;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/theme/app_icon_type.dart';
import 'package:PiliPlus/utils/app_icon_utils.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

enum _PreviewShape {
  squircle('圆角方', Icons.rounded_corner_rounded),
  circle('圆形', Icons.circle_outlined);

  const _PreviewShape(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppIconSelectPage extends StatefulWidget {
  const AppIconSelectPage({super.key});

  @override
  State<AppIconSelectPage> createState() => _AppIconSelectPageState();
}

class _AppIconSelectPageState extends State<AppIconSelectPage> {
  final _imagePicker = ImagePicker();
  final _shortcutNameController = TextEditingController(
    text: Constants.appName,
  );

  AppIconType _activeIcon = AppIconType.fromId(Pref.appIcon);
  AppIconType _selectedIcon = AppIconType.fromId(Pref.appIcon);
  _PreviewShape _previewShape = Platform.isIOS
      ? _PreviewShape.squircle
      : _PreviewShape.circle;
  bool? _previewDarkWallpaper;

  bool _isApplying = false;
  bool _pinShortcutSupported = true;
  bool _previewingCustomShortcut = false;
  bool _customAdaptivePadding = false;
  String? _customImagePath;

  @override
  void initState() {
    super.initState();
    _loadPlatformState();
  }

  Future<void> _loadPlatformState() async {
    final current = await AppIconUtils.getAppIcon();
    final pinSupported = Platform.isAndroid
        ? await AppIconUtils.isPinShortcutSupported()
        : false;
    if (!mounted) return;
    setState(() {
      _activeIcon = current;
      _selectedIcon = current;
      _pinShortcutSupported = pinSupported;
    });
  }

  @override
  void dispose() {
    _shortcutNameController.dispose();
    if (_customImagePath != null) {
      File(_customImagePath!).tryDel();
    }
    super.dispose();
  }

  Future<void> _applySelectedIcon() async {
    if (_isApplying || _selectedIcon == _activeIcon) return;

    if (Platform.isAndroid) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: AppIconPreviewBadge(
            type: _selectedIcon,
            size: 56,
            isCircle: _previewShape == _PreviewShape.circle,
          ),
          title: Text('切换为「${_selectedIcon.label}」？'),
          content: const Text(
            'Android 更换应用图标时，系统会刷新桌面入口，应用可能会短暂关闭；部分系统桌面可能需要数秒才会更新图标，或将图标移出原文件夹。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                '取消',
                style: TextStyle(color: ColorScheme.of(context).outline),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认更换'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _isApplying = true);
    final ok = await AppIconUtils.setAppIcon(_selectedIcon);
    if (!mounted) return;
    setState(() {
      _isApplying = false;
      if (ok) {
        _activeIcon = _selectedIcon;
      }
    });
    if (ok) {
      SmartDialog.showToast(
        Platform.isAndroid ? '已切换图标，返回桌面后稍候片刻即可刷新' : '应用图标已更新',
      );
    } else {
      SmartDialog.showToast('切换图标失败，请检查系统是否支持');
    }
  }

  Future<void> _pickCustomImage() async {
    final theme = Theme.of(context);
    try {
      final pickedFile = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
        requestFullMetadata: false,
      );
      if (pickedFile == null || !mounted) return;

      String imgPath = pickedFile.path;
      final croppedFile = await ImageCropper.platform.cropImage(
        sourcePath: imgPath,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: '裁剪为正方形图标',
            toolbarColor: theme.colorScheme.secondaryContainer,
            toolbarWidgetColor: theme.colorScheme.onSecondaryContainer,
            statusBarLight: theme.isLight,
            aspectRatioPresets: const [CropAspectRatioPreset.square],
            lockAspectRatio: true,
            hideBottomControls: true,
            initAspectRatio: CropAspectRatioPreset.square,
          ),
        ],
      );
      if (!mounted) return;
      if (croppedFile != null) {
        File(imgPath).tryDel();
        imgPath = croppedFile.path;
      }

      final previous = _customImagePath;
      setState(() {
        _customImagePath = imgPath;
        _previewingCustomShortcut = true;
      });
      if (previous != null && previous != imgPath) {
        File(previous).tryDel();
      }
    } catch (e) {
      SmartDialog.showToast('选择图片失败：$e');
    }
  }

  Future<void> _createCustomShortcut() async {
    final imgPath = _customImagePath;
    if (imgPath == null || !File(imgPath).existsSync()) {
      SmartDialog.showToast('请先选择一张图标图片');
      return;
    }
    final label = _shortcutNameController.text.trim().isEmpty
        ? Constants.appName
        : _shortcutNameController.text.trim();
    final ok = await AppIconUtils.createCustomShortcut(
      label: label,
      iconPath: imgPath,
      adaptive: _customAdaptivePadding,
    );
    if (!mounted) return;
    if (ok) {
      SmartDialog.showToast('已发送添加到桌面请求；若未弹出确认，请在系统权限中开启「桌面快捷方式」');
    } else {
      SmartDialog.showToast('当前桌面不支持添加自定义快捷方式');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final isDarkPreview =
        _previewDarkWallpaper ?? (theme.brightness == Brightness.dark);
    final showFloatingApply =
        !_previewingCustomShortcut && _selectedIcon != _activeIcon;

    return SimpleScaffold(
      appBar: AppBar(title: const Text('应用图标')),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  viewPadding.left + 16,
                  12,
                  viewPadding.right + 16,
                  viewPadding.bottom + (showFloatingApply ? 104 : 36),
                ),
                children: [
                  _buildHeroPreviewCard(theme, colorScheme, isDarkPreview),
                  const SizedBox(height: 16),
                  _buildPresetsCard(theme, colorScheme, isDarkPreview),
                  if (Platform.isAndroid) ...[
                    const SizedBox(height: 16),
                    _buildCustomShortcutCard(theme, colorScheme),
                  ],
                ],
              ),
            ),
          ),
          Positioned(
            left: viewPadding.left + 20,
            right: viewPadding.right + 20,
            bottom: viewPadding.bottom + 16,
            child: IgnorePointer(
              ignoring: !showFloatingApply,
              child: AnimatedSlide(
                offset: showFloatingApply
                    ? Offset.zero
                    : const Offset(0, 1.35),
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: showFloatingApply ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(999),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.shadow.withValues(alpha: 0.22),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                            ),
                            onPressed: _isApplying ? null : _applySelectedIcon,
                            icon: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 20,
                            ),
                            label: Text(
                              _isApplying
                                  ? '正在切换…'
                                  : '应用「${_selectedIcon.label}」',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroPreviewCard(
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDarkPreview,
  ) {
    final isCircle = _previewShape == _PreviewShape.circle;
    final customReady =
        _previewingCustomShortcut &&
        _customImagePath != null &&
        File(_customImagePath!).existsSync();
    final previewLabel = customReady
        ? (_shortcutNameController.text.trim().isEmpty
              ? Constants.appName
              : _shortcutNameController.text.trim())
        : Constants.appName;

    final wallColors = isDarkPreview
        ? [
            Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.24),
              const Color(0xFF141820),
            ),
            const Color(0xFF0E1117),
          ]
        : [
            Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.16),
              const Color(0xFFEFF4FB),
            ),
            Color.alphaBlend(
              colorScheme.tertiary.withValues(alpha: 0.12),
              const Color(0xFFF7F9FC),
            ),
          ];

    final mockLabelColor = isDarkPreview
        ? Colors.white.withValues(alpha: 0.92)
        : const Color(0xFF1D2430);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Icon(
                Icons.smartphone_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  customReady ? '桌面效果预览 · 自定义快捷方式' : '桌面效果预览',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (customReady)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: .compact,
                    tapTargetSize: .shrinkWrap,
                  ),
                  onPressed: () =>
                      setState(() => _previewingCustomShortcut = false),
                  child: const Text('预览预设'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: wallColors,
              ),
              borderRadius: const BorderRadius.all(Radius.circular(22)),
              border: Border.all(
                color: (isDarkPreview ? Colors.white : Colors.black).withValues(
                  alpha: 0.08,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Column(
              children: [
                // Mock home screen dock row
                Row(
                  mainAxisAlignment: .spaceEvenly,
                  crossAxisAlignment: .start,
                  children: [
                    _MockDesktopApp(
                      icon: Icons.photo_camera_rounded,
                      label: '相机',
                      bg: isDarkPreview
                          ? const Color(0xFF2B313C)
                          : const Color(0xFFE3E8F0),
                      fg: isDarkPreview
                          ? const Color(0xFFD5DCE6)
                          : const Color(0xFF475569),
                      isCircle: isCircle,
                      labelColor: mockLabelColor,
                    ),
                    // Highlighted target PiliNara icon
                    Column(
                      mainAxisSize: .min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeIn,
                          transitionBuilder: (child, anim) => ScaleTransition(
                            scale: Tween<double>(
                              begin: 0.86,
                              end: 1.0,
                            ).animate(anim),
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                          child: DecoratedBox(
                            key: ValueKey(
                              '${customReady ? _customImagePath : _selectedIcon.id}_${isCircle}_${isDarkPreview}_$_customAdaptivePadding',
                            ),
                            decoration: BoxDecoration(
                              shape: isCircle
                                  ? BoxShape.circle
                                  : BoxShape.rectangle,
                              borderRadius: isCircle
                                  ? null
                                  : const BorderRadius.all(Radius.circular(15)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDarkPreview ? 0.42 : 0.16,
                                  ),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: customReady
                                ? _CustomShortcutPreviewIcon(
                                    imagePath: _customImagePath!,
                                    size: 58,
                                    isCircle: isCircle,
                                    adaptivePadding: _customAdaptivePadding,
                                  )
                                : AppIconPreviewBadge(
                                    type: _selectedIcon,
                                    size: 58,
                                    isCircle: isCircle,
                                    isDarkOverride: isDarkPreview,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 74),
                          child: Text(
                            previewLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: mockLabelColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _MockDesktopApp(
                      icon: Icons.public_rounded,
                      label: '浏览器',
                      bg: const Color(0xFF3B82F6),
                      fg: Colors.white,
                      isCircle: isCircle,
                      labelColor: mockLabelColor,
                    ),
                    _MockDesktopApp(
                      icon: Icons.music_note_rounded,
                      label: '音乐',
                      bg: const Color(0xFFEF4444),
                      fg: Colors.white,
                      isCircle: isCircle,
                      labelColor: mockLabelColor,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Expressive pill controls for shape + wallpaper brightness
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: .center,
                  children: [
                    if (Platform.isAndroid)
                      _ExpressiveTogglePill(
                        selectedIndex: _previewShape.index,
                        items: const [
                          (Icons.rounded_corner_rounded, '圆角方'),
                          (Icons.circle_outlined, '圆形'),
                        ],
                        onChanged: (idx) => setState(
                          () => _previewShape = _PreviewShape.values[idx],
                        ),
                      ),
                    _ExpressiveTogglePill(
                      selectedIndex: isDarkPreview ? 1 : 0,
                      items: const [
                        (Icons.light_mode_outlined, '浅色底'),
                        (Icons.dark_mode_outlined, '深色底'),
                      ],
                      onChanged: (idx) =>
                          setState(() => _previewDarkWallpaper = idx == 1),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetsCard(
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDarkPreview,
  ) {
    final isCircle = _previewShape == _PreviewShape.circle;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '内置应用图标',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer,
                  borderRadius: const BorderRadius.all(Radius.circular(999)),
                ),
                child: Text(
                  '当前：${_activeIcon.label}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            Platform.isAndroid
                ? '点击任意样式预览，随时可切回「默认图标」恢复系统动态取色'
                : '点击任意样式预览，确认后直接替换桌面应用图标',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 520 ? 3 : 2;
              const spacing = 10.0;
              final itemWidth =
                  (constraints.maxWidth - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: AppIconType.values.map((type) {
                  final isSelected =
                      !_previewingCustomShortcut && _selectedIcon == type;
                  final isActive = _activeIcon == type;
                  return SizedBox(
                    width: itemWidth,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(20),
                        ),
                        onTap: () => setState(() {
                          _selectedIcon = type;
                          _previewingCustomShortcut = false;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colorScheme.primaryContainer.withValues(
                                    alpha: 0.65,
                                  )
                                : colorScheme.surfaceContainer,
                            borderRadius: const BorderRadius.all(
                              Radius.circular(20),
                            ),
                            border: Border.all(
                              width: isSelected ? 2 : 1,
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.outlineVariant.withValues(
                                      alpha: 0.45,
                                    ),
                            ),
                          ),
                          child: Stack(
                            children: [
                              if (isSelected && !isActive)
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primary,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(999),
                                      ),
                                    ),
                                    child: Text(
                                      '预览中',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: colorScheme.onPrimary,
                                      ),
                                    ),
                                  ),
                                )
                              else if (isActive)
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.tertiaryContainer,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(999),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: .min,
                                      children: [
                                        Icon(
                                          Icons.check_rounded,
                                          size: 11,
                                          color:
                                              colorScheme.onTertiaryContainer,
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          '使用中',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color:
                                                colorScheme.onTertiaryContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Center(
                                child: Column(
                                  mainAxisSize: .min,
                                  children: [
                                    AppIconPreviewBadge(
                                      type: type,
                                      size: 54,
                                      isCircle: isCircle,
                                      isDarkOverride: isDarkPreview,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      type.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: isSelected
                                                ? colorScheme.onPrimaryContainer
                                                : null,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      type.description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: isSelected
                                                ? colorScheme.onPrimaryContainer
                                                      .withValues(alpha: 0.8)
                                                : colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCustomShortcutCard(ThemeData theme, ColorScheme colorScheme) {
    final hasImage =
        _customImagePath != null && File(_customImagePath!).existsSync();

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '自定义桌面快捷方式',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.tertiaryContainer,
                  borderRadius: const BorderRadius.all(Radius.circular(999)),
                ),
                child: Text(
                  '独立入口 · 不替换原图标',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '从相册选取任意图片并自定义桌面名称，在桌面生成一个独立启动图标（原应用图标保留在应用列表）。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: .center,
            children: [
              InkWell(
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                onTap: _pickCustomImage,
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    border: Border.all(
                      color: hasImage
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      width: hasImage ? 2 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: hasImage
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            _CustomShortcutPreviewIcon(
                              imagePath: _customImagePath!,
                              size: 72,
                              isCircle: false,
                              adaptivePadding: _customAdaptivePadding,
                            ),
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: double.infinity,
                                color: Colors.black.withValues(alpha: 0.45),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: const Text(
                                  '重选',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisAlignment: .center,
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              color: colorScheme.primary,
                              size: 24,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '选图片',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextField(
                  controller: _shortcutNameController,
                  maxLength: 20,
                  onChanged: (_) {
                    if (_previewingCustomShortcut) {
                      setState(() {});
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '快捷方式名称',
                    hintText: Constants.appName,
                    counterText: '',
                    filled: true,
                    fillColor: colorScheme.surfaceContainer,
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
            title: const Text('安全区留白（防圆形桌面裁切）'),
            subtitle: Text(
              '开启后在图片四周增加留白，防止主体边缘被圆形桌面切掉',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            value: _customAdaptivePadding,
            onChanged: (v) => setState(() {
              _customAdaptivePadding = v;
              if (hasImage) _previewingCustomShortcut = true;
            }),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(shape: const StadiumBorder()),
              onPressed: _pinShortcutSupported && hasImage
                  ? _createCustomShortcut
                  : null,
              icon: const Icon(Icons.add_to_home_screen_rounded, size: 20),
              label: Text(
                !_pinShortcutSupported
                    ? '当前系统桌面不支持固定快捷方式'
                    : hasImage
                    ? '添加到桌面'
                    : '请先从相册选择图标图片',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AppIconPreviewBadge extends StatelessWidget {
  const AppIconPreviewBadge({
    super.key,
    required this.type,
    this.size = 48,
    this.isCircle = false,
    this.isDarkOverride,
  });

  final AppIconType type;
  final double size;
  final bool isCircle;
  final bool? isDarkOverride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = isDarkOverride ?? (theme.brightness == Brightness.dark);
    final radius = BorderRadius.all(
      Radius.circular(isCircle ? size / 2 : size * 0.26),
    );

    Widget content;
    final asset = type.previewAsset;
    if (asset != null) {
      content = Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      );
    } else if (Platform.isAndroid) {
      // Simulate Android 12+ MD3 dynamic launcher icon (values-v31 / values-night-v31).
      final bgColor = isDark
          ? Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.08),
              const Color(0xFF2B2F36),
            )
          : Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.24),
              Colors.white,
            );
      final fgColor = isDark
          ? Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.35),
              Colors.white,
            )
          : Color.alphaBlend(
              colorScheme.primary.withValues(alpha: 0.25),
              const Color(0xFF2E3540),
            );
      content = Container(
        width: size,
        height: size,
        color: bgColor,
        padding: EdgeInsets.all(size * 0.14),
        child: Image.asset(
          Assets.logo2,
          color: fgColor,
          colorBlendMode: BlendMode.srcIn,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
      );
    } else {
      content = Container(
        width: size,
        height: size,
        color: Colors.white,
        child: Image.asset(
          Assets.logo,
          width: size,
          height: size,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
      );
    }

    return ClipRRect(borderRadius: radius, child: content);
  }
}

class _CustomShortcutPreviewIcon extends StatelessWidget {
  const _CustomShortcutPreviewIcon({
    required this.imagePath,
    required this.size,
    required this.isCircle,
    required this.adaptivePadding,
  });

  final String imagePath;
  final double size;
  final bool isCircle;
  final bool adaptivePadding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.all(
      Radius.circular(isCircle ? size / 2 : size * 0.26),
    );
    final img = Image.file(
      File(imagePath),
      width: size,
      height: size,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    );
    return ClipRRect(
      borderRadius: radius,
      child: adaptivePadding
          ? Container(
              width: size,
              height: size,
              color: Colors.white,
              padding: EdgeInsets.all(size * 0.14),
              child: ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(size * 0.12)),
                child: img,
              ),
            )
          : img,
    );
  }
}

class _MockDesktopApp extends StatelessWidget {
  const _MockDesktopApp({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.isCircle,
    required this.labelColor,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final bool isCircle;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: 0.72,
      child: Column(
        mainAxisSize: .min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.all(
                Radius.circular(isCircle ? 26 : 14),
              ),
            ),
            child: Icon(icon, color: fg, size: 26),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: labelColor.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpressiveTogglePill extends StatelessWidget {
  const _ExpressiveTogglePill({
    required this.selectedIndex,
    required this.items,
    required this.onChanged,
  });

  final int selectedIndex;
  final List<(IconData, String)> items;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colorScheme.surface.withValues(alpha: 0.72),
        borderRadius: const BorderRadius.all(Radius.circular(999)),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: .min,
        children: List.generate(items.length, (i) {
          final selected = i == selectedIndex;
          final (icon, label) = items[i];
          return GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? colorScheme.primaryContainer
                    : Colors.transparent,
                borderRadius: const BorderRadius.all(Radius.circular(999)),
              ),
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: selected
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
