import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'arabic_text.dart';

class DaybookAddBar extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const DaybookAddBar({super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 9),
      child: Align(
        heightFactor: 1,
        child: FilledButton.icon(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primaryOlive,
            minimumSize: const Size(146, 40),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.add, color: AppColors.secondaryGoldLight),
          label: ArabicText(label, textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        ),
      ),
    ),
  );
}
