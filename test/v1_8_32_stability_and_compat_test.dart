import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dont_forget/models/ai_profile.dart';
import 'package:dont_forget/models/settings.dart';
import 'package:dont_forget/services/ai/llm_error_formatter.dart';
import 'package:dont_forget/services/ai/local_endpoint_prober.dart';
import 'package:dont_forget/services/ai/openai_chat_client.dart';
import 'package:dont_forget/services/ai/priority_router.dart';
import 'package:dont_forget/services/crash_log_sanitizer.dart';
import 'package:dont_forget/services/desktop_shutdown.dart';
import 'package:dont_forget/services/desktop_window_service.dart';
import 'package:dont_forget/services/local_media_store.dart';
import 'package:dont_forget/services/storage_hygiene_service.dart';
import 'package:dont_forget/services/windows_protocol_service.dart';
import 'package:dont_forget/services/windows_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

AiProfile _profile(String id) => AiProfile(
  id: id,
  label: id,
  enabled: true,
  settings: AppSettings.defaults().copyWith(
    baseUrl: 'https://$id.example/v1',
    apiKey: 'fixture-$id',
  ),
);

DioException _httpError(
  int statusCode, {
  Map<String, List<String>>? headers,
}) => DioException(
  requestOptions: RequestOptions(path: '/chat/completions'),
  response: Response(
    requestOptions: RequestOptions(path: '/chat/completions'),
    statusCode: statusCode,
    headers: Headers.fromMap(headers ?? const {}),
    data: 'SERVER_DETAIL',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CrashLogSanitizer and release error boundary', () {
    test('redacts bearer tokens, provider keys, query strings, and user home paths', () {
      const raw =
          r'DioException: Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.secret '
          r'key=sk-abc1234567890xyz gemini=AIzaSyA1234567890abcdef12345 '
          r'pin=967923 url=https://user:pass@api.example.com/v1/chat?api_key=leak '
          r'file=C:\Users\Alice\AppData\Roaming\db /Users/bob/Library/db /home/carol/.config';
      final sanitized = CrashLogSanitizer.sanitizeMessage(raw);
      expect(sanitized, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(sanitized, isNot(contains('sk-abc1234567890xyz')));
      expect(sanitized, isNot(contains('AIzaSyA1234567890abcdef12345')));
      expect(sanitized, isNot(contains('967923')));
      expect(sanitized, isNot(contains('user:pass')));
      expect(sanitized, isNot(contains('leak')));
      expect(sanitized, isNot(contains('Alice')));
      expect(sanitized, isNot(contains('bob')));
      expect(sanitized, isNot(contains('carol')));
      expect(sanitized, contains('Bearer [REDACTED]'));
      expect(sanitized, contains('[REDACTED_KEY]'));
      expect(sanitized, contains('https://api.example.com/v1/chat?[REDACTED]'));
      expect(sanitized, contains('<USER_HOME>'));
    });

    test('bounds stack trace frames and redacts home directories in frames', () {
      final stack = StackTrace.fromString(
        List.generate(
          40,
          (i) => '#$i fn (file:///C:/Users/Alice/app/file_$i.dart:10:1)',
        ).join('\n'),
      );
      final sanitized = CrashLogSanitizer.sanitizeStack(stack)!;
      final lines = sanitized.split('\n');
      expect(lines.length, CrashLogSanitizer.maxStackFrames);
      expect(sanitized, isNot(contains('Alice')));
    });

    test('rate-limits crash log writes within the sliding window', () {
      var now = DateTime(2026, 12, 26, 10, 0, 0);
      final sanitizer = CrashLogSanitizer(
        clock: () => now,
        maxEntriesPerWindow: 3,
        window: const Duration(seconds: 60),
      );
      expect(sanitizer.allowWrite(), isTrue);
      expect(sanitizer.allowWrite(), isTrue);
      expect(sanitizer.allowWrite(), isTrue);
      expect(sanitizer.allowWrite(), isFalse);
      now = now.add(const Duration(seconds: 61));
      expect(sanitizer.allowWrite(), isTrue);
    });

    testWidgets('buildReleaseErrorFallbackWidget renders cleanly in zh/en/ja', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildReleaseErrorFallbackWidget(languageCode: 'zh'),
      );
      expect(find.text('该区域暂时无法显示'), findsOneWidget);

      await tester.pumpWidget(
        buildReleaseErrorFallbackWidget(languageCode: 'en'),
      );
      expect(find.text('This section could not be displayed.'), findsOneWidget);

      await tester.pumpWidget(
        buildReleaseErrorFallbackWidget(languageCode: 'ja'),
      );
      expect(find.text('このセクションを表示できませんでした。'), findsOneWidget);
    });
  });

  group('Windows multi-monitor work areas, session end, and bounded shutdown', () {
    test(
      'WindowsProtocolService parses work areas and DesktopWindowService orders primary first',
      () async {
        const testChannel = MethodChannel('test.dontforget/win_protocol_areas');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (call) async {
              if (call.method == 'getDisplayWorkAreas') {
                expect(
                  (call.arguments as Map)['devicePixelRatio'],
                  closeTo(1.25, 0.001),
                );
                return <Map<String, Object?>>[
                  {
                    'left': -1920.0,
                    'top': 0.0,
                    'width': 1920.0,
                    'height': 1040.0,
                    'isPrimary': false,
                  },
                  {
                    'left': 0.0,
                    'top': 48.0,
                    'width': 1536.0,
                    'height': 816.0,
                    'isPrimary': true,
                  },
                  {'left': double.nan, 'top': 0.0, 'width': 100.0, 'height': 100.0},
                ];
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(testChannel, null),
        );

        final bounds = await DesktopWindowService.getDisplayBounds(
          windowsProtocolChannel: testChannel,
          devicePixelRatio: 1.25,
        );
        expect(bounds, hasLength(2));
        expect(bounds.first, const Rect.fromLTWH(0, 48, 1536, 816));
        expect(bounds.last, const Rect.fromLTWH(-1920, 0, 1920, 1040));
      },
    );

    test(
      'validateAndClamp clamps size to the hosting display and respects top taskbar work area',
      () {
        const bigPrimary = Rect.fromLTWH(0, 48, 2560, 1392);
        const smallSecondary = Rect.fromLTWH(2560, 40, 1366, 728);
        const prefs = WindowPreferences(
          width: 2200,
          height: 1200,
          x: 2600,
          y: 25, // Partially above secondary top taskbar edge (40)
        );
        final validated = DesktopWindowService.validateAndClamp(
          prefs: prefs,
          displayBounds: const [bigPrimary, smallSecondary],
        );
        expect(validated.width, 1366);
        expect(validated.height, 728);
        expect(validated.x, 2600);
        expect(validated.y, 40);
      },
    );

    test('WindowsProtocolService dispatches onSessionEnd distinctly from onUpgradeExit', () async {
      var upgradeCalls = 0;
      var sessionEndCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(WindowsProtocolService.channel, (_) async => null);
      WindowsProtocolService.initialize(
        onUpgradeExit: () async => upgradeCalls++,
        onSessionEnd: () async => sessionEndCalls++,
      );
      addTearDown(() {
        WindowsProtocolService.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(WindowsProtocolService.channel, null);
      });

      const codec = StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            WindowsProtocolService.channel.name,
            codec.encodeMethodCall(const MethodCall('onSessionEnd')),
            (_) {},
          );
      expect(sessionEndCalls, 1);
      expect(upgradeCalls, 0);
    });

    test('shutdownDesktopApp bounds hanging steps and still exits once', () async {
      final errors = <Object>[];
      var exits = 0;
      await shutdownDesktopApp(
        saveState: () => Completer<void>().future,
        closeStorage: () => Completer<void>().future,
        destroyWindow: () async {},
        exitProcess: (_) => exits++,
        onError: (e, _) => errors.add(e),
        stepTimeout: const Duration(milliseconds: 30),
      );
      expect(exits, 1);
      expect(errors.whereType<TimeoutException>().length, 2);
    });
  });

  group('WindowsToast XML control-char and PowerShell path hardening', () {
    test('strips XML 1.0 illegal control characters while preserving valid content', () {
      final script = WindowsToast.script(
        title: '会议\x00\x07\x0B\x1F提醒',
        body: '带着\x01材料',
        completeActionTitle: '完\x0C成',
        completeActionUri: 'dontforget://action/complete?id=1',
      );
      expect(script, contains("CreateTextNode('会议提醒')"));
      expect(script, contains("CreateTextNode('带着材料')"));
      expect(script, contains("SetAttribute('content', '完成')"));
      expect(script, isNot(contains('\x00')));
      expect(script, isNot(contains('\x0B')));
      expect(script, isNot(contains('\x1F')));
    });

    test('resolvePowerShellExecutable prefers SystemRoot absolute path', () {
      final resolved = WindowsToast.resolvePowerShellExecutable(
        environment: {'SystemRoot': r'C:\Windows\'},
        fileExists: (candidate) =>
            candidate ==
            r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe',
      );
      expect(
        resolved,
        r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe',
      );

      final fallback = WindowsToast.resolvePowerShellExecutable(
        environment: const {},
        fileExists: (_) => false,
      );
      expect(fallback, 'powershell');
    });
  });

  group('AI resilience, parallel probing, and OpenAI content-part compatibility', () {
    test('LocalEndpointProber.probeAll executes endpoint probes concurrently', () async {
      var inFlight = 0;
      var peakInFlight = 0;
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter((options) async {
        inFlight++;
        if (inFlight > peakInFlight) peakInFlight = inFlight;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        inFlight--;
        if (options.uri.port == 11434) {
          return ResponseBody.fromString(
            '{"models":[{"name":"qwen2.5:7b"}]}',
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'refused',
        );
      });
      final endpoints = await LocalEndpointProber.probeAll(
        client: dio,
        checkActive: () {},
      );
      expect(peakInFlight, greaterThanOrEqualTo(2));
      expect(endpoints, hasLength(3));
      expect(endpoints.first.isAvailable, isTrue);
      expect(endpoints.first.recommendedModel, 'qwen2.5:7b');
    });

    test('OpenAiChatProtocol.extractChatContent supports structured content part lists', () {
      final payload = {
        'choices': [
          {
            'message': {
              'content': [
                {'type': 'text', 'text': '{"tasks":['},
                {'type': 'output_text', 'text': '{"title":"Ship"}]}'},
              ],
            },
          },
        ],
      };
      expect(
        OpenAiChatProtocol.extractChatContent(payload),
        '{"tasks":[{"title":"Ship"}]}',
      );
    });

    test('PriorityModelRouter retries transient single-profile 503 and classifies 402', () async {
      var attempts = 0;
      final router = PriorityModelRouter(
        maxTransientRetries: 1,
        retryDelay: const Duration(milliseconds: 5),
      );
      final result = await router.execute<String>(
        profiles: [_profile('solo')],
        allowFallback: false,
        request: (p, _) async {
          attempts++;
          if (attempts == 1) throw _httpError(503);
          return 'recovered';
        },
      );
      expect(attempts, 2);
      expect(result.value, 'recovered');

      var billingAttempts = 0;
      await expectLater(
        router.execute<String>(
          profiles: [_profile('solo')],
          allowFallback: false,
          request: (p, _) async {
            billingAttempts++;
            throw _httpError(402);
          },
        ),
        throwsA(
          isA<AiRouteFailure>().having(
            (e) => e.failures['solo'],
            'kind',
            AiFailureKind.quotaExceeded,
          ),
        ),
      );
      expect(billingAttempts, 1);
    });

    test('LlmErrorFormatter surfaces specific single-root-cause AiRouteFailure messages', () {
      expect(
        LlmErrorFormatter.format(
          AiRouteFailure(const {'a': AiFailureKind.authentication}),
          'zh',
        ),
        contains('密钥'),
      );
      expect(
        LlmErrorFormatter.format(
          AiRouteFailure(const {'a': AiFailureKind.quotaExceeded}),
          'en',
        ),
        contains('balance'),
      );
      expect(
        LlmErrorFormatter.format(
          AiRouteFailure(const {'a': AiFailureKind.rateLimited}),
          'ja',
        ),
        contains('混雑'),
      );
      expect(
        LlmErrorFormatter.format(
          AiRouteFailure(const {
            'a': AiFailureKind.authentication,
            'b': AiFailureKind.timeout,
          }),
          'en',
        ),
        contains('Enabled AI models'),
      );
    });
  });

  group('Cross-platform media filename safety and temp-file storage hygiene', () {
    test('LocalMediaStore sanitizes Windows-illegal chars and reserved names', () async {
      expect(
        LocalMediaStore.sanitizeFileName('Meeting 10:30?.pdf'),
        'Meeting 10_30_.pdf',
      );
      expect(LocalMediaStore.sanitizeFileName('CON.png'), '_CON.png');
      expect(LocalMediaStore.sanitizeFileName('nul'), '_nul');
      expect(LocalMediaStore.sanitizeFileName('notes... '), 'notes');
      expect(
        LocalMediaStore.sanitizeFileName('.DONTFORGET-MATERIAL.JSON'),
        '.DONTFORGET-MATERIAL.JSON',
      );

      final tmp = await Directory.systemTemp.createTemp('v1832-media-');
      addTearDown(() => tmp.delete(recursive: true));
      final store = LocalMediaStore(documentsDirectory: () async => tmp);
      final saved = await store.importBytes(
        const [1, 2, 3],
        fileName: 'Agenda 10:30?.txt',
      );
      expect(p.basename(saved), 'Agenda 10_30_.txt');
      expect(await File(saved).readAsBytes(), const [1, 2, 3]);
      await expectLater(
        store.importBytes(const [1], fileName: '../escape.txt'),
        throwsFormatException,
      );
    });

    test('StorageHygieneService sweeps expired write-probe and device tmp files safely', () async {
      final dbDir = await Directory.systemTemp.createTemp('v1832-hygiene-');
      addTearDown(() => dbDir.delete(recursive: true));
      final oldProbe = await File(
        p.join(dbDir.path, '.dontforget-write-probe-12345.tmp'),
      ).writeAsString('ok');
      final oldPrefTmp = await File(
        p.join(
          dbDir.path,
          'device-window-preferences.json.12345678-1234-1234-1234-1234567890ab.tmp',
        ),
      ).writeAsString('{}');
      final liveDb = await File(
        p.join(dbDir.path, 'dont_forget_v3.db'),
      ).writeAsString('db');
      final livePrefs = await File(
        p.join(dbDir.path, 'device-window-preferences.json'),
      ).writeAsString('{}');

      final futureClock = DateTime.now().add(const Duration(hours: 48));
      final report = await StorageHygieneService(clock: () => futureClock)
          .sweep(databaseDirectory: dbDir);

      expect(report.removedFiles, 2);
      expect(await oldProbe.exists(), isFalse);
      expect(await oldPrefTmp.exists(), isFalse);
      expect(await liveDb.exists(), isTrue);
      expect(await livePrefs.exists(), isTrue);
    });
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}
