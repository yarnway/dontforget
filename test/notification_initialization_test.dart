import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/services/notification_service.dart';

class _NativeNotifications implements FlutterLocalNotificationsPlugin {
  final List<String> calls = [];
  final List<String?> androidIcons = [];
  Future<void> Function()? onInitialize;
  Future<void> Function()? onCancel;
  bool failPrimaryIconOnce = false;

  Future<bool> _initialize(InitializationSettings? settings) async {
    final icon = settings?.android?.defaultIcon;
    androidIcons.add(icon);
    calls.add('initialize');
    if (failPrimaryIconOnce && icon == 'ic_stat_dontforget') {
      failPrimaryIconOnce = false;
      throw PlatformException(
        code: 'invalid_icon',
        message: 'The resource ic_stat_dontforget could not be found.',
      );
    }
    await onInitialize?.call();
    calls.add('ready');
    return true;
  }

  Future<void> _cancel() async {
    calls.add('cancel');
    await onCancel?.call();
    calls.add('cancelled');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #initialize:
        final settings = invocation.positionalArguments.isNotEmpty
            ? invocation.positionalArguments.first as InitializationSettings?
            : null;
        return _initialize(settings);
      case #cancel:
        return _cancel();
      case #getNotificationAppLaunchDetails:
        return Future<NotificationAppLaunchDetails?>.value();
      case #zonedSchedule:
        calls.add('schedule');
        return Future<void>.value();
      default:
        throw UnsupportedError('${invocation.memberName}');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _NativeNotifications native;
  late NotificationService service;
  final reminders = <Reminder>[];

  Reminder reminder(String id, {bool completed = false}) {
    final task = Reminder(
      id: id,
      taskTitle: 'Notification protocol test',
      quadrantLevel: 2,
      triggerTime: DateTime.now().add(const Duration(days: 1)),
      isCompleted: completed,
    );
    reminders.add(task);
    return task;
  }

  setUp(() {
    reminders.clear();
    native = _NativeNotifications();
    service = NotificationService.forTesting(
      native,
      usesNativeNotifications: true,
    );
  });

  tearDown(() async {
    native.onCancel = null;
    for (final task in reminders) {
      await service.cancelReminder(task.id);
    }
  });

  test('first schedules await one shared native initialization', () async {
    final initialized = Completer<void>();
    native.onInitialize = () => initialized.future;
    final first = service.scheduleReminder(reminder('first'));
    final second = service.scheduleReminder(reminder('second'));
    await Future<void>.delayed(Duration.zero);
    expect(native.calls.where((call) => call == 'initialize'), hasLength(1));
    expect(native.calls, isNot(contains('schedule')));
    initialized.complete();
    await Future.wait([first, second]);
    expect(native.calls.where((call) => call == 'schedule'), hasLength(2));
    expect(
      native.calls.indexOf('ready'),
      lessThan(native.calls.indexOf('schedule')),
    );
  });

  test('replacement waits until native cancellation has completed', () async {
    final cancelled = Completer<void>();
    native.onCancel = () => cancelled.future;
    final scheduled = service.scheduleReminder(reminder('replacement'));
    await Future<void>.delayed(Duration.zero);
    expect(native.calls, ['cancel']);
    cancelled.complete();
    await scheduled;
    expect(native.calls, [
      'cancel',
      'cancelled',
      'initialize',
      'ready',
      'schedule',
    ]);
  });

  test(
    'completed reminders are cancelled without requesting permission',
    () async {
      await service.scheduleReminder(reminder('completed', completed: true));
      expect(native.calls, ['cancel', 'cancelled']);
    },
  );

  test(
    'falls back to @mipmap/ic_launcher if Android ic_stat_dontforget is missing',
    () async {
      native.failPrimaryIconOnce = true;
      await service.scheduleReminder(reminder('fallback-icon'));
      expect(native.androidIcons, ['ic_stat_dontforget', '@mipmap/ic_launcher']);
      expect(native.calls, [
        'cancel',
        'cancelled',
        'initialize',
        'initialize',
        'ready',
        'schedule',
      ]);
    },
  );
}
