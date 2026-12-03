import 'package:PiliPlus/plugin/pl_player/models/playback_resume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const history = Duration(seconds: 3347);

  test('failed startup keeps the history protected through exit at six seconds', () {
    final resume = PlaybackResume(history);
    for (var seconds = 0; seconds <= 6; seconds++) {
      expect(resume.confirm(Duration(seconds: seconds)), isFalse);
      expect(resume.pendingTarget, history);
    }
  });

  test('real position near the target completes recovery exactly once', () {
    final resume = PlaybackResume(history);
    expect(resume.confirm(const Duration(milliseconds: 3346100)), isTrue);
    expect(resume.pendingTarget, isNull);
    expect(resume.confirm(history), isFalse);
    expect(resume.confirm(const Duration(seconds: 3353)), isFalse);
  });

  test('rewinding after successful recovery allows the new short progress', () {
    final resume = PlaybackResume(history);
    expect(resume.confirm(history), isTrue);
    resume.cancel();
    for (var seconds = 0; seconds <= 2; seconds++) {
      resume.confirm(Duration(seconds: seconds));
      expect(resume.pendingTarget, isNull);
    }
  });

  test('choosing to restart while recovery is pending cancels the old target', () {
    final resume = PlaybackResume(history);
    expect(resume.confirm(Duration.zero), isFalse);
    resume.cancel();
    expect(resume.pendingTarget, isNull);
    expect(resume.confirm(const Duration(seconds: 2)), isFalse);
    expect(resume.confirm(history), isFalse);
    expect(resume.pendingTarget, isNull);
  });

  test('an automatic intro skip does not confirm an unrelated history position', () {
    final resume = PlaybackResume(history);
    expect(resume.confirm(const Duration(seconds: 90)), isFalse);
    expect(resume.pendingTarget, history);
  });

  test('initial zero and distant positions cannot confirm a short history', () {
    final resume = PlaybackResume(const Duration(seconds: 1));
    expect(resume.confirm(Duration.zero), isFalse);
    expect(resume.confirm(const Duration(milliseconds: 100)), isFalse);
    expect(resume.confirm(const Duration(seconds: 4)), isFalse);
    expect(resume.confirm(const Duration(milliseconds: 1100)), isTrue);
  });

  test('page exit keeps its own pending state after the player changes source', () {
    final oldPage = PlaybackResume(history);
    final newPage = PlaybackResume(const Duration(seconds: 53));
    var playerResume = oldPage;
    playerResume = newPage;
    expect(playerResume.confirm(const Duration(seconds: 53)), isTrue);
    expect(oldPage.pendingTarget, history);
    expect(newPage.pendingTarget, isNull);
  });

  test('a page observes confirmation and cancellation from its shared player state', () {
    final pageResume = PlaybackResume(history);
    final playerResume = pageResume;
    expect(playerResume.pendingTarget, history);
    playerResume.confirm(history);
    expect(pageResume.pendingTarget, isNull);

    final anotherPage = PlaybackResume(history);
    final anotherPlayer = anotherPage;
    expect(anotherPlayer.pendingTarget, history);
    anotherPlayer.cancel();
    expect(anotherPage.pendingTarget, isNull);
  });
}
