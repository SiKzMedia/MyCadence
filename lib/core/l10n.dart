import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'l10n_catalog.dart';

/// UI languages offered in the settings. English is the main language.
enum AppLanguage {
  en('English'),
  de('Deutsch'),
  cs('Čeština'),
  es('Español'),
  it('Italiano'),
  fr('Français');

  const AppLanguage(this.label);

  /// The language's own name, shown in the language picker.
  final String label;

  /// Finds the language for a locale code such as `de`, `de_AT` or `fr-CA`.
  /// Returns null when MyCadence does not offer the language.
  static AppLanguage? forLocale(String? locale) {
    if (locale == null) return null;
    final code = locale.trim().toLowerCase().split(RegExp('[-_]')).first;
    for (final language in AppLanguage.values) {
      if (language.name == code) return language;
    }
    return null;
  }
}

/// Holds the active UI language. [SettingsController] applies every change.
class L10n {
  L10n._();

  static AppLanguage language = AppLanguage.en;

  /// True while the interface shows German text.
  static bool get isGerman => language == AppLanguage.de;

  /// The language of the device, used when the user has not picked one.
  ///
  /// Looks through the preferred system languages in order and returns the
  /// first one MyCadence offers. English is the fallback. [locales] overrides
  /// the platform list for tests.
  static AppLanguage systemLanguage({List<Locale>? locales}) {
    final candidates = locales ?? _platformLocales();
    for (final locale in candidates) {
      final match = AppLanguage.forLocale(locale.languageCode);
      if (match != null) return match;
    }
    return AppLanguage.en;
  }

  static List<Locale> _platformLocales() {
    try {
      // The binding keeps the platform dispatcher, which widget tests can
      // replace with their own locales.
      final dispatcher = WidgetsBinding.instance.platformDispatcher;
      final locales = dispatcher.locales;
      if (locales.isNotEmpty) return locales;
      return <Locale>[dispatcher.locale];
    } catch (_) {
      return const <Locale>[];
    }
  }
}

/// Returns the text for the active language: [en] in English, [de] in German
/// and the matching catalog entry for the other languages.
String _text(String en, String de) {
  switch (L10n.language) {
    case AppLanguage.en:
      return en;
    case AppLanguage.de:
      return de;
    case AppLanguage.cs:
    case AppLanguage.es:
    case AppLanguage.it:
    case AppLanguage.fr:
      return kTextTranslations[L10n.language.name]?[en] ?? en;
  }
}

/// Returns [en] in English and [de] in German. Czech, Spanish, Italian and
/// French come from the translation catalog, keyed by the English text.
String tr(String en, String de) => _text(en, de);

final RegExp _placeholder = RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\}');

/// Replaces every `{name}` placeholder in [template] with the value from
/// [values]. Placeholders without a value stay unchanged.
String fillTemplate(String template, Map<String, Object?> values) {
  return template.replaceAllMapped(_placeholder, (match) {
    final name = match.group(1)!;
    return values.containsKey(name) ? '${values[name]}' : match.group(0)!;
  });
}

/// Translates a text with `{name}` placeholders and fills them from [values].
String trf(String en, String de, Map<String, Object?> values) {
  return fillTemplate(_text(en, de), values);
}

/// Translates a text that depends on [count] and fills its placeholders.
///
/// [enOne] and [deOne] are used for exactly one item, [enMany] and [deMany]
/// for every other count. The other languages use the catalog entry stored
/// under `'$enOne|$enMany'` and their own plural rules. English is the fallback
/// when a catalog entry is missing.
String trPlural(
  int count,
  String enOne,
  String enMany,
  String deOne,
  String deMany, [
  Map<String, Object?> values = const <String, Object?>{},
]) {
  final language = L10n.language;
  final String template;
  if (language == AppLanguage.en) {
    template = count == 1 ? enOne : enMany;
  } else if (language == AppLanguage.de) {
    template = count == 1 ? deOne : deMany;
  } else {
    final forms = kPluralForms[language.name]?['$enOne|$enMany'];
    if (forms != null) {
      template = forms.forCount(count);
    } else {
      template = count == 1 ? enOne : enMany;
    }
  }
  return fillTemplate(template, values);
}
