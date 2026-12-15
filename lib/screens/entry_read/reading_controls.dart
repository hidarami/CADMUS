import 'package:flutter/material.dart';

class ReadingControls extends ValueNotifier<bool> {
  ReadingControls() : super(true);

  double _lastOffset = 0;
  double _distance = 0;

  void updateOffset(double offset) {
    final delta = offset - _lastOffset;
    _lastOffset = offset;
    if (delta == 0) return;
    if (_distance.sign != delta.sign) _distance = 0;
    _distance += delta;
    if (value && _distance >= 32) value = false;
    if (!value && _distance <= -24) reveal();
  }

  void reveal() {
    _distance = 0;
    value = true;
  }
}

class ReadingControlsFade extends StatelessWidget {
  const ReadingControlsFade({
    super.key,
    required this.controls,
    required this.child,
  });

  final ReadingControls controls;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return ValueListenableBuilder<bool>(
      valueListenable: controls,
      child: child,
      builder: (_, visible, child) => ExcludeSemantics(
        excluding: !visible,
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: duration,
            child: child,
          ),
        ),
      ),
    );
  }
}
