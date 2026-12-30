import 'package:PiliPlus/pages/video/widgets/video_layout_builder.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'VideoLayoutBuilder skips unchanged layout rebuilds unless revision changes',
    (tester) async {
      int buildCount = 0;
      late StateSetter outerSetState;
      double width = 400;
      int revision = 0;
      bool isOwner = false;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return Center(
                child: SizedBox(
                  width: width,
                  height: 800,
                  child: VideoLayoutBuilder(
                    theme: 1,
                    isVertical: false,
                    horizontalScreen: false,
                    padding: EdgeInsets.zero,
                    revision: revision,
                    builder: (context, layoutInfo) {
                      buildCount++;
                      return Text(isOwner ? 'owner' : 'non-owner');
                    },
                  ),
                ),
              );
            },
          ),
        ),
      );

      expect(buildCount, 1);
      expect(find.text('non-owner'), findsOneWidget);

      // Resizing within the same layoutType does not rebuild VideoLayoutBuilder.
      outerSetState(() {
        width = 420;
      });
      await tester.pump();
      expect(buildCount, 1);

      // Plain setState without revision bump is swallowed by _isSameLayout.
      outerSetState(() {
        isOwner = true;
      });
      await tester.pump();
      expect(buildCount, 1);
      expect(find.text('non-owner'), findsOneWidget);

      // Incrementing revision penetrates _isSameLayout and updates subtree.
      outerSetState(() {
        revision++;
      });
      await tester.pump();
      expect(buildCount, 2);
      expect(find.text('owner'), findsOneWidget);
    },
  );

  testWidgets(
    'ValueNotifier restore gate toggles visibility/pointer inside VideoLayoutBuilder without rebuilding layout or recreating player state',
    (tester) async {
      int layoutBuilds = 0;
      int playerInits = 0;
      int tapCount = 0;
      final restoreInFlight = ValueNotifier<bool>(true);
      addTearDown(restoreInFlight.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 400,
            height: 800,
            child: VideoLayoutBuilder(
              theme: 1,
              isVertical: false,
              horizontalScreen: false,
              padding: EdgeInsets.zero,
              builder: (context, _) {
                layoutBuilds++;
                final player = _ProbePlayer(
                  onInit: () => playerInits++,
                  onTap: () => tapCount++,
                );
                return ValueListenableBuilder<bool>(
                  valueListenable: restoreInFlight,
                  child: player,
                  builder: (_, restoring, child) => IgnorePointer(
                    ignoring: restoring,
                    child: Opacity(
                      opacity: restoring ? 0 : 1,
                      child: child,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      expect(layoutBuilds, 1);
      expect(playerInits, 1);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);

      // While restoring, taps are ignored.
      await tester.tap(find.byType(_ProbePlayer), warnIfMissed: false);
      expect(tapCount, 0);

      // Completing restore flips opacity & pointer without rebuilding VideoLayoutBuilder
      // and without recreating/reparenting _ProbePlayer state.
      restoreInFlight.value = false;
      await tester.pump();

      expect(layoutBuilds, 1);
      expect(playerInits, 1);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);

      await tester.tap(find.byType(_ProbePlayer));
      expect(tapCount, 1);
    },
  );
}

class _ProbePlayer extends StatefulWidget {
  const _ProbePlayer({required this.onInit, required this.onTap});

  final VoidCallback onInit;
  final VoidCallback onTap;

  @override
  State<_ProbePlayer> createState() => _ProbePlayerState();
}

class _ProbePlayerState extends State<_ProbePlayer> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: const SizedBox(width: 200, height: 120),
    );
  }
}
