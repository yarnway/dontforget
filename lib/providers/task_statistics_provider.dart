import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/task_statistics.dart';
import 'providers.dart';

/// Cached single-pass workspace statistics tied to [workspaceRemindersProvider].
/// Avoids recomputing full-library facets every time an editor or dashboard opens.
final taskStatisticsProvider = Provider<TaskStatistics>((ref) {
  return TaskStatistics.from(ref.watch(workspaceRemindersProvider));
});
