import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/services/ai/local_endpoint_prober.dart';
import 'package:dont_forget/services/llm_service.dart';
import 'package:dont_forget/ui/widgets/settings/local_engine_probe_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InventoryAdapter implements HttpClientAdapter {
  _InventoryAdapter(this.responses);
  final Map<int, Object> responses;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = responses[options.uri.port];
    if (response == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'refused',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _client(Map<int, Object> responses) =>
    Dio()..httpClientAdapter = _InventoryAdapter(responses);

Future<List<LocalInferenceEndpoint>> _probe(Map<int, Object> responses) async {
  final client = _client(responses);
  try {
    return await LocalEndpointProber.probeAll(
      client: client,
      checkActive: () {},
    );
  } finally {
    client.close(force: true);
  }
}

class _StubProbe extends LLMService {
  _StubProbe(this.results);
  final List<LocalInferenceEndpoint> results;

  @override
  Future<List<LocalInferenceEndpoint>> probeLocalInferenceEndpoints() async =>
      results;
}

void main() {
  test('empty inventories are reachable but do not invent model IDs', () async {
    final endpoints = await _probe({
      11434: {'models': []},
      8000: {'data': []},
      8080: {'data': []},
    });
    expect(endpoints, hasLength(3));
    for (final endpoint in endpoints) {
      expect(endpoint.isAvailable, isTrue);
      expect(endpoint.recommendedModel, isNull);
      expect(endpoint.latencyMs, isNotNull);
    }
  });

  test('skip invalid IDs and select the first usable listed model', () async {
    final endpoints = await _probe({
      11434: {
        'models': [
          {'name': 42},
          {'name': ' '},
          {'name': 'qwen2.5:7b'},
          {'name': 'second'},
        ],
      },
      8000: {
        'data': [
          null,
          {'id': '  '},
          {'id': 'test-chat'},
        ],
      },
    });
    expect(endpoints[0].recommendedModel, 'qwen2.5:7b');
    expect(endpoints[1].recommendedModel, 'test-chat');
    expect(endpoints[2].isAvailable, isFalse);
    expect(endpoints[2].recommendedModel, isNull);
  });

  test('malformed model inventory is not reported as available', () async {
    final endpoints = await _probe({
      11434: {'models': {}},
      8000: {
        'data': [
          null,
          {'id': 42},
          {'id': ' '},
        ],
      },
    });
    expect(endpoints[0].isAvailable, isFalse);
    expect(endpoints[1].isAvailable, isTrue);
    expect(endpoints[1].recommendedModel, isNull);
    expect(endpoints[2].isAvailable, isFalse);
  });

  testWidgets('only a listed model can be applied from probe results', (
    tester,
  ) async {
    final probe = _StubProbe([
      LocalInferenceEndpoint(
        name: 'Ollama',
        url: 'http://127.0.0.1:11434/v1',
        port: 11434,
        isAvailable: true,
        latencyMs: 2,
      ),
      LocalInferenceEndpoint(
        name: 'vLLM / sglang',
        url: 'http://127.0.0.1:8000/v1',
        port: 8000,
        isAvailable: true,
        recommendedModel: 'test-chat',
        latencyMs: 4,
      ),
      LocalInferenceEndpoint(
        name: 'llama.cpp',
        url: 'http://127.0.0.1:8080/v1',
        port: 8080,
        isAvailable: false,
      ),
    ]);
    addTearDown(probe.dispose);
    LocalInferenceEndpoint? applied;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [llmServiceProvider.overrideWithValue(probe)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('en')],
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: LocalEngineProbeSection(
              onApply: (endpoint) => applied = endpoint,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations(const Locale('en'));
    await tester.tap(find.text(strings.get('probeNow')));
    await tester.pumpAndSettle();
    expect(find.textContaining('null'), findsNothing);
    expect(find.textContaining('Reachable, no model listed'), findsOneWidget);
    expect(find.text(strings.get('portNotListening')), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(applied, isNull);
    final apply = find.text(strings.get('applyToSettings'));
    expect(apply, findsOneWidget);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(applied?.recommendedModel, 'test-chat');
    expect(applied?.port, 8000);
    await tester.pumpWidget(const SizedBox());
  });
}
