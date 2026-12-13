import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import '../theme/motion.dart';

/// The bicolor segmented control used by Read and You: a track in faint ink
/// with a solid ink pill that glides to the selected segment on a critically
/// damped spring. Labels come from `Labels`.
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
    final paper = AppColors.paper;
    final muted = ink.withValues(alpha: 0.58);
    return LayoutBuilder(
      builder: (context, constraints) {
        final segmentW = constraints.maxWidth / labels.length;
        return Container(
          height: 46,
          decoration: ShapeDecoration(
            color: ink.withValues(alpha: 0.04),
            shape: Squircle.border(23, side: SoftShadow.hairline(0.1)),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                left: index * segmentW + 3,
                top: 3,
                bottom: 3,
                width: segmentW - 6,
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
                      child: GestureDetector(
                        onTap: () => onChanged(i),
                        behavior: HitTestBehavior.opaque,
                        child: Center(
                          child: Text(
                            labels[i],
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: i == index
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: i == index ? paper : muted,
                            ),
                          ),
                        ),
                      ),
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
