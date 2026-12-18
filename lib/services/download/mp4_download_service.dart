import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/download.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/services/download/mp4_mux_arguments.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:dio/dio.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:share_plus/share_plus.dart';

abstract final class Mp4DownloadService {
  static bool _isRunning = false;

  static Future<void> downloadAndShare({
    required BuildContext context,
    required String title,
    required String videoUrl,
    required String? audioUrl,
    required bool isDash,
  }) async {
    if (_isRunning) {
      SmartDialog.showToast('MP4 下载正在进行中');
      return;
    }
    if (videoUrl.isEmpty || videoUrl.startsWith('edl://')) {
      SmartDialog.showToast('当前视频流暂不支持导出 MP4');
      return;
    }
    if (isDash && (audioUrl == null || audioUrl.isEmpty)) {
      SmartDialog.showToast('当前视频没有可用的音轨');
      return;
    }

    _isRunning = true;
    final progress = ValueNotifier<double?>(0);
    final status = ValueNotifier<String>('正在下载视频流');
    final cancelToken = CancelToken();
    final navigator = Navigator.of(context, rootNavigator: true);
    Directory? workDir;
    FFmpegSession? muxSession;
    var dialogOpen = false;
    Future<void>? dialogFuture;
    final muxCompleter =
        Completer<({ReturnCode? returnCode, String? output})>();

    try {
      final dialogThemes = InheritedTheme.capture(
        from: context,
        to: navigator.context,
      );
      dialogFuture = showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'MP4 下载进度',
        pageBuilder: (dialogContext, animation, secondaryAnimation) =>
            dialogThemes.wrap(
              Localizations.override(
                context: dialogContext,
                locale: const Locale('zh', 'CN'),
                delegates: GlobalMaterialLocalizations.delegates,
                child: PopScope(
                  canPop: false,
                  child: AlertDialog(
                    title: const Text('下载 MP4'),
                    content: ValueListenableBuilder<String>(
                      valueListenable: status,
                      builder: (context, message, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(message),
                          const SizedBox(height: 16),
                          ValueListenableBuilder<double?>(
                            valueListenable: progress,
                            builder: (context, value, _) =>
                                LinearProgressIndicator(value: value),
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () async {
                          cancelToken.cancel('cancelled by user');
                          final sessionId = muxSession?.getSessionId();
                          if (sessionId != null) {
                            await FFmpegKit.cancel(sessionId);
                          }
                          if (dialogContext.mounted) {
                            dialogOpen = false;
                            Navigator.of(dialogContext).pop();
                          }
                        },
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      );
      dialogOpen = true;

      final tempRoot = await getTemporaryDirectory();
      workDir = Directory(
        path.join(
          tempRoot.path,
          'pilinara-mp4-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await workDir.create(recursive: true);

      final videoFile = File(path.join(workDir.path, 'video.m4s'));
      final outputFile = File(path.join(workDir.path, 'video.mp4'));
      final audioFile = isDash
          ? File(path.join(workDir.path, 'audio.m4s'))
          : null;
      var videoRatio = 0.0;
      var audioRatio = 0.0;

      void updateDownloadProgress() {
        progress.value = isDash ? (videoRatio + audioRatio) / 2 : videoRatio;
      }

      final downloads = <Future<void>>[
        _download(videoUrl, videoFile, cancelToken, (received, total) {
          if (total > 0) videoRatio = (received / total).clamp(0, 1);
          updateDownloadProgress();
        }),
      ];
      if (audioFile != null) {
        downloads.add(
          _download(audioUrl!, audioFile, cancelToken, (received, total) {
            if (total > 0) audioRatio = (received / total).clamp(0, 1);
            updateDownloadProgress();
          }),
        );
      }
      await Future.wait(downloads);
      progress.value = 1;

      status.value = '正在合并音视频';
      progress.value = null;
      muxSession = await FFmpegKit.executeWithArgumentsAsync(
        Mp4MuxArguments.build(
          videoPath: videoFile.path,
          audioPath: audioFile?.path,
          outputPath: outputFile.path,
          isDash: isDash,
        ),
        (session) async {
          final returnCode = await session.getReturnCode();
          final output = returnCode == null || !ReturnCode.isSuccess(returnCode)
              ? await session.getOutput()
              : null;
          if (!muxCompleter.isCompleted) {
            muxCompleter.complete((returnCode: returnCode, output: output));
          }
        },
      );
      if (cancelToken.isCancelled) {
        await FFmpegKit.cancel(muxSession.getSessionId());
      }
      final muxResult = await muxCompleter.future;
      if (!ReturnCode.isSuccess(muxResult.returnCode) ||
          !outputFile.existsSync() ||
          await outputFile.length() == 0) {
        if (muxResult.output != null) {
          debugPrint('MP4 mux failed: ${muxResult.output}');
        }
        throw StateError('MP4 封装失败');
      }

      status.value = PlatformUtils.isMobile ? '正在保存到相册' : '请选择保存位置';
      final fileName = _safeFileName(title);
      final sharePath = await _saveFile(outputFile, fileName);
      if (sharePath == null) {
        throw const _SaveCancelled();
      }

      if (navigator.mounted && dialogOpen) {
        navigator.pop();
        dialogOpen = false;
      }
      await dialogFuture;
      SmartDialog.showToast('MP4 已保存');

      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(sharePath, mimeType: 'video/mp4', name: fileName)],
            sharePositionOrigin: await ShareUtils.sharePositionOrigin,
          ),
        );
      } catch (error) {
        SmartDialog.showToast('MP4 已保存，但无法打开分享面板');
        debugPrint('MP4 share failed: $error');
      }
    } on _SaveCancelled {
      _closeDialog(navigator, dialogOpen);
      dialogOpen = false;
      if (dialogFuture != null) await dialogFuture;
      SmartDialog.showToast('已取消保存');
    } catch (error, stackTrace) {
      _closeDialog(navigator, dialogOpen);
      dialogOpen = false;
      if (dialogFuture != null) await dialogFuture;
      if (cancelToken.isCancelled) {
        SmartDialog.showToast('已取消 MP4 下载');
      } else {
        SmartDialog.showToast('MP4 下载失败，请稍后重试');
        debugPrint('MP4 download failed: $error\n$stackTrace');
      }
    } finally {
      if (workDir != null && workDir.existsSync()) {
        final parentPath = path.normalize(workDir.parent.path);
        final targetPath = path.normalize(workDir.path);
        if (path.dirname(targetPath) == parentPath &&
            path.basename(targetPath).startsWith('pilinara-mp4-')) {
          await workDir.delete(recursive: true);
        }
      }
      progress.dispose();
      status.dispose();
      _isRunning = false;
    }
  }

  static Future<void> _download(
    String url,
    File destination,
    CancelToken cancelToken,
    void Function(int received, int total) onProgress,
  ) async {
    await Request.http11Dio.download(
      url.http2https,
      destination.path,
      cancelToken: cancelToken,
      deleteOnError: true,
      onReceiveProgress: onProgress,
      options: Options(
        headers: {
          'Referer': DownloadHttp.referer,
          'User-Agent': DownloadHttp.userAgent,
        },
      ),
    );
  }

  static Future<String?> _saveFile(File file, String fileName) async {
    if (PlatformUtils.isMobile) {
      final result = await SaverGallery.saveFile(
        filePath: file.path,
        fileName: fileName,
        albumPath: Platform.isAndroid ? 'Movies/PiliNara' : 'PiliNara',
        skipIfExists: false,
      );
      if (!result.isSuccess) {
        throw StateError(result.errorMessage ?? '保存到相册失败');
      }
      return file.path;
    }

    final savePath = await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List(0),
    );
    if (savePath == null) return null;
    final targetPath = savePath.toFilePath();
    await file.copy(targetPath);
    return targetPath;
  }

  static String _safeFileName(String title) {
    final safeTitle = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '${safeTitle.isEmpty ? 'PiliNara_video' : safeTitle}.mp4';
  }

  static void _closeDialog(NavigatorState navigator, bool dialogOpen) {
    if (dialogOpen && navigator.mounted) {
      navigator.pop();
    }
  }
}

class _SaveCancelled implements Exception {
  const _SaveCancelled();
}
