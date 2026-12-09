import 'package:flutter/material.dart';

/// A scrollable modal body below a route that handles top and side insets.
///
/// Modal sheets have no Scaffold to resize their body for the keyboard.
class KeyboardInsetScrollView extends StatelessWidget {
  const KeyboardInsetScrollView({
    super.key,
    required this.padding,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(padding: padding, child: child),
      ),
    );
  }
}
