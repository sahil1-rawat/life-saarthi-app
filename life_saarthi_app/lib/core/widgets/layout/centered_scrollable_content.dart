import 'package:flutter/material.dart';

/// Centers short content and lets it scroll when the viewport gets smaller.
class CenteredScrollableContent extends StatelessWidget {
  const CenteredScrollableContent({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(padding: padding, child: child),
    );
  }
}
