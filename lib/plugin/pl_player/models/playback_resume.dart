/// 当前视频页与播放器共用，页面退出上报时仍读取自己的续播状态。
class PlaybackResume {
  PlaybackResume([Duration? target]) : _pendingTarget = target;

  Duration? _pendingTarget;
  Duration? get pendingTarget => _pendingTarget;
  bool _userSelected = false;
  bool _needsSeek = false;
  bool get hasUserTarget => _userSelected && _pendingTarget != null;

  void selectByUser(Duration position) {
    _pendingTarget = position;
    _userSelected = _needsSeek = true;
  }

  Duration? takeUserSeek() {
    if (!_needsSeek) return null;
    _needsSeek = false;
    return _pendingTarget;
  }

  bool confirm(Duration position) {
    final target = _pendingTarget;
    if (target == null || position < Duration.zero ||
        (!_userSelected && position == Duration.zero)) {
      return false;
    }
    final toleranceMs = _userSelected
        ? 1000 : (target.inMilliseconds ~/ 2).clamp(0, 2000);
    if ((position - target).inMilliseconds.abs() > toleranceMs) {
      return false;
    }
    cancel();
    return true;
  }

  void cancel() {
    _pendingTarget = null;
    _userSelected = _needsSeek = false;
  }
}
