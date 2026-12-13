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
