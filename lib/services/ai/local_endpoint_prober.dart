import 'package:dio/dio.dart';

import 'openai_chat_client.dart';

class LocalInferenceEndpoint {
  final String name; // 'Ollama' | 'vLLM / sglang' | 'llama.cpp'
  final String url;
  final int port;

  /// A compatible model-list endpoint responded; this is not a chat test.
  final bool isAvailable;
  final String? recommendedModel;
  final int? latencyMs;

  bool get hasListedModel =>
      isAvailable && (recommendedModel?.trim().isNotEmpty ?? false);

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
    ),
    (
      name: 'vLLM / sglang',
      url: 'http://127.0.0.1:8000/v1',
      probeUrl: 'http://127.0.0.1:8000/v1/models',
      port: 8000,
      listKey: 'data',
      modelKey: 'id',
    ),
    (
      name: 'llama.cpp',
      url: 'http://127.0.0.1:8080/v1',
      probeUrl: 'http://127.0.0.1:8080/v1/models',
      port: 8080,
      listKey: 'data',
      modelKey: 'id',
    ),
  ];

  static Future<List<LocalInferenceEndpoint>> probeAll({
    required Dio client,
    required void Function() checkActive,
    CancelToken? cancelToken,
  }) async {
    checkActive();
    final results = await Future.wait<LocalInferenceEndpoint>([
      for (final spec in _specs)
        _probeOne(client, spec, checkActive, cancelToken: cancelToken),
    ]);
    checkActive();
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
      for (final model in models) {
        if (model is! Map) continue;
        final candidate = OpenAiChatProtocol.optionalString(
          model[spec.modelKey],
        )?.trim();
        if (candidate == null || candidate.isEmpty) continue;
        modelName = candidate;
        break;
      }
      return LocalInferenceEndpoint(
        name: spec.name,
        url: spec.url,
        port: spec.port,
        isAvailable: true,
        recommendedModel: modelName,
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
