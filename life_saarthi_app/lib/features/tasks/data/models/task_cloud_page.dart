import 'package:cloud_firestore/cloud_firestore.dart';

import 'cloud_task_record.dart';

/// Exact server timestamp plus document ID disambiguates equal timestamps.
class TaskCloudCursor {
  const TaskCloudCursor({required this.updatedAt, required this.id});

  final Timestamp updatedAt;
  final String id;
}

class TaskCloudPage {
  const TaskCloudPage({required this.records, required this.lastCursor});

  final List<CloudTaskRecord> records;
  final TaskCloudCursor? lastCursor;
}

int compareTaskTimestamps(Timestamp a, Timestamp b) {
  final seconds = a.seconds.compareTo(b.seconds);
  return seconds == 0 ? a.nanoseconds.compareTo(b.nanoseconds) : seconds;
}
