part of 'backup_inspector.dart';

class _Validated {
  _Validated(
    this.version,
    this.timestamp,
    this.counts,
    this.credentials,
    this.paths,
    this.unresolved,
  );
  final int version;
  final DateTime? timestamp;
  final Map<String, int> counts;
  final bool credentials;
  final List<String> paths;
  final int unresolved;
}

Future<_Validated> _validateInIsolate(
  Map<String, Object?>? data,
  String copyPath,
  int maxRows,
  BackupInspectionCancellation token,
) async {
  token.throwIfCancelled();
  final messages = ReceivePort();
  final exits = ReceivePort();
  final exited = Completer<void>();
  final exitSubscription = exits.listen((_) {
    if (!exited.isCompleted) {
      exited.complete();
    }
  });
  final completion = Completer<_Validated>();
  final subscription = messages.listen((message) {
    if (completion.isCompleted) {
      return;
    }
    if (message is _Validated) {
      completion.complete(message);
    } else {
      completion.completeError(
        BackupInspectionException(
          message is BackupInspectionError
              ? message
              : BackupInspectionError.invalidFormat,
        ),
      );
    }
  });
  final result = Future.any([
    completion.future,
    token._cancelled.future.then<_Validated>(
      (_) => _fail(BackupInspectionError.cancelled),
    ),
  ]);
  // Subscribe before spawning; a tiny malformed file may finish immediately.
  unawaited(result.then<void>((_) {}, onError: (Object _) {}));
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _validationWorker,
      (messages.sendPort, data, copyPath, maxRows),
      onError: messages.sendPort,
      onExit: exits.sendPort,
      errorsAreFatal: true,
    );
    // Race a single token Future; the worker is killed in finally before the
    // copied file is deleted. No unobserved decode work survives cancellation.
    return await result;
  } finally {
    worker?.kill(priority: Isolate.immediate);
    if (worker != null) {
      await exited.future;
    }
    await subscription.cancel();
    await exitSubscription.cancel();
    messages.close();
    exits.close();
  }
}

void _validationWorker((SendPort, Map<String, Object?>?, String, int) request) {
  try {
    final raw = request.$2 ?? _decodeJson(File(request.$3).readAsStringSync());
    if (raw is! Map<String, dynamic>) {
      _fail(BackupInspectionError.invalidFormat);
    }
    request.$1.send(_validate(raw, request.$4));
  } on BackupInspectionException catch (error) {
    request.$1.send(error.code);
  } catch (_) {
    request.$1.send(BackupInspectionError.invalidFormat);
  }
}

Object? _decodeJson(String text) {
  try {
    return decodeStoredJson(text);
  } catch (_) {
    _fail(BackupInspectionError.invalidFormat);
  }
}

_Validated _validate(Map<String, dynamic> data, int maxRows) {
  _checkVersion(data['version']);
  if (data.length != 5 ||
      !data.keys.toSet().containsAll([
        'version',
        'timestamp',
        ..._tables.values,
      ])) {
    _fail(BackupInspectionError.invalidSchema);
  }
  final timestamp = data['timestamp'] == null
      ? null
      : tryParseStoredDateTime(data['timestamp']);
  if (data['timestamp'] != null && timestamp == null) {
    _fail(BackupInspectionError.invalidData);
  }
  Schema14Shape? version14Shape;
  if (data['version'] == 14) {
    final settings = data['settings'];
    if (settings is! List || settings.length != 1 || settings.single is! Map) {
      _fail(BackupInspectionError.invalidSchema);
    }
    final keys = (settings.single as Map).keys;
    if (keys.any((key) => key is! String)) {
      _fail(BackupInspectionError.invalidSchema);
    }
    version14Shape = identifySchema14FromSettings(keys.cast<String>().toSet());
    if (version14Shape == null) _fail(BackupInspectionError.invalidSchema);
    final reminders = data['reminders'];
    if (reminders is List && reminders.isNotEmpty) {
      if (reminders.first is! Map) _fail(BackupInspectionError.invalidSchema);
      final reminderKeys = (reminders.first as Map).keys;
      if (reminderKeys.any((key) => key is! String)) {
        _fail(BackupInspectionError.invalidSchema);
      }
      version14Shape = identifySchema14(
        settingsColumns: keys.cast<String>().toSet(),
        reminderColumns: reminderKeys.cast<String>().toSet(),
      );
      if (version14Shape == null) _fail(BackupInspectionError.invalidSchema);
    }
  }
  Schema15Shape? version15Shape;
  if (data['version'] == 15) {
    final settings = data['settings'];
    final reminders = data['reminders'];
    if (settings is! List ||
        settings.length != 1 ||
        settings.single is! Map ||
        reminders is! List) {
      _fail(BackupInspectionError.invalidSchema);
    }
    final settingsKeys = (settings.single as Map).keys;
    if (settingsKeys.any((key) => key is! String) ||
        settingsKeys.length != schema15SettingsColumns.length ||
        !settingsKeys.toSet().containsAll(schema15SettingsColumns)) {
      _fail(BackupInspectionError.invalidSchema);
    }
    // Both v15 variants have identical settings. With no reminders there is
    // no extension data to preserve; either variant imports to the same v16.
    version15Shape = Schema15Shape.recordReminder;
    if (reminders.isNotEmpty) {
      if (reminders.first is! Map) _fail(BackupInspectionError.invalidSchema);
      final reminderKeys = (reminders.first as Map).keys;
      if (reminderKeys.any((key) => key is! String)) {
        _fail(BackupInspectionError.invalidSchema);
      }
      version15Shape = identifySchema15(
        settingsColumns: settingsKeys.cast<String>().toSet(),
        reminderColumns: reminderKeys.cast<String>().toSet(),
      );
      if (version15Shape == null) _fail(BackupInspectionError.invalidSchema);
    }
  }
  final ids = <String, Set<String>>{};
  final counts = <String, int>{};
  for (final table in _tables.values) {
    final rows = data[table];
    if (rows is! List) {
      _fail(BackupInspectionError.invalidData);
    }
    if (rows.length > maxRows) {
      _fail(BackupInspectionError.tooManyRows);
    }
    counts[table] = rows.length;
    ids[table] = {};
    final fields = _columnsFor(
      table,
      data['version'] as int,
      version14Shape: version14Shape,
      version15Shape: version15Shape,
    );
    for (final row in rows) {
      if (row is! Map ||
          row.length != fields.length ||
          !fields.keys.every(row.containsKey)) {
        _fail(BackupInspectionError.invalidSchema);
      }
      for (final field in fields.entries) {
        final value = row[field.key], type = field.value;
        if (value == null && type.endsWith('?')) {
          continue;
        }
        final valid = switch (type[0]) {
          's' => value is String,
          'd' => tryParseStoredDateTime(value) != null,
          'b' => value is int && (value == 0 || value == 1),
          'q' => value is int && value >= 1 && value <= 4,
          'i' => value is int && value >= 0 && value <= 5,
          'n' => value is int && value >= 0,
          _ => false,
        };
        if (!valid) {
          _fail(BackupInspectionError.invalidData);
        }
      }
      final id = row['id'] as String;
      if (id.trim().isEmpty || !ids[table]!.add(id)) {
        _fail(BackupInspectionError.invalidData);
      }
    }
  }
  if (counts['settings'] != 1 || !ids['settings']!.contains('default')) {
    _fail(BackupInspectionError.invalidData);
  }
  final settings = (data['settings'] as List).single as Map;
  late AppSettings parsedSettings;
  try {
    // Validate the nested document too, including duplicate JSON keys.
    if (data['version'] >= 10) {
      _decodeJson(settings['ai_profiles_json'] as String);
    }
    final drafts = settings['workspace_drafts_json'];
    if (drafts != null) {
      if (drafts is! String || drafts.length > 1048576) {
        _fail(BackupInspectionError.invalidData);
      }
      final decoded = _decodeJson(drafts);
      if (decoded is! Map<String, dynamic>) {
        _fail(BackupInspectionError.invalidData);
      }
      SavedTaskFilter.decode(decoded[SavedTaskFilter.storageKey]);
      TaskTemplate.decode(decoded[TaskTemplate.storageKey]);
    }
    parsedSettings = AppSettings.fromJson(Map<String, dynamic>.from(settings));
  } catch (_) {
    _fail(BackupInspectionError.invalidData);
  }
  final mediaPaths = <String>[];
  for (final row in data['media_records']) {
    if (!const [
      'text',
      'audio',
      'image',
      'video',
      'file',
    ].contains(row['type'])) {
      _fail(BackupInspectionError.invalidData);
    }
    if (row['type'] != 'text') {
      mediaPaths.add(row['content_or_path'] as String);
    }
  }
  var unresolved = 0;
  final version = data['version'] as int;
  final v16ReminderColumns = version >= 14 ? _columnsFor('reminders', 16) : null;
  final mediaIds = ids['media_records']!;
  final reminderIds = ids['reminders']!;
  const validOrigins = {'unknown', 'manual', 'aiSuggested'};
  const validRecurrenceRules = {
    'none',
    'daily',
    'workday',
    'weekly',
    'monthly',
    'yearly',
  };
  const validContextTypes = {'wifi', 'profile'};
  const validContextProfiles = {
    'general',
    'office',
    'deepWork',
    'home',
    'commute',
  };
  final checkOrigin =
      version >= 16 ||
      (version == 15 && version15Shape == Schema15Shape.recordReminder) ||
      (version == 14 && version14Shape == Schema14Shape.reminderOrigin);

  for (final row in data['reminders']) {
    if (checkOrigin && !validOrigins.contains(row['trigger_time_origin'])) {
      _fail(BackupInspectionError.invalidData);
    }
    Object? decodedProposal;
    for (final field in const ['capture_proposal_json', 'word_progress_json']) {
      final encoded = row[field];
      if (encoded == null) continue;
      if (encoded is! String || encoded.length > 300000) {
        _fail(BackupInspectionError.invalidData);
      }
      Object? decoded;
      try {
        decoded = _decodeJson(encoded);
      } catch (_) {
        _fail(BackupInspectionError.invalidData);
      }
      if (field == 'capture_proposal_json') {
        if (decoded is! List ||
            decoded.isEmpty ||
            decoded.length > 32 ||
            decoded.any(
              (proposal) =>
                  proposal is! Map ||
                  proposal['id'] is! String ||
                  proposal['task_title'] is! String ||
                  (proposal['task_title'] as String).trim().isEmpty ||
                  proposal['quadrant_level'] is! int ||
                  (proposal['quadrant_level'] as int) < 1 ||
                  (proposal['quadrant_level'] as int) > 4 ||
                  proposal['capture_proposal_json'] != null ||
                  (proposal['trigger_time'] != null &&
                      tryParseStoredDateTime(proposal['trigger_time']) ==
                          null) ||
                  (proposal['event_time'] != null &&
                      tryParseStoredDateTime(proposal['event_time']) == null),
            )) {
          _fail(BackupInspectionError.invalidData);
        }
        decodedProposal = decoded;
      } else if (decoded is! Map && decoded is! List) {
        _fail(BackupInspectionError.invalidData);
      }
    }
    late final TaskDetails details;
    try {
      details = TaskDetails.decode(row['details_json'] as String?);
      for (final id in details.attachmentIds) {
        if (!mediaIds.contains(id)) unresolved++;
      }
    } catch (_) {
      _fail(BackupInspectionError.invalidData);
    }
    if (row['record_id'] != null && !mediaIds.contains(row['record_id'])) {
      unresolved++;
    }
    for (final field in const ['linked_task_ids', 'sub_tasks']) {
      final encoded = row[field] as String?;
      if (encoded != null && encoded.trim().isNotEmpty) {
        final list = _decodeJson(encoded);
        if (list is! List || list.any((item) => item is! String)) {
          _fail(BackupInspectionError.invalidData);
        }
        if (list.length > maxRows) {
          _fail(BackupInspectionError.tooManyRows);
        }
        if (field == 'linked_task_ids') {
          for (final id in list) {
            if ((id as String).trim().isEmpty) {
              _fail(BackupInspectionError.invalidData);
            }
            if (!reminderIds.contains(id)) unresolved++;
          }
        }
      }
    }
    if (row['recurrence_rule'] != null &&
        !validRecurrenceRules.contains(row['recurrence_rule'])) {
      _fail(BackupInspectionError.invalidData);
    }
    if (version >= 15) {
      try {
        if (details.kind == 'medicationPlan') {
          MedicationPlan.fromJson(details.data);
        }
        if (details.kind == 'medication') Medicine.fromJson(details.data);
        if (details.kind == 'departure') DeparturePlan.fromJson(details.data);
      } catch (_) {
        _fail(BackupInspectionError.invalidData);
      }
    }
    if (version >= 14) {
      try {
        LearningQueueService.decode(row['word_progress_json'] as String?);
        if (decodedProposal is List) {
          for (final candidate in decodedProposal) {
            if (candidate is! Map ||
                candidate.keys.any(
                  (key) => !v16ReminderColumns!.containsKey(key),
                )) {
              throw const FormatException();
            }
            // Reminder.fromJson eagerly calls TaskDetails.decode (which runs
            // decodeStoredJson) when details_json is present.
            Reminder.fromJson(Map<String, dynamic>.from(candidate));
          }
        }
      } catch (_) {
        _fail(BackupInspectionError.invalidData);
      }
    }
    final context = row['context_trigger'] as String?;
    if (context != null && context.trim().isNotEmpty) {
      final rule = _decodeJson(context);
      if (rule is! Map ||
          !rule.containsKey('type') ||
          !rule.containsKey('value') ||
          rule.keys.any(
            (key) => key != 'type' && key != 'value' && key != 'prompt',
          ) ||
          !validContextTypes.contains(rule['type']) ||
          rule['value'] is! String ||
          (rule['value'] as String).trim().isEmpty ||
          (rule.containsKey('prompt') && rule['prompt'] is! String) ||
          (rule['type'] == 'profile' &&
              !validContextProfiles.contains(rule['value']))) {
        _fail(BackupInspectionError.invalidData);
      }
    }
  }
  // Independent dates are meaningful only with their durable owner. Reject a
  // malformed restore rather than silently rebuilding or losing dated history.
  if (data['version'] >= 15) {
    try {
      final reminders = (data['reminders'] as List)
          .map((e) => Reminder.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final byId = {for (final row in reminders) row.id: row};
      for (final row in reminders) {
        if (OrdinarySeries.isOwner(row)) {
          if (row.triggerTime != null ||
              row.eventTime != null ||
              row.isRecurring ||
              row.snoozedAt != null) {
            throw const FormatException('Invalid independent owner');
          }
          final template = OrdinarySeries.template(row);
          if (HolidayPolicy.fromJson(row.details.data['holiday_policy']).mode ==
                  'workdays' &&
              (template.recurrenceRule != 'workday' ||
                  (row.details.repeat?.interval ?? 1) != 1)) {
            throw const FormatException('Invalid workday series');
          }
        } else if (OrdinarySeries.isOccurrence(row)) {
          final owner = byId[row.details.planId];
          final scheduled = TaskDetails.date(row.details.data['scheduled_at'])!;
          if (owner == null ||
              !OrdinarySeries.isOwner(owner) ||
              row.isRecurring ||
              row.details.repeat != null ||
              row.id !=
                  '${owner.id}:ordinary:${CalendarExceptions.key(scheduled)}') {
            throw const FormatException('Invalid independent date reference');
          }
        }
      }
    } catch (_) {
      _fail(BackupInspectionError.invalidData);
    }
  }
  return _Validated(
    data['version'] as int,
    timestamp,
    counts,
    parsedSettings.speech.apiKey.isNotEmpty ||
        (parsedSettings.apiKey.isNotEmpty &&
            !isCredentialReference(parsedSettings.apiKey)) ||
        parsedSettings.effectiveProfiles.any(
          (p) =>
              p.settings.apiKey.isNotEmpty &&
              !isCredentialReference(p.settings.apiKey),
        ),
    mediaPaths,
    unresolved,
  );
}
