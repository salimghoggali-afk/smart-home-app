import 'strings_fr.dart';

/// The app's languages. English is written in the code; French comes from
/// [frStrings], looked up by the English text.
class AppLanguage {
  AppLanguage._();

  static const supported = ['en', 'fr'];

  /// The language in use now ('en' or 'fr'), set by DisplaySettings.
  static String code = 'en';
}

/// Translates an English text of the app into the language in use.
/// Values in [args] replace their `{name}` in the text.
String tr(String en, [Map<String, Object?> args = const {}]) {
  var s = AppLanguage.code == 'fr' ? (frStrings[en] ?? en) : en;
  args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}
