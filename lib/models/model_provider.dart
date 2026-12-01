import '../l10n/app_localizations.dart';

class ModelProvider {
  const ModelProvider(
    this.name,
    this.defaultBaseUrl,
    this.defaultModel, {
    this.l10nNameKey,
  });

  static const deepSeek = ModelProvider(
    'DeepSeek',
    'https://api.deepseek.com',
    'deepseek-flash',
    l10nNameKey: 'presetDeepSeek',
  );

  static const gemini = ModelProvider(
    'Gemini',
    'https://generativelanguage.googleapis.com/v1beta/openai',
    'gemini-3.6-flash',
    l10nNameKey: 'presetGemini',
  );

  final String name;
  final String defaultBaseUrl;
  final String defaultModel;
  final String? l10nNameKey;

  String localizedName(AppLocalizations l10n) =>
      l10nNameKey == null ? name : l10n.get(l10nNameKey!);
}
