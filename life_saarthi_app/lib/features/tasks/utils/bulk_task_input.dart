import 'package:uuid/uuid.dart';

import '../data/models/task.dart';

abstract final class BulkTaskInput {
  static const maxTasks = 100;
  static const maxTitleLength = 200;

  static List<String> parse(String input) => input
      .split(RegExp(r'\r\n|\n|\r'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList(growable: false);

  static String? validate(List<String> titles) {
    if (titles.isEmpty) {
      return 'Enter at least one task.';
    }
    if (titles.length > maxTasks) {
      return 'Add at most $maxTasks tasks at a time.';
    }
    if (titles.any(
      (title) =>
          title.trim().isEmpty ||
          title.runes.length > maxTitleLength ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(title),
    )) {
      return 'Each task must have a valid title of 1–$maxTitleLength characters.';
    }
    return null;
  }

  static List<Task> createTasks({
    required List<String> titles,
    required TaskPriority priority,
    required DateTime createdAt,
    DateTime? dueDate,
  }) {
    final error = validate(titles);
    if (error != null) {
      throw ArgumentError(error);
    }
    return titles
        .map(
          (title) => Task(
            id: const Uuid().v4(),
            title: title.trim(),
            priority: priority,
            status: TaskStatus.pending,
            createdAt: createdAt.toUtc(),
            dueDate: dueDate,
          ),
        )
        .toList(growable: false);
  }
}
