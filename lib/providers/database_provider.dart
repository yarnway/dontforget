import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database_helper.dart';
import '../services/recovery/runtime_gate.dart';

final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  return DatabaseHelper.instance;
});

final runtimeRecoveryGateProvider = Provider<RuntimeRecoveryGate>((ref) {
  return RuntimeRecoveryGate();
});

/// Synchronous registration by the visible workspace; native menu calls do not
/// navigate over an editor or replay into a new recovery session.
final workspaceToolsCommandProvider = Provider(
  (ref) => WorkspaceToolsCommand(),
);

class WorkspaceToolsCommand {
  bool Function()? open;
  bool Function()? search;
  bool Function(String query, {String? filterName})? searchWithQuery;
  void Function(String recordId)? playMedia;
}
