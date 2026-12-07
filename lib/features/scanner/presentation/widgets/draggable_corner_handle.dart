import 'package:flutter/material.dart';

/// Manipulador tátil posicionado sobre cada um dos 4 vertices do documento.
class DraggableCornerHandle extends StatelessWidget {
  const DraggableCornerHandle({
    super.key,
    required this.position,
    required this.isActive,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final Offset position;
  final bool isActive;
  final VoidCallback onPanStart;
  final ValueChanged<Offset> onPanUpdate;
  final VoidCallback onPanEnd;

  static const double _touchAreaSize = 48.0;

  @override
  Widget build(BuildContext context) {
    final visualSize = isActive ? 26.0 : 20.0;

    return Positioned(
      left: position.dx - (_touchAreaSize / 2),
      top: position.dy - (_touchAreaSize / 2),
      width: _touchAreaSize,
      height: _touchAreaSize,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => onPanStart(),
        onPanUpdate: (details) => onPanUpdate(details.delta),
        onPanEnd: (_) => onPanEnd(),
        onPanCancel: onPanEnd,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: visualSize,
            height: visualSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive
                  ? const Color(0xFF00E5A0)
                  : Colors.white.withValues(alpha: 0.92),
              border: Border.all(
                color: const Color(0xFF00A876),
                width: isActive ? 3.0 : 2.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
