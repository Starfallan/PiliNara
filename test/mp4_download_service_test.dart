import 'package:PiliPlus/services/download/mp4_mux_arguments.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Mp4MuxArguments.build', () {
    test('maps separate DASH video and audio streams into one MP4', () {
      final args = Mp4MuxArguments.build(
        videoPath: r'C:\temp\video.m4s',
        audioPath: r'C:\temp\audio.m4s',
        outputPath: r'C:\temp\video.mp4',
        isDash: true,
      );

      expect(
        args,
        containsAllInOrder([
          '-f',
          'mp4',
          '-i',
          r'C:\temp\video.m4s',
          '-f',
          'mp4',
          '-i',
          r'C:\temp\audio.m4s',
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-c',
          'copy',
          '-movflags',
          '+faststart',
          '-f',
          'mp4',
          r'C:\temp\video.mp4',
        ]),
      );
    });

    test('keeps audio optional for a progressive source', () {
      final args = Mp4MuxArguments.build(
        videoPath: '/tmp/video.flv',
        audioPath: null,
        outputPath: '/tmp/video.mp4',
        isDash: false,
      );

      expect(
        args,
        containsAllInOrder([
          '-i',
          '/tmp/video.flv',
          '-map',
          '0:v:0',
          '-map',
          '0:a:0?',
          '-c',
          'copy',
          '-f',
          'mp4',
          '/tmp/video.mp4',
        ]),
      );
      expect(args, isNot(contains('null')));
    });
  });
}
