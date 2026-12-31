import 'package:dio/dio.dart';

/// Shared OpenAI-compatible HTTP URL, header, and response parsing utilities
/// reused across [LLMService], [MultiAgentService], and [StudyPlanService].
abstract final class OpenAiChatProtocol {
  static final _trailingSlashes = RegExp(r'/+$');
  static final _jsonBlockRegex = RegExp(
    r'```(?:json)?\s*([\s\S]*?)\s*```',
    caseSensitive: false,
  );
  static final _thinkBlockRegex = RegExp(
    r'<think>[\s\S]*?</think>',
    caseSensitive: false,
  );

  static String normalizeBaseUrl(String baseUrl) =>
      baseUrl.trim().replaceFirst(_trailingSlashes, '');

  static String chatCompletionsUrl(String baseUrl) =>
      '${normalizeBaseUrl(baseUrl)}/chat/completions';

  static String audioTranscriptionsUrl(String baseUrl) =>
      '${normalizeBaseUrl(baseUrl)}/audio/transcriptions';

  static Options jsonPostOptions(String apiKey) => Options(
    followRedirects: false,
    headers: {
      'Authorization': 'Bearer $apiKey',
      'Content-Type': 'application/json',
    },
  );

  static String? optionalString(dynamic value) => value is String ? value : null;

  /// Safely extracts chat message text from an OpenAI-compatible response,
  /// throwing [FormatException] instead of TypeError/RangeError on malformed
  /// HTTP 200 bodies (captive portals, empty choices, non-map payloads).
  static String extractChatContent(
    dynamic data, {
    bool allowReasoning = false,
  }) {
    if (data is! Map) {
      throw const FormatException('Invalid chat completion response');
    }
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const FormatException('Missing choices in chat completion');
    }
    final first = choices[0];
    if (first is! Map) {
      throw const FormatException('Invalid choice entry in chat completion');
    }
    final message = first['message'];
    if (message is! Map) {
      throw const FormatException('Missing message in chat completion');
    }
    final rawContent = message['content'];
    var content = _extractContentText(rawContent).trim();
    if (content.isEmpty && allowReasoning) {
      final reasoning = message['reasoning_content'];
      if (reasoning is String) {
        content = reasoning.trim();
      }
    }
    return content;
  }

  static String _extractContentText(dynamic rawContent) {
    if (rawContent is String) return rawContent;
    if (rawContent is List) {
      final buffer = StringBuffer();
      for (final part in rawContent) {
        if (part is String) {
          buffer.write(part);
        } else if (part is Map) {
          final type = part['type'];
          final text = part['text'];
          if (text is String && (type == null || type == 'text' || type == 'output_text')) {
            buffer.write(text);
          }
        }
      }
      return buffer.toString();
    }
    return '';
  }

  /// Non-throwing chat content extractor for tolerant multi-agent steps.
  static String tryExtractChatContent(dynamic data) {
    try {
      return extractChatContent(data, allowReasoning: true);
    } on FormatException {
      return '';
    }
  }

  static String extractJsonPayload(String content) {
    final jsonStr = content.replaceAll(_thinkBlockRegex, '').trim();
    final match = _jsonBlockRegex.firstMatch(jsonStr);
    if (match != null) {
      return match.group(1)!.trim();
    }
    final startIdx = jsonStr.indexOf('{');
    final endIdx = jsonStr.lastIndexOf('}');
    if (startIdx != -1 && endIdx != -1 && endIdx > startIdx) {
      return jsonStr.substring(startIdx, endIdx + 1);
    }
    return jsonStr;
  }
}
