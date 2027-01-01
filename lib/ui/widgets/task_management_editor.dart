part of 'planning_panel.dart';

class TaskManagementEditor extends ConsumerStatefulWidget {
  const TaskManagementEditor({super.key, this.task});
  final Reminder? task;
  @override
  ConsumerState<TaskManagementEditor> createState() =>
      _TaskManagementEditorState();
}

class _TaskManagementEditorState extends ConsumerState<TaskManagementEditor> {
  static const _workdayWeekdays = <int>[1, 2, 3, 4, 5];
  static const _weekendWeekdays = <int>[6, 7];
  static const _everyDayWeekdays = <int>[1, 2, 3, 4, 5, 6, 7];

  late final TextEditingController _title, _tags, _project, _items, _interval;
  late final DataGeneration _generation;
  late final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken _birth;
  late final String _id;
  final _form = GlobalKey<FormState>();
  String _rule = 'none';
  bool _templateApplied = false;
  bool _independent = true;
  HolidayPolicy _holidayPolicy = const HolidayPolicy();
  List<int> _weekdays = [];
  DateTime? _end, _due;
  CalendarExceptions _exceptions = const CalendarExceptions();
  bool _exceptionsValid = true;
  bool _saving = false;
  String t(String key) => planningText(context, key);
  bool get _current =>
      mounted &&
      _runtime.isCurrent(_birth) &&
      ref.read(databaseHelperProvider).isCurrent(_generation);

  bool _weekdaysMatch(List<int> target) {
    final current = _weekdays.toSet();
    return current.length == target.length && current.containsAll(target);
  }

  void _applyWeekdayPreset(List<int> days) {
    if (_saving) return;
    setState(() => _weekdays = List<int>.from(days));
  }

  @override
  void initState() {
    super.initState();
    final task = widget.task != null && OrdinarySeries.isOwner(widget.task!)
        ? OrdinarySeries.template(widget.task!)
        : widget.task;
    _independent = widget.task == null || OrdinarySeries.isOwner(widget.task!);
    _holidayPolicy = HolidayPolicy.fromJson(
      task?.details.data['holiday_policy'],
    );
    _id = task?.id ?? const Uuid().v4();
    final details = task?.details ?? const TaskDetails();
    _title = TextEditingController(text: task?.taskTitle ?? '');
    _tags = TextEditingController(text: details.tags.join(', '));
    _project = TextEditingController(text: details.project);
    _items = TextEditingController(
      text: details.checklist.map((e) => e.label).join('\n'),
    );
    _interval = TextEditingController(text: '${details.repeat?.interval ?? 1}');
    _weekdays = details.repeat?.weekdays.toList() ?? [];
    _end = details.repeat?.end;
    _exceptions = details.repeat?.exceptions ?? const CalendarExceptions();
    _due = task?.triggerTime;
    _rule = task?.recurrenceRule ?? 'none';
    _generation = ref.read(databaseHelperProvider).captureGeneration();
    _runtime = ref.read(runtimeRecoveryGateProvider);
    _birth = _runtime.capture();
  }

  @override
  void dispose() {
    for (final c in [_title, _tags, _project, _items, _interval]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseTemplate() async {
    if (!_current || _saving) return;
    setState(() => _saving = true);
    try {
      final item = await showDialog<TaskTemplate>(
        context: context,
        builder: (_) => const TaskTemplateLibrary(allowApply: true),
      );
      if (!_current || item == null) return;
      setState(() {
        _title.text = item.title;
        _items.text = item.items.join('\n');
        _tags.text = item.tags.join(', ');
        _project.text = item.project;
        _templateApplied = true;
      });
    } finally {
      if (_current) setState(() => _saving = false);
    }
  }

  Future<void> _saveTemplate() async {
    if (!_current || _saving) return;
    setState(() => _saving = true);
    try {
      await showDialog<bool>(
        context: context,
        builder: (_) => TaskTemplateEditorDialog(
          seedTitle: _title.text.trim(),
          seedItems: _items.text
              .split('\n')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
          seedTags: _tags.text
              .split(RegExp('[,，]'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList(),
          seedProject: _project.text.trim(),
        ),
      );
    } finally {
      if (_current) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!mounted ||
        !context.mounted ||
        !_current ||
        _saving ||
        !_form.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);
    try {
      final baseline = widget.task;
      final base = baseline != null && OrdinarySeries.isOwner(baseline)
          ? OrdinarySeries.template(baseline)
          : baseline;
      final details = base?.details ?? const TaskDetails();
      if (baseline != null &&
          OrdinarySeries.isOwner(baseline) &&
          _rule == 'none') {
        throw const FormatException('Pause the plan to stop independent dates');
      }
      var effectiveDue = _due;
      final retainedAnchor =
          _due == base?.triggerTime && _rule == base?.recurrenceRule
          ? details.repeat?.anchor
          : null;
      final labels = _items.text
          .split('\n')
          .map((v) => v.trim())
          .where((v) => v.isNotEmpty)
          .toList();
      if (labels.length > 64 || labels.any((e) => e.length > 512)) {
        throw const FormatException('Too many checklist items');
      }
      final available = _templateApplied
          ? <ChecklistItem>[]
          : [...details.checklist];
      final items = <ChecklistItem>[];
      for (final label in labels) {
        final index = available.indexWhere((item) => item.label == label);
        items.add(
          index < 0
              ? ChecklistItem(const Uuid().v4(), label)
              : available.removeAt(index),
        );
      }
      final tags = _tags.text
          .split(RegExp('[,，]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      final repeat = _rule == 'none'
          ? null
          : RepeatWindow(
              interval: int.parse(_interval.text),
              weekdays: _rule == 'weekly' ? _weekdays : const [],
              exceptions: _exceptions,
              anchor: _exceptions.isEmpty
                  ? retainedAnchor
                  : retainedAnchor ?? _due,
              end: _end == null
                  ? null
                  : DateTime(_end!.year, _end!.month, _end!.day, 23, 59, 59),
            );
      if (_rule != 'none' && _due == null) {
        throw const FormatException('Repeat time required');
      }
      if (_rule != 'none' &&
          (!_exceptionsValid ||
              _exceptions.add.any(
                (day) => day.compareTo(CalendarExceptions.key(_due!)) < 0,
              ))) {
        throw const FormatException('Invalid exception dates');
      }
      if (repeat != null &&
          _due != null &&
          (_exceptions.excludes(_due!) ||
              (!_exceptions.includes(_due!) &&
                  ((_rule == 'weekly' &&
                          _weekdays.isNotEmpty &&
                          !_weekdays.contains(_due!.weekday)) ||
                      (_rule == 'workday' &&
                          _holidayPolicy.mode != 'workdays' &&
                          _due!.weekday > 5))))) {
        final next = repeat.next(
          _due!,
          _due!.subtract(const Duration(microseconds: 1)),
          _rule,
        );
        if (next == null) {
          throw const FormatException('No occurrence inside repeat dates');
        }
        effectiveDue = next;
      }
      if (repeat?.end != null && effectiveDue!.isAfter(repeat!.end!)) {
        throw const FormatException('Repeat end precedes first time');
      }
      final data = {...details.data}..remove('holiday_policy');
      if (_independent && _rule != 'none' && _holidayPolicy.mode != 'none') {
        data['holiday_policy'] = _holidayPolicy.toJson();
      }
      final updated = details.patch({
        'tags': tags,
        'project': _project.text.trim(),
        'checklist': items.map((e) => e.toJson()).toList(),
        'repeat': repeat?.toJson(),
        'data': data,
      });
      final row =
          (base ??
                  Reminder(
                    id: _id,
                    taskTitle: '',
                    quadrantLevel: 2,
                    createdAt: DateTime.now(),
                  ))
              .copyWith(
                taskTitle: _title.text.trim(),
                triggerTime: effectiveDue,
                suggestedTriggerTime:
                    base?.triggerTime == effectiveDue &&
                        base?.recurrenceRule == _rule
                    ? base?.suggestedTriggerTime
                    : null,
                eventTime:
                    base?.eventTime != null &&
                        base?.triggerTime != null &&
                        effectiveDue != null
                    ? effectiveDue.add(
                        base!.eventTime!.difference(base.triggerTime!),
                      )
                    : effectiveDue,
                isRecurring: _rule != 'none',
                recurrenceRule: _rule,
                detailsJson: updated.encode(),
              );
      final notifier = ref.read(remindersProvider.notifier);
      final bool nativeFailed;
      if (_independent && _rule != 'none') {
        final batch = await notifier.saveOrdinarySeries(
          row,
          _generation,
          baseline: baseline,
        );
        nativeFailed = batch.nativeSyncFailures > 0;
      } else {
        final result = baseline == null
            ? await notifier.addReminderForGeneration(row, _generation)
            : await notifier.updateReminderForGeneration(
                row,
                _generation,
                baseline: baseline,
              );
        nativeFailed = result.nativeSyncFailed;
      }
      if (!mounted || !context.mounted || !_current) return;
      if (nativeFailed) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).get('reminderNativeSyncFailed'),
            ),
            action: SnackBarAction(
              label: AppLocalizations.of(context).get('repairNotifications'),
              onPressed: notificationRepairAction(context).onPressed,
            ),
          ),
        );
      }
      Navigator.pop(context);
    } catch (_) {
      if (mounted && context.mounted && _current) {
        InlineFeedback.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t('failed'))));
      }
    } finally {
      if (mounted && context.mounted && _current) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(t('checklist')),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const ValueKey('task-management-title'),
                  controller: _title,
                  maxLength: 160,
                  decoration: InputDecoration(labelText: t('title')),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? l10n.get('taskTitleRequired')
                      : null,
                ),
                TextFormField(
                  key: const ValueKey('task-management-tags'),
                  controller: _tags,
                  decoration: InputDecoration(labelText: t('tags')),
                ),
                TextFormField(
                  key: const ValueKey('task-management-project'),
                  controller: _project,
                  maxLength: 128,
                  decoration: InputDecoration(labelText: t('project')),
                ),
                TextFormField(
                  key: const ValueKey('task-management-items'),
                  controller: _items,
                  maxLines: 5,
                  decoration: InputDecoration(labelText: t('checklist')),
                ),
                if (widget.task == null || widget.task!.details.kind == 'task')
                  Wrap(
                    spacing: 6,
                    children: [
                      TextButton.icon(
                        key: const ValueKey('editor-templates'),
                        onPressed: _saving ? null : _chooseTemplate,
                        icon: const Icon(Icons.library_books_outlined),
                        label: Text(t('useTemplate')),
                      ),
                      TextButton.icon(
                        key: const ValueKey('editor-save-template'),
                        onPressed: _saving ? null : _saveTemplate,
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: Text(t('saveAsTemplate')),
                      ),
                    ],
                  ),
                Wrap(
                  spacing: 4,
                  children: [
                    for (final labels in [
                      const ['证件', '手机', '充电器'],
                      const ['钥匙', '耳机', '垃圾'],
                    ])
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => setState(
                                () => _items.text = labels.join('\n'),
                              ),
                        child: Text(labels.join(' / ')),
                      ),
                  ],
                ),
                DropdownButtonFormField<String>(
                  initialValue: _rule,
                  isExpanded: true,
                  items: [
                    for (final rule in [
                      if (widget.task == null ||
                          !OrdinarySeries.isOwner(widget.task!))
                        'none',
                      'daily',
                      'workday',
                      'weekly',
                      'monthly',
                      'yearly',
                    ])
                      DropdownMenuItem(
                        value: rule,
                        child: Text(
                          l10n.get(
                            'repeat${rule[0].toUpperCase()}${rule.substring(1)}',
                          ),
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() {
                          _rule = v ?? 'none';
                          if (_rule != 'workday' &&
                              _holidayPolicy.mode == 'workdays') {
                            _holidayPolicy = HolidayPolicy(
                              mode: 'skip_holidays',
                              calendar: _holidayPolicy.calendar,
                            );
                          }
                        }),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    _due == null ? t('times') : formatLocalDateTime(_due!),
                  ),
                  onPressed: _saving
                      ? null
                      : () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: _due ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (!mounted ||
                              !context.mounted ||
                              !_current ||
                              date == null) {
                            return;
                          }
                          final time = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay.fromDateTime(
                              _due ?? DateTime.now(),
                            ),
                          );
                          if (mounted &&
                              context.mounted &&
                              _current &&
                              time != null) {
                            setState(
                              () => _due = DateTime(
                                date.year,
                                date.month,
                                date.day,
                                time.hour,
                                time.minute,
                              ),
                            );
                          }
                        },
                ),
                if (_rule != 'none') ...[
                  SwitchListTile(
                    key: const ValueKey('ordinary-independent'),
                    title: Text(routineText(context, 'independent')),
                    subtitle: Text(routineText(context, 'independentHint')),
                    value: _independent,
                    onChanged:
                        _saving ||
                            (widget.task != null &&
                                OrdinarySeries.isOwner(widget.task!))
                        ? null
                        : (value) => setState(() => _independent = value),
                  ),
                  if (_independent)
                    HolidayPolicyEditor(
                      key: ValueKey('ordinary-holidays:$_id'),
                      isCurrent: () => _current,
                      value: _holidayPolicy,
                      enabled: !_saving,
                      onChanged: (value) => setState(() {
                        _holidayPolicy = value;
                        if (value.mode == 'workdays') {
                          _rule = 'workday';
                          _interval.text = '1';
                        }
                      }),
                    ),
                ],
                if (_rule != 'none') ...[
                  CalendarExceptionsEditor(
                    key: const ValueKey('task-date-exceptions'),
                    initial: _exceptions,
                    enabled: !_saving,
                    scopeHint: 'reminderDatesHint',
                    onChanged: (value, raw) => setState(() {
                      _exceptionsValid = value != null;
                      if (value != null) _exceptions = value;
                    }),
                  ),
                  TextFormField(
                    controller: _interval,
                    enabled:
                        !_saving &&
                        (!_independent || _holidayPolicy.mode != 'workdays'),
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: t('interval')),
                    validator: (v) {
                      final n = int.tryParse(v ?? '');
                      return n == null || n < 1 || n > 365 ? t('failed') : null;
                    },
                  ),
                  if (_rule == 'weekly') ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('weekday-preset-workdays'),
                          visualDensity: VisualDensity.compact,
                          label: Text(l10n.get('weekdayPresetWorkdays')),
                          selected: _weekdaysMatch(_workdayWeekdays),
                          onSelected: _saving
                              ? null
                              : (_) => _applyWeekdayPreset(_workdayWeekdays),
                        ),
                        ChoiceChip(
                          key: const ValueKey('weekday-preset-weekend'),
                          visualDensity: VisualDensity.compact,
                          label: Text(l10n.get('weekdayPresetWeekend')),
                          selected: _weekdaysMatch(_weekendWeekdays),
                          onSelected: _saving
                              ? null
                              : (_) => _applyWeekdayPreset(_weekendWeekdays),
                        ),
                        ChoiceChip(
                          key: const ValueKey('weekday-preset-everyday'),
                          visualDensity: VisualDensity.compact,
                          label: Text(l10n.get('weekdayPresetEveryDay')),
                          selected: _weekdaysMatch(_everyDayWeekdays),
                          onSelected: _saving
                              ? null
                              : (_) => _applyWeekdayPreset(_everyDayWeekdays),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (var day = 1; day <= 7; day++)
                          FilterChip(
                            label: Text(
                              DateFormat.E(
                                Localizations.localeOf(context).toLanguageTag(),
                              ).format(DateTime.utc(2024, 1, day)),
                            ),
                            selected: _weekdays.contains(day),
                            onSelected: _saving
                                ? null
                                : (v) => setState(() {
                                    if (v) {
                                      if (!_weekdays.contains(day)) {
                                        _weekdays.add(day);
                                        _weekdays.sort();
                                      }
                                    } else {
                                      _weekdays.remove(day);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ],
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _end ?? _due ?? DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100),
                            );
                            if (mounted &&
                                context.mounted &&
                                _current &&
                                date != null) {
                              setState(() => _end = date);
                            }
                          },
                    child: Text(
                      '${t('repeatEnd')} ${_end == null ? '' : formatLocalDateTime(_end!, pattern: 'yyyy-MM-dd')}',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(l10n.get('cancel')),
        ),
        FilledButton(
          key: const ValueKey('task-management-save'),
          onPressed: _saving ? null : _save,
          child: Text(t('activate')),
        ),
      ],
    );
  }
}
