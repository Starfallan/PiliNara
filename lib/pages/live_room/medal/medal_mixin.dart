import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/fans_medal/medal_setting_mixin.dart';
import 'package:PiliPlus/pages/fans_medal/view.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/live_room/fans_medal/view.dart';
import 'package:PiliPlus/pages/member/widget/medal_widget.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

mixin LiveMedalMixin<T extends StatefulWidget>
    on State<T>, MedalSettingMixin<T> {
  ColorScheme get colorScheme;
  LiveRoomController get liveController;

  Widget? get medalBtn {
    if (liveController.isMainLogin) return Obx(buildMedalBtn);
    return null;
  }

  Widget buildMedalBtn() {
    final medal = liveController.medal.value;
    if (medal != null) {
      return GestureDetector(
        behavior: .translucent,
        onTap: showMedalDialog,
        child: Padding(
          padding: const .symmetric(vertical: 5),
          child: MedalWidget.fromMedalInfo(
            medal: medal,
            padding: MedalWidget.mediumPadding,
          ),
        ),
      );
    } else if (liveController.hasMedal) {
      return GestureDetector(
        behavior: .translucent,
        onTap: showMedalDialog,
        child: Container(
          margin: const .symmetric(vertical: 5),
          padding: const .symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            border: .all(color: Colors.white70),
            borderRadius: const .all(.circular(4)),
          ),
          child: const Text(
            '未佩戴',
            style: TextStyle(color: Colors.white70, fontSize: 12, height: 1),
            strutStyle: StrutStyle(fontSize: 12, height: 1, leading: 0),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> showMedalDialog({bool refresh = true}) async {
    final isPortrait = MediaQuery.isPortraitOf(context);
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      clipBehavior: Clip.hardEdge,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 450),
      builder: (context) => FractionallySizedBox(
        widthFactor: 1.0,
        heightFactor: PlatformUtils.isMobile && !isPortrait ? 1.0 : 0.5,
        child: FansMedalPanel(
          liveRoomController: liveController,
          onOpenSetting: () {
            Get.back();
            showMedalSettingDialog();
          },
          onOpenManage: () {
            Get.back();
            Get.key.currentState!
                .push(
                  PublishRoute(
                    transitionDuration: const Duration(milliseconds: 150),
                    pageBuilder: (_, _, _) => const FansMedalPage(),
                    transitionBuilder: (_, animation, _, child) =>
                        FadeTransition(opacity: animation, child: child),
                  ),
                )
                .whenComplete(liveController.getUserMedal);
          },
        ),
      ),
    );
  }
}
