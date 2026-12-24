import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('@term matches a standalone mention after an embedded occurrence', () {
    final index = TaskSearchIndex([
      Reminder(
        id: 'later-mention',
        taskTitle: '转发 mail@team 的回执给 @team 复核',
        quadrantLevel: 2,
      ),
      Reminder(
        id: 'embedded-only',
        taskTitle: '回复 mail@team 的邮件',
        quadrantLevel: 2,
      ),
    ]);
    expect(index.search('@team').map((task) => task.id), ['later-mention']);
  });
}
