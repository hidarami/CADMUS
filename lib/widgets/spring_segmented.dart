import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import '../theme/motion.dart';

/// A sliding rule marks the current section.
class SpringSegmentedControl extends StatelessWidget {
  const SpringSegmentedControl({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.ink;
    final muted = ink.withValues(alpha: 0.58);
    return LayoutBuilder(
      builder: (context, constraints) {
        final segmentW = constraints.maxWidth / labels.length;
        return Container(
          height: 48,
          decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: ink.withValues(alpha: .13)))),
          child: Stack(
            children: [
              AnimatedPositioned(
                left: index * segmentW + segmentW * .18,
                height: 2,
                bottom: 0,
                width: segmentW * .64,
                duration: const Duration(milliseconds: 420),
                curve: const SpringCurve(stiffness: 170, seconds: 0.42),
                child: Container(
                  decoration: BoxDecoration(
                    color: ink,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: Semantics(
                          selected: i == index,
                          button: true,
                          child: GestureDetector(
                            onTap: () => onChanged(i),
                            behavior: HitTestBehavior.opaque,
                            child: Center(
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    labels[i],
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: i == index
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: i == index ? ink : muted,
                                    ),
                                  )),
                            ),
                          )),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
