import 'package:flutter/material.dart';
import 'package:scanner_app/features/document_processing/domain/entities/image_filter_mode.dart';

/// Barra horizontal de selecao rapida dos modos de otimizacao OpenCV.
class FilterSelectorBar extends StatelessWidget {
  const FilterSelectorBar({
    super.key,
    required this.selectedFilter,
    required this.isBusy,
    required this.onFilterSelected,
  });

  final ImageFilterMode selectedFilter;
  final bool isBusy;
  final ValueChanged<ImageFilterMode> onFilterSelected;

  IconData _iconForFilter(ImageFilterMode mode) {
    return switch (mode) {
      ImageFilterMode.proEnhance => Icons.auto_awesome,
      ImageFilterMode.sharpDocumentBw => Icons.contrast,
      ImageFilterMode.cleanColor => Icons.auto_fix_high,
      ImageFilterMode.originalCorrected => Icons.image_outlined,
      ImageFilterMode.grayscale => Icons.filter_b_and_w,
    };
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: ImageFilterMode.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final mode = ImageFilterMode.values[index];
          final isSelected = mode == selectedFilter;

          return _FilterChipTile(
            label: mode.label,
            icon: _iconForFilter(mode),
            isSelected: isSelected,
            onTap: isBusy ? null : () => onFilterSelected(mode),
          );
        },
      ),
    );
  }
}

class _FilterChipTile extends StatelessWidget {
  const _FilterChipTile({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor =
        isSelected ? const Color(0xFF00E5A0) : Colors.white24;
    final bgColor = isSelected
        ? const Color(0xFF00E5A0).withValues(alpha: 0.16)
        : const Color(0xFF1C1C1E);

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: isSelected ? 1.8 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected ? const Color(0xFF00E5A0) : Colors.white70,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white70,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
