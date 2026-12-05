from pathlib import Path

pubspec = Path("pubspec.yaml")
pubspec.write_text(
    pubspec.read_text().replace(
        "dev_dependencies:\n", "dev_dependencies:\n  integration_test:\n    sdk: flutter\n", 1
    )
)
source = Path("test/ui/mobile_player_editor_test.dart").read_text()
prefix = source[:source.index("  for (final width")]
tests = source[
    source.index("  testWidgets('first button drag"):
    source.index("  testWidgets('the lyrics bottom row")
]
transition_start = tests.index("  testWidgets('custom player and stock lyrics")
earlier_tests, transition = tests[:transition_start], tests[transition_start:]
prefix = prefix.replace(
    "import 'dart:async';",
    """import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';""",
)
prefix = prefix.replace("show LoopMode;", "show AudioPlayer, LoopMode, ProcessingState;")
prefix = prefix.replace("'../support/", "'../test/support/")
prefix = prefix.replace(
    "void main() {",
    """void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;""",
)
prefix = prefix.replace(
    "  _FakePlayer() {",
    "  final AudioPlayer? nativeAudio;\n\n  _FakePlayer({this.nativeAudio}) {",
)
prefix = prefix.replace(
    "get positionStream => _position.stream;",
    "get positionStream => nativeAudio?.positionStream ?? _position.stream;",
)
prefix = prefix.replace(
    "get playbackState => _state.stream;",
    """get playbackState => nativeAudio?.playerStateStream.map((state) => PlaybackState(
    playing: state.playing,
    processingState: state.processingState == ProcessingState.ready
        ? AudioProcessingState.ready : AudioProcessingState.loading,
  )) ?? _state.stream;""",
)
fixture = """
Future<void> startTestAudio(AudioPlayer audio) async {
  const sampleRate = 16000;
  const sampleCount = sampleRate * 30;
  final wav = ByteData(44 + 2 * sampleCount);
  void ascii(int offset, String value) {
    for (final (index, unit) in value.codeUnits.indexed) {
      wav.setUint8(offset + index, unit);
    }
  }
  ascii(0, 'RIFF');
  wav.setUint32(4, wav.lengthInBytes - 8, Endian.little);
  ascii(8, 'WAVEfmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint16(22, 1, Endian.little);
  wav.setUint32(24, sampleRate, Endian.little);
  wav.setUint32(28, 2 * sampleRate, Endian.little);
  wav.setUint16(32, 2, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  wav.setUint32(40, 2 * sampleCount, Endian.little);
  for (var index = 0; index < sampleCount; index++) {
    final value = 1200 * math.sin(2 * math.pi * 440 * index / sampleRate);
    wav.setInt16(44 + 2 * index, value.round(), Endian.little);
  }
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/layout-test-tone.wav');
  await file.writeAsBytes(wav.buffer.asUint8List());
  await audio.setFilePath(file.path);
  unawaited(audio.play());
  final position = await audio.positionStream
      .firstWhere((value) => value.inMilliseconds >= 100)
      .timeout(const Duration(seconds: 15));
  debugPrint('Native Android audio advanced to ${position.inMilliseconds} ms');
}
"""
prefix = prefix.replace("void main() {", fixture + "\nvoid main() {")
transition = transition.replace(
    "    final player = _FakePlayer();",
    """    final audio = AudioPlayer();
    addTearDown(audio.dispose);
    await tester.runAsync(() => startTestAudio(audio));
    final player = _FakePlayer(nativeAudio: audio);
    final frame = GlobalKey();""",
)
transition = transition.replace(
    "page: const PlayerPage(),",
    "page: RepaintBoundary(key: frame, child: const PlayerPage()),",
)
transition = transition.replace(
    "    await tester.pump(const Duration(milliseconds: 150));",
    """    await tester.pump(const Duration(milliseconds: 150));
    final customAlpha = custom.evaluate().isEmpty ? 0.0 : sceneOpacity(custom);
    final stockAlpha = stock.evaluate().isEmpty ? 0.0 : sceneOpacity(stock);
    debugPrint('Opening midpoint opacity: custom=$customAlpha, stock=$stockAlpha');
    await tester.runAsync(() async {
      final directory = await getTemporaryDirectory();
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(frame));
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData(format: ImageByteFormat.png))!;
        await File('${directory.path}/layout-transition-mid.png')
            .writeAsBytes(bytes.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });""",
    1,
)
prefix = prefix.replace("show Tristate;", "show ImageByteFormat, Tristate;")
Path("integration_test/layout_regression_test.dart").write_text(
    prefix + earlier_tests + transition + "}\n"
)
