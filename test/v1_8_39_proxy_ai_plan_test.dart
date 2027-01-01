import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/ordinary_series.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/settings.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/services/ai/llm_task_parser.dart';
import 'package:dont_forget/services/llm_service.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/recovery/runtime_gate.dart';
import 'package:dont_forget/services/windows_system_proxy.dart';
import 'package:dont_forget/ui/widgets/capture_preview_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CaptureAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastBody;
  Duration? lastReceiveTimeout;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastBody = Map<String, dynamic>.from(options.data as Map);
    lastReceiveTimeout = options.receiveTimeout;
    final payload = jsonEncode({
      'choices': [
        {
          'message': {
            'content': jsonEncode({
              'tasks': [
                {
                  'title': '税务师·税法一晚间精学',
                  'requires_confirmation': true,
                  'uncertainties': [],
                  'source_quote': '税法1 周一到周五的晚上7点开始',
                  'summary': '19:00-21:30 增值税与消费税核心章节精讲与刷题',
                  'project': '税务师与CPA备考',
                  'tags': ['税务师', '税法一'],
                  'checklist': ['精读增值税税率与抵扣规则', '完成本节20道客观题', '整理错题本'],
                  'event_time': '2027-01-04 19:00',
                  'lead_time_minutes': 15,
                  'lead_time_desc': '19:00 开始学习，提前 15 分钟提醒进入状态',
                  'time': '2027-01-04 18:45',
                  'is_recurring': true,
                  'recurrence_rule': 'weekly',
                  'repeat_weekdays': [1, 3],
                  'repeat_start': '2027-01-03',
                  'recurrence_desc': '每周一、三 19:00',
                  'quadrant': 2,
                  'urgency': 'General',
                  'importance': 'Important',
                },
              ],
            }),
          },
        },
      ],
    });
    return ResponseBody.fromString(
      payload,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  sqfliteFfiInit();

  group('WindowsSystemProxy', () {
    test('resolves single, scheme-specific, and bypass rules accurately', () {
      const simple = WindowsProxyConfig(
        enabled: true,
        proxyServer: '127.0.0.1:7897',
        proxyOverride: 'localhost;127.*;*.corp.internal;<local>',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/openai'),
          simple,
        ),
        'PROXY 127.0.0.1:7897',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('http://127.0.0.1:11434/api/tags'),
          simple,
        ),
        'DIRECT',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('http://192.168.1.42:8765/status'),
          simple,
        ),
        'DIRECT',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('http://10.0.0.8:8080/'),
          simple,
        ),
        'DIRECT',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('https://git.corp.internal/repo'),
          simple,
        ),
        'DIRECT',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('http://intranet/portal'),
          simple,
        ),
        'DIRECT',
      );

      const perScheme = WindowsProxyConfig(
        enabled: true,
        proxyServer: 'http=127.0.0.1:7890;https=https://127.0.0.1:7891',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('https://api.deepseek.com/chat/completions'),
          perScheme,
        ),
        'PROXY 127.0.0.1:7891',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('http://example.com'),
          perScheme,
        ),
        'PROXY 127.0.0.1:7890',
      );

      const socksOnly = WindowsProxyConfig(
        enabled: true,
        proxyServer: 'socks://127.0.0.1:1080',
      );
      expect(
        WindowsSystemProxy.resolveDirective(
          Uri.parse('https://example.com'),
          socksOnly,
        ),
        'DIRECT',
      );
    });

    test('environment variables take precedence over WinINET config', () {
      const winConfig = WindowsProxyConfig(
        enabled: true,
        proxyServer: '127.0.0.1:7897',
      );
      expect(
        WindowsSystemProxy.findProxy(
          Uri.parse('https://generativelanguage.googleapis.com'),
          environment: {'HTTPS_PROXY': 'http://127.0.0.1:8888'},
          configOverride: winConfig,
        ),
        'PROXY 127.0.0.1:8888',
      );
    });

    test('reads Windows registry safely without crashing', () {
      final config = WindowsSystemProxy.readSystemProxyConfig(
        forceRefresh: true,
      );
      if (Platform.isWindows) {
        expect(config, isNotNull);
      } else {
        expect(config, isNull);
      }
    });
  });

  group('QuickReminderParser study-plan & subject-number hardening', () {
    final now = DateTime(2026, 12, 31, 12, 0);

    test(
      'does not invent midnight 00:50 reminder for multi-subject study plan with 税法1 and 周一到周五',
      () {
        const prompt =
            '帮我做一个学习计划表，创建提醒及学习备考相关计划：\n'
            '税务师学习计划包含： 税法1 财务与会计 涉税法律\n'
            'CPA的: 战略与管理 \n'
            '时间从1月3日开始:周一到周五的晚上7点开始，周六周日的白天，学习计划及内容详细一些';
        expect(QuickReminderParser.parse(prompt, now: now), isNull);
      },
    );

    test('skips noun-attached number 税法1 and parses real clock 明天19点', () {
      final parsed = QuickReminderParser.parse('税法1 明天19点复习', now: now);
      expect(parsed, DateTime(2027, 1, 1, 19, 0));
    });

    test('rejects weekday ranges as single one-shot reminders', () {
      expect(
        QuickReminderParser.parse('周一到周五晚上7点背单词', now: now),
        isNull,
      );
      expect(
        QuickReminderParser.parse('周六周日上午9点刷真题', now: now),
        isNull,
      );
      expect(
        QuickReminderParser.parse('Mon-Fri 19:00 CPA review', now: now),
        isNull,
      );
    });
  });

  group('AI study plan decomposition & parsing', () {
    test('detects planning prompts and leaves ordinary tasks untouched', () {
      expect(
        LlmTaskParser.isPlanningPrompt(
          '帮我做一个学习计划表：税务师税法1、财务与会计、涉税法律，CPA战略与管理，周一到周五晚上7点',
        ),
        isTrue,
      );
      expect(
        LlmTaskParser.isPlanningPrompt('Build an exam prep study plan for CPA'),
        isTrue,
      );
      expect(LlmTaskParser.isPlanningPrompt('明天下午3点开项目例会'), isFalse);
    });

    test(
      'LLMService routes planning prompts to heavy planner with 16384 max_tokens and parses repeat_weekdays/checklist/project/tags',
      () async {
        final dio = Dio();
        final adapter = _CaptureAdapter();
        dio.httpClientAdapter = adapter;
        final service = LLMService(client: dio);
        addTearDown(service.dispose);

        final settings = AppSettings.defaults().copyWith(
          apiKey: 'test-key',
          baseUrl: 'https://example.com/v1',
          modelName: 'test-model',
        );
        final tasks = await service.extractTasks(
          '帮我做一个学习计划表：税务师税法1，从1月3日开始周一到周五晚上7点',
          settings,
        );

        expect(adapter.lastBody?['max_tokens'], 16384);
        expect(adapter.lastReceiveTimeout, const Duration(seconds: 90));
        final systemContent =
            ((adapter.lastBody?['messages'] as List).first as Map)['content']
                as String;
        expect(systemContent, contains('repeat_weekdays'));
        expect(tasks, hasLength(1));

        final task = tasks.single;
        expect(task.taskTitle, '税务师·税法一晚间精学');
        expect(task.eventTime, DateTime(2027, 1, 4, 19, 0));
        expect(task.triggerTime, DateTime(2027, 1, 4, 18, 45));
        expect(task.isRecurring, isTrue);
        expect(task.recurrenceRule, 'weekly');
        expect(task.details.project, '税务师与CPA备考');
        expect(task.details.tags, ['税务师', '税法一']);
        expect(task.details.checklist.length, 3);
        expect(task.details.repeat?.weekdays, [1, 3]);
        expect(task.details.repeat?.start, DateTime(2027, 1, 3));

        // Verify full compatibility with OrdinarySeries expansion.
        final expanded = OrdinarySeries.schedule(
          task,
          DateTime(2026, 12, 31, 12, 0),
        );
        expect(expanded.occurrences, isNotEmpty);
        expect(expanded.occurrences.first.triggerTime, DateTime(2027, 1, 4, 18, 45));
        expect(expanded.occurrences.first.details.checklist.length, 3);
      },
    );

    const existingPlanReminders = [
      '明晚19点提醒我下载复习计划表',
      'Remind me tomorrow at 7 pm to print the study plan',
      '明日の19時に学習計画を印刷するようリマインドして',
      '明晚19点提醒我把学习计划发给同事',
    ];
    for (final text in existingPlanReminders) {
      test('ordinary existing-plan reminder: $text', () {
        expect(LlmTaskParser.isPlanningPrompt(text), isFalse);
      });
      test('ordinary existing-plan transport: $text', () async {
        final dio = Dio();
        final adapter = _CaptureAdapter();
        dio.httpClientAdapter = adapter;
        final service = LLMService(client: dio);
        addTearDown(service.dispose);
        final settings = AppSettings.defaults().copyWith(
          apiKey: 'test-key',
          baseUrl: 'https://example.invalid/v1',
          modelName: 'test-model',
        );
        await service.extractTasks(text, settings);
        expect(adapter.lastBody?['max_tokens'], 4096);
        final systemContent =
            ((adapter.lastBody?['messages'] as List).first as Map)['content']
                as String;
        expect(systemContent, contains('task management AI assistant'));
        expect(systemContent, isNot(contains('Decompose into 8 to 12')));
      });
    }

    test(
      'planning remains available for creation and multi-session prompts',
      () {
        for (final text in [
          '帮我做一个学习计划表，周一到周五晚上7点开始',
          '帮我制定四周英文复习计划',
          'Create a study plan and remind me to print the study plan tomorrow',
          '帮我制定学习计划，明天提醒我打印学习计划表',
          '学習計画を作成して、学習計画を印刷するようリマインドして',
          '学習計画を作成して、毎日リマインドして',
          '周一到周五晚上7点提醒我复习税法',
          'CPA学习计划',
        ]) {
          expect(LlmTaskParser.isPlanningPrompt(text), isTrue, reason: text);
        }
      },
    );

    test('strips <think> reasoning tags before extracting JSON payload', () {
      const wrapped =
          '<think>Let me plan {step: 1} carefully</think>\n'
          '{"tasks":[{"title":"税法一基础精讲","event_time":"2027-01-04 19:00","time":"2027-01-04 18:45","quadrant":2}]}';
      final parsed = LlmTaskParser.parseExtractionContent(wrapped, strict: true);
      expect(parsed, hasLength(1));
      expect(parsed.single.taskTitle, '税法一基础精讲');
    });
  });

  testWidgets(
    'CapturePreviewDialog displays multi-task plan metadata and does not overwrite item 0 triggerTime',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('v1839_preview_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);

      final aiItems = LlmTaskParser.parseExtractionContent(
        jsonEncode({
          'tasks': [
            {
              'title': '税务师·税法一晚间精学',
              'summary': '19:00-21:30 增值税核心精讲',
              'project': '税务师与CPA备考',
              'tags': ['税务师', '税法一'],
              'checklist': ['通读增值税讲义', '完成20道单选'],
              'event_time': '2027-01-04 19:00',
              'lead_time_minutes': 15,
              'time': '2027-01-04 18:45',
              'is_recurring': true,
              'recurrence_rule': 'weekly',
              'repeat_weekdays': [1, 3],
              'repeat_start': '2027-01-03',
              'quadrant': 2,
            },
            {
              'title': 'CPA·战略与管理周末精学',
              'summary': '周六上午 09:30-12:00 战略分析与框架导图',
              'project': '税务师与CPA备考',
              'tags': ['CPA', '战略与管理'],
              'checklist': ['绘制PEST与五力模型导图', '背诵高频主观题考点'],
              'event_time': '2027-01-09 09:30',
              'lead_time_minutes': 15,
              'time': '2027-01-09 09:15',
              'is_recurring': true,
              'recurrence_rule': 'weekly',
              'repeat_weekdays': [6],
              'repeat_start': '2027-01-03',
              'quadrant': 2,
            },
          ],
        }),
        strict: true,
      );

      final rawCapture = Reminder(
        id: 'raw-plan-1',
        taskTitle: '学习计划原文',
        sourceText: '帮我做一个学习计划表...',
        quadrantLevel: 2,
        // Even if an older capture stored a stale local triggerTime, multi-task
        // AI plans must keep AI's schedule for item 0.
        triggerTime: DateTime(2027, 1, 4, 0, 50),
        captureProposalJson: jsonEncode(aiItems.map((e) => e.toJson()).toList()),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(helper),
            runtimeRecoveryGateProvider.overrideWithValue(
              RuntimeRecoveryGate(),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
            home: Scaffold(body: CapturePreviewDialog(task: rawCapture)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('已选 2 / 2 项'), findsOneWidget);
      expect(find.text('@税务师与CPA备考'), findsWidgets);
      expect(find.text('#税法一'), findsOneWidget);
      expect(find.text('每周 一、三'), findsOneWidget);
      expect(find.text('含 2 项步骤清单'), findsWidgets);
      // Item 0 must retain 18:45, NOT the stale 00:50 triggerTime!
      expect(find.textContaining('18:45'), findsOneWidget);
      expect(find.textContaining('00:50'), findsNothing);

      // Toggle select all -> deselects both
      await tester.tap(find.byKey(const ValueKey('capture-toggle-select-all')));
      await tester.pumpAndSettle();
      expect(find.text('已选 0 / 2 项'), findsOneWidget);

      // Confirm button stays pinned in the sticky footer without scrolling.
      final confirmRect = tester.getRect(
        find.byKey(const ValueKey('confirm-capture-proposal')),
      );
      final dialogRect = tester.getRect(find.byType(Dialog));
      expect(confirmRect.bottom, lessThanOrEqualTo(dialogRect.bottom));
      expect(confirmRect.top, greaterThanOrEqualTo(dialogRect.top));
    },
  );
}
