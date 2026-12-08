import 'dart:developer' as dev;

import 'package:flutter/foundation.dart';

enum LogLevel { debug, info, success, warning, error, critical, sync, database }

enum LogColor { white, grey, red, green, yellow, blue, purple, cyan }

class AppLogger {
  AppLogger._();

  static bool get _isEnabled => kDebugMode;

  // Disable if the console does not support ANSI styling.
  static bool enableColors = true;

  // ANSI formatting codes.
  static const String _reset = '\x1B[0m';
  static const String _bold = '\x1B[1m';
  static const String _underline = '\x1B[4m';

  static String _colorCode(LogColor color) {
    return switch (color) {
      LogColor.white => '\x1B[37m',
      LogColor.grey => '\x1B[90m',
      LogColor.red => '\x1B[91m',
      LogColor.green => '\x1B[92m',
      LogColor.yellow => '\x1B[93m',
      LogColor.blue => '\x1B[94m',
      LogColor.purple => '\x1B[95m',
      LogColor.cyan => '\x1B[96m',
    };
  }

  static LogColor _defaultColor(LogLevel level) {
    return switch (level) {
      LogLevel.debug => LogColor.grey,
      LogLevel.info => LogColor.blue,
      LogLevel.success => LogColor.green,
      LogLevel.warning => LogColor.yellow,
      LogLevel.error => LogColor.red,
      LogLevel.critical => LogColor.red,
      LogLevel.sync => LogColor.purple,
      LogLevel.database => LogColor.cyan,
    };
  }

  static int _severity(LogLevel level) {
    return switch (level) {
      LogLevel.debug => 500,
      LogLevel.info => 800,
      LogLevel.success => 800,
      LogLevel.sync => 800,
      LogLevel.database => 800,
      LogLevel.warning => 900,
      LogLevel.error => 1000,
      LogLevel.critical => 1200,
    };
  }

  static void log(
    dynamic message, {
    Object? error,
    StackTrace? stackTrace,
    String name = 'APP_LOG',
    LogLevel level = LogLevel.info,
    LogColor? color,
    bool bold = false,
    bool underline = false,
    bool important = false,
  }) {
    if (!_isEnabled) return;

    final selectedColor = color ?? _defaultColor(level);

    final isImportant = important || level == LogLevel.critical;

    final prefix = important
        ? '[IMPORTANT][${level.name.toUpperCase()}]'
        : '[${level.name.toUpperCase()}]';

    final text = '$prefix $message';

    final formattedMessage = enableColors
        ? '${_colorCode(selectedColor)}'
              '${bold || isImportant ? _bold : ''}'
              '${underline || isImportant ? _underline : ''}'
              '$text$_reset'
        : text;

    dev.log(
      formattedMessage,
      name: name,
      level: _severity(level),
      error: error,
      stackTrace: stackTrace,
      time: DateTime.now(),
    );
  }
}
