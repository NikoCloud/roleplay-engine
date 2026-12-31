import 'dart:ui';

/// The languages to translate into, by code, as the model is told them.
const languages = {
  'ar': 'Arabic',
  'zh': 'Chinese',
  'cs': 'Czech',
  'nl': 'Dutch',
  'en': 'English',
  'fi': 'Finnish',
  'fr': 'French',
  'de': 'German',
  'el': 'Greek',
  'hi': 'Hindi',
  'id': 'Indonesian',
  'it': 'Italian',
  'ja': 'Japanese',
  'ko': 'Korean',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ro': 'Romanian',
  'ru': 'Russian',
  'es': 'Spanish',
  'sv': 'Swedish',
  'th': 'Thai',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'vi': 'Vietnamese',
};

/// This device's own language.
String get deviceLanguage =>
    languages[PlatformDispatcher.instance.locale.languageCode] ?? 'English';
