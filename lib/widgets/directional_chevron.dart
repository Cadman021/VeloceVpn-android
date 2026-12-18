import 'package:material_ui/material_ui.dart';

import 'ms_icon.dart';

/// Chevron that points in the reading direction (RTL-aware).
class DirectionalChevron extends StatelessWidget {
  final Color color;
  final double size;

  const DirectionalChevron({
    super.key,
    required this.color,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return MsIcon(isRtl ? Ms.chevronLeft : Ms.chevronRight, size: size, color: color);
  }
}

/// Forward arrow that follows the reading direction (RTL-aware).
class DirectionalArrow extends StatelessWidget {
  final Color color;
  final double size;

  const DirectionalArrow({
    super.key,
    required this.color,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return MsIcon(isRtl ? Ms.arrowBack : Ms.east, size: size, color: color);
  }
}
