import 'package:cloud_firestore/cloud_firestore.dart';

import 'task.dart';

class CloudTaskRecord {
  const CloudTaskRecord._({
    required this.id,
    required this.task,
    required this.revision,
    required this.updatedAt,
    required this.mutationId,
    required this.schemaVersion,
  });

  static const int currentSchemaVersion = 1;

  final String id;

  // Null when the cloud document represents
  // a deleted task.
  final Task? task;

  final int revision;

  final DateTime updatedAt;

  final String mutationId;

  final int schemaVersion;

  bool get isDeleted => task == null;

  // Convert a committed Firestore document into
  // a CloudTaskRecord.
  factory CloudTaskRecord.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();

    if (data == null) {
      throw StateError('Cloud task document does not exist.');
    }

    final schemaVersion = data['schemaVersion'] as int;

    if (schemaVersion != currentSchemaVersion) {
      throw FormatException('Unsupported cloud task schema: $schemaVersion');
    }

    final revision = data['revision'] as int;

    if (revision < 1) {
      throw const FormatException('Invalid cloud task revision.');
    }

    final isDeleted = data['isDeleted'] as bool;

    final updatedAt = (data['updatedAt'] as Timestamp).toDate().toUtc();

    final mutationId = data['mutationId'] as String;

    if (mutationId.isEmpty) {
      throw const FormatException('Invalid cloud mutation ID.');
    }

    final Task? task;

    if (isDeleted) {
      task = null;
    } else {
      task = Task(
        id: document.id,
        title: data['title'] as String,
        description: data['description'] as String?,
        priority: TaskPriority.values.byName(data['priority'] as String),
        status: TaskStatus.values.byName(data['status'] as String),
        createdAt: (data['createdAt'] as Timestamp).toDate().toUtc(),
        dueDate: _parseOptionalTimestamp(data['dueDate']),
        completedAt: _parseOptionalTimestamp(data['completedAt']),
      );
    }

    return CloudTaskRecord._(
      id: document.id,
      task: task,
      revision: revision,
      updatedAt: updatedAt,
      mutationId: mutationId,
      schemaVersion: schemaVersion,
    );
  }

  // Prepare an active task for a cloud write.
  static Map<String, dynamic> activeTaskData({
    required Task task,
    required int revision,
    required String mutationId,
  }) {
    return {
      ..._metadata(
        revision: revision,
        mutationId: mutationId,
        isDeleted: false,
      ),
      'title': task.title,
      'description': task.description,
      'priority': task.priority.name,
      'status': task.status.name,
      'createdAt': Timestamp.fromDate(task.createdAt.toUtc()),
      'dueDate': _toOptionalTimestamp(task.dueDate),
      'completedAt': _toOptionalTimestamp(task.completedAt),
    };
  }

  // Prepare a deletion record without retaining
  // the original task content.
  static Map<String, dynamic> deletedTaskData({
    required int revision,
    required String mutationId,
  }) {
    return _metadata(
      revision: revision,
      mutationId: mutationId,
      isDeleted: true,
    );
  }

  static Map<String, dynamic> _metadata({
    required int revision,
    required String mutationId,
    required bool isDeleted,
  }) {
    if (revision < 1) {
      throw ArgumentError.value(
        revision,
        'revision',
        'Revision must be at least 1.',
      );
    }

    if (mutationId.isEmpty) {
      throw ArgumentError('Mutation ID cannot be empty.');
    }

    return {
      'revision': revision,
      'mutationId': mutationId,
      'isDeleted': isDeleted,
      'updatedAt': FieldValue.serverTimestamp(),
      'schemaVersion': currentSchemaVersion,
    };
  }

  static DateTime? _parseOptionalTimestamp(Object? value) {
    if (value == null) return null;

    return (value as Timestamp).toDate().toUtc();
  }

  static Timestamp? _toOptionalTimestamp(DateTime? value) {
    if (value == null) return null;

    return Timestamp.fromDate(value.toUtc());
  }
}
