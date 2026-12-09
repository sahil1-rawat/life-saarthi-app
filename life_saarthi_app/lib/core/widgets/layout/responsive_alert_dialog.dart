import 'package:flutter/material.dart';

/// Lets the actions scroll with the message when the viewport is very short.
class ResponsiveAlertDialog extends StatelessWidget {
  const ResponsiveAlertDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.backgroundColor,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight =
            constraints.maxHeight - MediaQuery.viewInsetsOf(context).bottom;
        if (availableHeight >= 200) {
          return AlertDialog(
            scrollable: true,
            backgroundColor: backgroundColor,
            title: title,
            content: content,
            actions: actions,
          );
        }

        return AlertDialog(
          scrollable: true,
          backgroundColor: backgroundColor,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          title: title,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              content,
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 4,
                overflowAlignment: OverflowBarAlignment.end,
                children: actions,
              ),
            ],
          ),
        );
      },
    );
  }
}
