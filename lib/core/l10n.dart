/// UI languages offered in the settings. English is the main language.
enum AppLanguage {
  en('English'),
  de('Deutsch');

  const AppLanguage(this.label);

  /// The language's own name, shown in the language picker.
  final String label;
}

/// Holds the active UI language. [SettingsController] applies every change.
class L10n {
  L10n._();

  static AppLanguage language = AppLanguage.en;

  /// True while the interface shows German text.
  static bool get isGerman => language == AppLanguage.de;
}

/// Returns [en] in English and [de] in German.
String tr(String en, String de) => L10n.isGerman ? de : en;
