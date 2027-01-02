part of 'medication_plan_panel.dart';

extension _MedicationPlanSections on _MedicationPlanPanelState {
  Widget _buildMealSettings() => ExpansionTile(
    title: Text(t('mealSettings')),
    children: [
      Text(t('mealSettingsHint')),
      for (final raw in _meals)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                _field(
                  'label',
                  t('mealLabel'),
                  target: raw as Map<String, dynamic>,
                ),
                TextFormField(
                  key: ValueKey('meal-clock:${raw['id']}:$_formRevision'),
                  initialValue: raw['time']?.toString() ?? '',
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: t('mealClock'),
                    hintText: 'HH:mm',
                  ),
                  onChanged: (v) => _change(
                    () => raw['time'] = v.trim().replaceAll('：', ':'),
                    debounced: true,
                  ),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _change(() => _meals.remove(raw)),
                  child: Text(t('remove')),
                ),
              ],
            ),
          ),
        ),
      TextButton.icon(
        key: const ValueKey('add-meal'),
        onPressed: _busy || _meals.length >= 8
            ? null
            : () => _change(
                () => (_draft['meals'] ??= <dynamic>[]).add({
                  'id': DateTime.now().microsecondsSinceEpoch.toString(),
                  'label': '',
                  'time': '',
                }),
              ),
        icon: const Icon(Icons.add),
        label: Text(t('addMeal')),
      ),
    ],
  );

  Widget _buildMealLinks(Map<String, dynamic> medicine) {
    final links = medicine['meal_links'] as List? ?? [];
    return ExpansionTile(
      title: Text(t('mealLink')),
      children: [
        Text(t('mealOffsetHint')),
        for (var i = 0; i < links.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'meal-choice:${medicine['id']}:$i:${_meals.map((m) => m['id']).join(',')}:$_formRevision',
                    ),
                    initialValue:
                        _meals.any((m) => m['id'] == links[i]['meal_id'])
                        ? links[i]['meal_id']
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t('mealLabel')),
                    items: [
                      for (final meal in _meals)
                        DropdownMenuItem(
                          value: meal['id'] as String,
                          child: Text(
                            meal['label']?.toString().isNotEmpty == true
                                ? meal['label'].toString()
                                : t('mealLabel'),
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => _change(() => links[i]['meal_id'] = v ?? ''),
                  ),
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'meal-side:${medicine['id']}:$i:$_formRevision',
                    ),
                    initialValue:
                        links[i]['side'] as String? ??
                        (links[i]['offset'] == null
                            ? null
                            : (links[i]['offset'] as int) < 0
                            ? 'before'
                            : 'after'),
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t('mealSide')),
                    items: [
                      DropdownMenuItem(
                        value: 'before',
                        child: Text(t('beforeMeal')),
                      ),
                      DropdownMenuItem(
                        value: 'after',
                        child: Text(t('afterMeal')),
                      ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => _change(
                            () => _updateMealOffset(
                              links[i] as Map<String, dynamic>,
                              side: v,
                            ),
                          ),
                  ),
                  TextFormField(
                    key: ValueKey(
                      'meal-offset:${medicine['id']}:$i:$_formRevision',
                    ),
                    initialValue:
                        links[i]['minutes']?.toString() ??
                        (links[i]['offset'] as int?)?.abs().toString() ??
                        '',
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: t('mealOffset')),
                    onChanged: (v) => _change(
                      () => _updateMealOffset(
                        links[i] as Map<String, dynamic>,
                        minutes: v,
                      ),
                      debounced: true,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _change(() {
                            links.removeAt(i);
                            _formRevision++;
                          }),
                    child: Text(t('remove')),
                  ),
                ],
              ),
            ),
          ),
        TextButton.icon(
          key: ValueKey('add-meal-link:${medicine['id']}'),
          onPressed:
              _busy || links.length + (medicine['times'] as List).length >= 8
              ? null
              : () => _change(
                  () => (medicine['meal_links'] ??= <dynamic>[]).add({
                    'meal_id': '',
                    'offset': null,
                  }),
                ),
          icon: const Icon(Icons.add),
          label: Text(t('addMealLink')),
        ),
      ],
    );
  }

  void _updateMealOffset(
    Map<String, dynamic> link, {
    String? side,
    String? minutes,
  }) {
    link['side'] =
        side ??
        link['side'] ??
        (link['offset'] == null
            ? null
            : (link['offset'] as int) < 0
            ? 'before'
            : 'after');
    link['minutes'] =
        minutes ??
        link['minutes'] ??
        (link['offset'] as int?)?.abs().toString() ??
        '';
    final value = int.tryParse(link['minutes'].toString());
    link['offset'] =
        value == null || value < 0 || value > 180 || link['side'] == null
        ? null
        : link['side'] == 'before'
        ? -value
        : value;
  }

  Widget _buildMedicineCard(
    BuildContext context,
    List<dynamic> medicines,
    int i,
  ) => Card(
    key: ValueKey('medicine-form:${medicines[i]['id']}:$_formRevision'),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${t('medication')} ${i + 1}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final key in [
            'name',
            'strength',
            'amount',
            'unit',
            'meal',
            'start',
            'end',
            'notes',
            'evidence',
          ])
            _field(
              key,
              t(key),
              target: medicines[i] as Map<String, dynamic>,
              lines: key == 'notes' || key == 'evidence' ? 2 : 1,
            ),
          Text(t('medicineDates')),
          TextFormField(
            key: ValueKey('${medicines[i]['id']}:times'),
            initialValue: (medicines[i]['times'] as List).join(', '),
            enabled: !_busy,
            decoration: InputDecoration(labelText: t('times')),
            onChanged: (v) => _change(
              () => medicines[i]['times'] = v
                  .split(RegExp('[,，、]'))
                  .map((e) => e.trim().replaceAll('：', ':'))
                  .where((e) => e.isNotEmpty)
                  .toList(),
              debounced: true,
            ),
          ),
          _buildMealLinks(medicines[i] as Map<String, dynamic>),
          _evidence(medicines[i] as Map<String, dynamic>),
          if ((medicines[i]['unresolved'] as List).isNotEmpty) ...[
            Text(
              '${t('unresolved')}${(medicines[i]['unresolved'] as List).join('；')}',
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _change(() => medicines[i]['unresolved'] = []),
              child: Text(t('reviewed')),
            ),
          ],
          TextButton(
            onPressed: _busy
                ? null
                : () => _change(() => medicines.removeAt(i)),
            child: Text(t('remove')),
          ),
        ],
      ),
    ),
  );

  List<Widget> _buildPreviewSection() => [
    Text('${t('doses')}: ${_preview!.length}'),
    for (final dose in [
      ..._preview!.take(4),
      if (_preview!.length > 4) _preview!.last,
    ])
      ListTile(
        dense: true,
        title: Text(dose.taskTitle),
        subtitle: Text(
          '${formatLocalDateTime((dose.eventTime ?? dose.triggerTime)!)}\n${dose.taskSummary}',
        ),
      ),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: _confirmed,
      onChanged: _busy
          ? null
          : (v) => _updateState(() => _confirmed = v ?? false),
      title: Text(t('confirmMedication')),
    ),
    FilledButton(
      onPressed: _busy || !_confirmed ? null : _activate,
      child: Text(t('activate')),
    ),
  ];

  Widget _buildDailyDayStepper(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final todayKey = MedicationPlan.dateKey(DateTime.now());
    final selectedKey = MedicationPlan.dateKey(_day);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        IconButton(
          key: const ValueKey('medication-day-prev'),
          tooltip: l10n.get('previousDay'),
          visualDensity: VisualDensity.compact,
          onPressed: _busy
              ? null
              : () => _updateState(
                  () => _day = _day.subtract(const Duration(days: 1)),
                ),
          icon: const Icon(Icons.chevron_left),
        ),
        TextButton.icon(
          icon: const Icon(Icons.calendar_today),
          label: Text('${t('doseRange')} · $selectedKey'),
          onPressed: _busy
              ? null
              : () async {
                  final day = await showDatePicker(
                    context: context,
                    initialDate: _day,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (mounted && context.mounted && _current && day != null) {
                    _updateState(() => _day = day);
                  }
                },
        ),
        IconButton(
          key: const ValueKey('medication-day-next'),
          tooltip: l10n.get('nextDay'),
          visualDensity: VisualDensity.compact,
          onPressed: _busy
              ? null
              : () => _updateState(
                  () => _day = _day.add(const Duration(days: 1)),
                ),
          icon: const Icon(Icons.chevron_right),
        ),
        if (selectedKey != todayKey)
          TextButton(
            key: const ValueKey('medication-day-today'),
            onPressed: _busy
                ? null
                : () => _updateState(() => _day = DateTime.now()),
            child: Text(l10n.get('jumpToToday')),
          ),
      ],
    );
  }

  Widget _buildDailyDoseCard(Reminder dose) => Card(
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${formatLocalDateTime((dose.eventTime ?? dose.triggerTime)!)} · ${dose.taskTitle}',
          ),
          Text(dose.taskSummary ?? ''),
          if (dose.isCompleted)
            Text(
              dose.details.effectiveDoseOutcome == 'not_taken'
                  ? t('notTaken')
                  : dose.details.effectiveDoseOutcome == 'taken'
                  ? t('taken')
                  : t('pending'),
            )
          else
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _busy || dose.details.paused
                      ? null
                      : () => _dose(dose, true),
                  child: Text(t('taken')),
                ),
                TextButton(
                  onPressed: _busy || dose.details.paused
                      ? null
                      : () => _dose(dose, false),
                  child: Text(t('notTaken')),
                ),
              ],
            ),
          if (dose.details.actualDoseTakenAt != null)
            Text(
              '${t('actualDoseTime')}: ${formatLocalDateTime(dose.details.actualDoseTakenAt!)}',
            )
          else if (dose.isCompleted && dose.details.completedAt != null)
            Text(
              '${t('recordedDoseTime')}: ${formatLocalDateTime(dose.details.completedAt!)}',
            ),
          TextButton.icon(
            key: ValueKey('dose-time:${dose.id}'),
            onPressed: _busy || dose.details.paused
                ? null
                : () => _recordDoseTime(dose),
            icon: const Icon(Icons.edit_calendar),
            label: Text(
              t(
                dose.details.actualDoseTakenAt == null
                    ? 'recordDoseTime'
                    : 'correctDoseTime',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
