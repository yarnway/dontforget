import 'package:dio/dio.dart';

import 'openai_chat_client.dart';

class LocalInferenceEndpoint {
  final String name; // 'Ollama' | 'vLLM / sglang' | 'llama.cpp'
  final String url;
  final int port;
  final bool isAvailable;
  final String? recommendedModel;
  final int? latencyMs;

  LocalInferenceEndpoint({
    required this.name,
    required this.url,
    required this.port,
    required this.isAvailable,
    this.recommendedModel,
    this.latencyMs,
  });
}

typedef _EndpointSpec = ({
  String name,
  String url,
  String probeUrl,
  int port,
  String listKey,
  String modelKey,
  String fallbackModel,
});

/// Parallel local Edge AI endpoint prober (Ollama, vLLM/sglang, llama.cpp).
abstract final class LocalEndpointProber {
  static const List<_EndpointSpec> _specs = [
    (
      name: 'Ollama',
      url: 'http://127.0.0.1:11434/v1',
      probeUrl: 'http://127.0.0.1:11434/api/tags',
      port: 11434,
      listKey: 'models',
      modelKey: 'name',
      fallbackModel: 'qwen2.5:latest',
    ),
    (
      name: 'vLLM / sglang',
      url: 'http://127.0.0.1:8000/v1',
      probeUrl: 'http://127.0.0.1:8000/v1/models',
      port: 8000,
      listKey: 'data',
      modelKey: 'id',
      fallbackModel: 'default-model',
    ),
    (
      name: 'llama.cpp',
      url: 'http://127.0.0.1:8080/v1',
      probeUrl: 'http://127.0.0.1:8080/v1/models',
      port: 8080,
      listKey: 'data',
      modelKey: 'id',
      fallbackModel: 'llama-3.2-1b',
    ),
  ];

  static Future<List<LocalInferenceEndpoint>> probeAll({
    required Dio client,
    required void Function() checkActive,
    CancelToken? cancelToken,
  }) async {
    checkActive();
    final results = <LocalInferenceEndpoint>[];
    for (final spec in _specs) {
      checkActive();
      results.add(
        await _probeOne(
          client,
          spec,
          checkActive,
          cancelToken: cancelToken,
        ),
      );
    }
    return results;
  }

  static Future<LocalInferenceEndpoint> _probeOne(
    Dio client,
    _EndpointSpec spec,
    void Function() checkActive, {
    CancelToken? cancelToken,
  }) async {
    try {
      final sw = Stopwatch()..start();
      checkActive();
      final res = await client.get<dynamic>(
        spec.probeUrl,
        cancelToken: cancelToken,
      );
      checkActive();
      sw.stop();
      final data = res.data;
      if (data is! Map || data[spec.listKey] is! List) {
        throw const FormatException('Unexpected local inference probe payload');
      }
      final models = data[spec.listKey] as List;
      String? modelName;
      if (models.isNotEmpty && models[0] is Map) {
        modelName = OpenAiChatProtocol.optionalString(
          (models[0] as Map)[spec.modelKey],
        );
      }
      return LocalInferenceEndpoint(
        name: spec.name,
        url: spec.url,
        port: spec.port,
        isAvailable: true,
        recommendedModel: modelName ?? spec.fallbackModel,
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (_) {
      checkActive();
      return LocalInferenceEndpoint(
        name: spec.name,
        url: spec.url,
        port: spec.port,
        isAvailable: false,
      );
    }
  }
}
