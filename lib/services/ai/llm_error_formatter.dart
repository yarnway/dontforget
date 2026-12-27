import 'package:dio/dio.dart';

import 'priority_router.dart';

class AudioTranscriptionUnsupportedException implements Exception {
  final String message;
  AudioTranscriptionUnsupportedException([this.message = '模型服务商未提供语音转文字接口']);
  @override
  String toString() => message;
}

/// Formats model transport, quota, authentication, and parsing errors into
/// user-facing localized copy (`zh` / `en` / `ja`).
abstract final class LlmErrorFormatter {
  static String format(dynamic error, String language) {
    String pick(String zh, String en, String ja) => switch (language) {
      'en' => en,
      'ja' => ja,
      _ => zh,
    };
    if (error is AiRouteFailure) {
      final kinds = error.failures.values.toSet();
      if (kinds.length == 1) {
        return switch (kinds.single) {
          AiFailureKind.authentication => pick(
            'AI 服务尚未授权，请检查设置中的密钥。',
            'AI authentication failed. Check the API key in Settings.',
            'AI認証に失敗しました。設定のAPIキーを確認してください。',
          ),
          AiFailureKind.quotaExceeded => pick(
            'AI 服务余额不足，请检查服务商账户。',
            'Insufficient AI account balance or quota. Check your provider billing.',
            'AIサービスの残高またはクォータが不足しています。アカウントを確認してください。',
          ),
          AiFailureKind.rateLimited => pick(
            'AI 服务繁忙，请稍后重试。',
            'AI service rate limit reached. Please retry shortly.',
            'AIサービスが混雑しています。しばらくして再試行してください。',
          ),
          AiFailureKind.timeout => pick(
            'AI 响应较慢，请稍后重试。',
            'AI response timed out. Please retry shortly.',
            'AIの応答がタイムアウトしました。しばらくして再試行してください。',
          ),
          AiFailureKind.configuration => pick(
            'AI 配置暂不可用，请检查模型设置。',
            'Invalid AI request configuration. Check model settings.',
            'AI設定が無効です。モデル設定を確認してください。',
          ),
          AiFailureKind.invalidResponse => pick(
            '暂未识别出有效任务，可在详情中手动完善。',
            'Could not parse a structured task. You can refine it in task details.',
            '有効なタスクを認識できませんでした。詳細画面から手動で編集できます。',
          ),
          AiFailureKind.unavailable => pick(
            '已启用的模型暂未完成任务提取，请检查模型配置或稍后重试。',
            'Enabled AI models could not complete extraction. Check model settings or retry later.',
            '有効なAIモデルで抽出を完了できませんでした。設定を確認するか後で再試行してください。',
          ),
        };
      }
      return pick(
        '已启用的模型暂未完成任务提取，请检查模型配置或稍后重试。',
        'Enabled AI models could not complete extraction. Check model settings or retry later.',
        '有効なAIモデルで抽出を完了できませんでした。設定を確認するか後で再試行してください。',
      );
    }
    if (error is DioException) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return pick(
          'AI 响应较慢，请稍后重试。',
          'AI response timed out. Please retry shortly.',
          'AIの応答がタイムアウトしました。しばらくして再試行してください。',
        );
      }
      if (error.type == DioExceptionType.connectionError) {
        return pick(
          '暂时无法连接 AI 服务，请检查网络。',
          'Could not connect to AI service. Check your network.',
          'AIサービスに接続できません。ネットワークを確認してください。',
        );
      }
      final code = error.response?.statusCode;
      if (code == 401 || code == 403) {
        return pick(
          'AI 服务尚未授权，请检查设置中的密钥。',
          'AI authentication failed. Check the API key in Settings.',
          'AI認証に失敗しました。設定のAPIキーを確認してください。',
        );
      }
      if (code == 402) {
        return pick(
          'AI 服务余额不足，请检查服务商账户。',
          'Insufficient AI account balance or quota. Check your provider billing.',
          'AIサービスの残高またはクォータが不足しています。アカウントを確認してください。',
        );
      }
      if (code == 429) {
        return pick(
          'AI 服务繁忙，请稍后重试。',
          'AI service rate limit reached. Please retry shortly.',
          'AIサービスが混雑しています。しばらくして再試行してください。',
        );
      }
      final data = error.response?.data;
      final detail = data is Map ? data['error'] : null;
      final message = detail is Map ? detail['message'] : null;
      final errorCode = detail is Map ? detail['code'] : null;
      final lowerMessage = message is String ? message.toLowerCase() : null;
      final modelError =
          errorCode == 'model_not_found' ||
          (lowerMessage != null &&
              lowerMessage.contains('model') &&
              (lowerMessage.contains('support') ||
                  lowerMessage.contains('not found')));
      if (code == 404 || modelError) {
        return pick(
          '当前模型不可用，请检查设置中的模型和服务地址。',
          'Selected model is unavailable. Check the model name and endpoint URL.',
          '現在のモデルは利用できません。設定のモデル名とURLを確認してください。',
        );
      }
      if (code == 400 || code == 422) {
        return pick(
          'AI 配置暂不可用，请检查模型设置。',
          'Invalid AI request configuration. Check model settings.',
          'AI設定が無効です。モデル設定を確認してください。',
        );
      }
      return pick(
        'AI 服务暂不可用，请稍后重试。',
        'AI service is temporarily unavailable. Please retry later.',
        'AIサービスは一時的に利用できません。後で再試行してください。',
      );
    }
    if (error is AudioTranscriptionUnsupportedException) {
      return pick(
        '当前服务不支持语音转文字，原声录音仍可使用。',
        'Current service does not support speech-to-text. Original audio was kept.',
        '現在のサービスは音声の文字起こしに対応していません。元の録音は利用可能です。',
      );
    }
    if (error is FormatException) {
      return pick(
        '暂未识别出有效任务，可在详情中手动完善。',
        'Could not parse a structured task. You can refine it in task details.',
        '有効なタスクを認識できませんでした。詳細画面から手動で編集できます。',
      );
    }
    return pick(
      '暂未完成智能解析，可检查 AI 设置后重试。',
      'Smart parsing did not complete. Check AI settings and retry.',
      'AI解析を完了できませんでした。AI設定を確認して再試行してください。',
    );
  }
}
