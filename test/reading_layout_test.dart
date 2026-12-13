import 'package:cadmus/theme/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Read keeps its byline above the wave at every header height', () {
    for (final height in [280.0, 340.0, 480.0, 620.0]) {
      final clip = const SCurveHeaderClipper().getClip(Size(360, height));
      for (var x = 1; x < 360; x++) {
        expect(clip.contains(Offset(x.toDouble(), height - 48)), isTrue);
      }
    }
  });

  test('A moving wave sweeps across the byline and recedes on reverse scroll',
      () {
    const size = Size(360, 320);
    const byline = Offset(55, 260);
    final still = const SCurveHeaderClipper().getClip(size);
    final moving = const SCurveHeaderClipper(progress: .5).getClip(size);
    expect(still.contains(byline), isTrue);
    expect(moving.contains(byline), isFalse);
    expect(moving.contains(const Offset(300, 180)), isTrue);
    expect(
        const SCurveHeaderClipper(progress: 0).getClip(size).contains(byline),
        isTrue);
  });

  test('The profile arch rises behind the centered portrait', () {
    for (final width in [320.0, 360.0, 600.0]) {
      final path = const ProfileArchClipper().getClip(Size(width, 224));
      expect(path.contains(Offset(width / 2, 154)), isTrue);
      expect(path.contains(Offset(width / 2, 156)), isFalse);
      expect(path.contains(const Offset(2, 210)), isTrue);
      expect(path.contains(Offset(width - 2, 210)), isTrue);
    }
  });
}
