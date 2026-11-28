import 'package:flutter/widgets.dart';

/// Distinguishes the selected tab from a preloaded or swipe-revealed neighbour.
class ShellBranchScope extends InheritedWidget {
  const ShellBranchScope({
    required this.current,
    required super.child,
    super.key,
  });

  final bool current;

  /// Standalone routes have no shell and count as selected.
  static bool isCurrentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellBranchScope>()?.current ??
      true;

  @override
  bool updateShouldNotify(ShellBranchScope oldWidget) =>
      current != oldWidget.current;
}
