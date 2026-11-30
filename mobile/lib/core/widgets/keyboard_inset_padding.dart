import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Isolates keyboard `viewInsets.bottom` subscriptions so only bottom padding
/// updates during keyboard open/close frames without rebuilding inner forms or lists.
class KeyboardInsetPadding extends StatelessWidget {
  final Widget child;
  final EdgeInsets extraPadding;
  final bool includeBottomSafeArea;

  const KeyboardInsetPadding({
    super.key,
    required this.child,
    this.extraPadding = EdgeInsets.zero,
    this.includeBottomSafeArea = false,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = includeBottomSafeArea
        ? MediaQuery.viewPaddingOf(context).bottom
        : 0.0;
    final effectiveBottom = math.max(bottomInset, bottomSafe);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        extraPadding.left,
        extraPadding.top,
        extraPadding.right,
        extraPadding.bottom + effectiveBottom,
      ),
      child: child,
    );
  }
}
