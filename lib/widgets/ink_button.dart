import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/motion.dart';

// ─────────────────────────────────────────────────────────────────────────────
// INK BUTTON
// A solid circle in the ink colour (black in light mode, white in dark mode)
// with the icon in the paper colour. Used for the round buttons at the top of
// Home. It gives a little under a finger.
// ─────────────────────────────────────────────────────────────────────────────

class InkButton extends StatelessWidget {
  const InkButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.size = 42,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: AppColors.ink,
            shape: BoxShape.circle,
            // A paper ring keeps the button readable when it sits over an
            // ink-coloured hero (the Read panel's featured block).
            border: Border.all(color: AppColors.paper, width: 2),
            boxShadow: SoftShadow.of(lift: 0.5),
          ),
          child: Icon(icon, size: 19, color: AppColors.paper),
        ),
      ),
    );
  }
}
