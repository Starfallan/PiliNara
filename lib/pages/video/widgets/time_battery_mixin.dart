/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:async' show Timer, StreamSubscription;

import 'package:PiliPlus/common/widgets/marquee.dart' show ContextSingleTicker;
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_layout.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get_rx/src/rx_types/rx_types.dart';
import 'package:get/get_state_manager/src/rx_flutter/rx_obx_widget.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

class _BatteryInfo {
  const _BatteryInfo({
    required this.level,
    required this.state,
  });

  final int level;
  final BatteryState state;

  IconData? get icon => switch (state) {
    BatteryState.charging => Icons.battery_charging_full,
    BatteryState.connectedNotCharging => Icons.power,
    BatteryState.full => Icons.battery_full,
    _ => null,
  };
}

mixin ToolbarAnimMixin<T extends StatefulWidget> on TimeBatteryMixin<T> {
  AnimationController get toolbarAnimCtr;
  StreamSubscription? _controlsListener;

  void _onControlChanged(bool val) {
    final visible = val && !plPlayerController.controlsLock.rawValue;

    if (visible) {
      _startClockTimer();
      _getBatteryLevelIfNeeded();
      toolbarAnimCtr.forward();
    } else {
      _stopClockTimer();
      _stopBatteryInfoListener();
      toolbarAnimCtr.reverse();
    }
  }

  @override
  void initState() {
    super.initState();
    _controlsListener = plPlayerController.showControls.listen(
      _onControlChanged,
    );
  }

  @override
  void dispose() {
    _controlsListener?.cancel();
    _controlsListener = null;
    super.dispose();
  }
}

mixin TimeBatteryMixin<T extends StatefulWidget> on State<T> {
  PlPlayerController get plPlayerController;
  ContextSingleTicker? _provider;
  ContextSingleTicker get effectiveProvider =>
      _provider ??= ContextSingleTicker(
        context,
        autoStart: () =>
            plPlayerController.showControls.rawValue &&
            !plPlayerController.controlsLock.rawValue,
      );

  bool get isPortrait;
  bool get isFullScreen;
  bool get horizontalScreen;

  Timer? _clockTimer;
  StreamSubscription? _layoutSubscription;
  StreamSubscription? _fullscreenSubscription;
  late final _now = RxString('');
  static final _format = DateFormat('HH:mm');

  @override
  void initState() {
    super.initState();
    _layoutSubscription = plPlayerController.fullscreenLayout.listen((_) {
      if (mounted) {
        setState(() {});
        _refreshLayout();
      }
    });
    _fullscreenSubscription = plPlayerController.isFullScreen.listen((_) {
      if (mounted) _refreshLayout();
    });
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refreshLayout();
  }

  void onFullscreenLayoutChanged() {}

  void _refreshLayout() {
    showCurrTimeIfNeeded(isFullScreen);
    if (plPlayerController.showControls.rawValue &&
        !plPlayerController.controlsLock.rawValue) {
      if (_showClock) {
        _startClockTimer();
      } else {
        _stopClockTimer();
      }
      _getBatteryLevelIfNeeded();
    }
    onFullscreenLayoutChanged();
  }

  @override
  void dispose() {
    _layoutSubscription?.cancel();
    _fullscreenSubscription?.cancel();
    _stopBatteryInfoListener();
    _stopClockTimer();
    _provider?.cancel();
    _provider = null;
    super.dispose();
  }

  void _getTime([_]) {
    if (!mounted) {
      _stopClockTimer();
      return;
    }
    _now.value = _format.format(DateTime.now());
  }

  void _startClockTimer() {
    if (!_showClock) return;
    if (_clockTimer != null) return;
    _getTime();
    if (kDebugMode) logger.i('_startClockTimer');
    _clockTimer ??= Timer.periodic(const Duration(seconds: 1), _getTime);
  }

  void _stopClockTimer() {
    if (_clockTimer != null) {
      if (kDebugMode) logger.i('_stopClockTimer');
      _clockTimer!.cancel();
      _clockTimer = null;
    }
  }

  bool _showCurrTime = false;
  bool get _showClock =>
      _showCurrTime &&
      (!plPlayerController.usesFullscreenLayout ||
          plPlayerController.fullscreenLayout.value.shows(
            PlayerLayoutControl.clock,
          ));

  void showCurrTimeIfNeeded(bool isFullScreen) {
    _showCurrTime = !isPortrait && (isFullScreen || !horizontalScreen);
    if (!_showCurrTime) {
      _stopClockTimer();
      _stopBatteryInfoListener();
    }
  }

  late final _battery = Battery();
  late final _batteryInfo = Rxn<_BatteryInfo>();
  StreamSubscription<BatteryState>? _batterySubscription;
  bool get _showBatteryLevel => plPlayerController.usesFullscreenLayout
      ? plPlayerController.fullscreenLayout.value.shows(
          PlayerLayoutControl.battery,
        )
      : Pref.showBatteryLevel;

  Future<void> _getBatteryLevel([BatteryState? state]) async {
    try {
      final batteryState = state ?? await _battery.batteryState;
      final batteryLevel = await _battery.batteryLevel;
      if (mounted && _showCurrTime && _showBatteryLevel) {
        _batteryInfo.value = _BatteryInfo(
          level: batteryLevel,
          state: batteryState,
        );
      }
    } catch (_) {}
  }

  bool _startBatteryInfoListenerIfNeeded() {
    if (!_showCurrTime || !_showBatteryLevel) {
      _stopBatteryInfoListener();
      return false;
    }
    if (_batterySubscription != null) return false;
    _batterySubscription = _battery.onBatteryStateChanged.listen(
      (state) {
        if (mounted) {
          _getBatteryLevel(state);
        }
      },
      onError: (_) {},
    );
    _getBatteryLevel();
    return true;
  }

  void _stopBatteryInfoListener() {
    _batterySubscription?.cancel();
    _batterySubscription = null;
  }

  void _getBatteryLevelIfNeeded() {
    if (!_showCurrTime || !_showBatteryLevel) {
      _stopBatteryInfoListener();
      return;
    }
    if (_startBatteryInfoListenerIfNeeded()) return;
    if (_batteryInfo.value == null) {
      _getBatteryLevel();
      return;
    }
    EasyThrottle.throttle(
      'getBatteryLevel$hashCode',
      const Duration(seconds: 30),
      _getBatteryLevel,
    );
  }

  Widget _batteryStatusIcon(_BatteryInfo batteryInfo) {
    final icon = batteryInfo.icon;
    if (icon == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: Icon(
        icon,
        color: Colors.white,
        size: 13,
      ),
    );
  }

  Widget _batteryBuilder() {
    final batteryInfo = _batteryInfo.value;
    if (batteryInfo == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _batteryStatusIcon(batteryInfo),
        Text(
          '${batteryInfo.level}%',
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ],
    );
  }

  Widget _timeBuilder() {
    return Text(
      _now.value,
      style: const TextStyle(color: Colors.white, fontSize: 13),
    );
  }

  Iterable<Widget> get timeBatteryWidgets sync* {
    if (_showCurrTime) {
      if (_showBatteryLevel) {
        yield Obx(_batteryBuilder);
        if (_showClock) yield const SizedBox(width: 10);
      }
      if (_showClock) yield Obx(_timeBuilder);
    }
  }
}
