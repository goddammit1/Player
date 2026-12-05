import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/ui/effects/motion.dart';

class _Probe extends StatelessWidget {
  const _Probe(this.report);

  final void Function(BuildContext context) report;

  @override
  Widget build(BuildContext context) {
    report(context);
    return const SizedBox.shrink();
  }
}

void main() {
  const base = Duration(milliseconds: 300);

  testWidgets('без scope длительность не масштабируется', (tester) async {
    Duration? result;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _Probe((context) => result = Motion.duration(context, base)),
        ),
      ),
    );
    expect(result, base);
    expect(Motion.reduced(tester.element(find.byType(_Probe))), isFalse);
  });

  testWidgets('MotionScope.speed масштабирует длительность', (tester) async {
    Duration? result;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MotionScope(
          speed: 0.5,
          reduceMotion: false,
          child: _Probe((context) => result = Motion.duration(context, base)),
        ),
      ),
    );
    expect(result, const Duration(milliseconds: 150));
  });

  testWidgets('MotionScope.reduceMotion даёт Duration.zero', (tester) async {
    Duration? result;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MotionScope(
          speed: 1.5,
          reduceMotion: true,
          child: _Probe((context) => result = Motion.duration(context, base)),
        ),
      ),
    );
    expect(result, Duration.zero);
  });

  testWidgets('MediaQuery.disableAnimations работает без scope', (tester) async {
    Duration? result;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _Probe((context) => result = Motion.duration(context, base)),
        ),
      ),
    );
    expect(result, Duration.zero);
  });
}
