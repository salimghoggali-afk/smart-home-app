import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/display_settings.dart';
import 'core/i18n.dart';
import 'core/link_service.dart';
import 'screens/splash_screen.dart';
import 'ui/dark_status_bar.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );
  await DisplaySettings.instance.load();
  runApp(MyHomeApp(linkService: LinkService()));
}

class MyHomeApp extends StatelessWidget {
  const MyHomeApp({super.key, required this.linkService});

  final LinkService linkService;

  @override
  Widget build(BuildContext context) {
    final display = DisplaySettings.instance;
    return ListenableBuilder(
      listenable: display,
      builder: (context, _) => MaterialApp(
        title: 'My Home',
        debugShowCheckedModeBanner: false,
        locale: Locale(display.language),
        supportedLocales: [for (final l in AppLanguage.supported) Locale(l)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: display.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(display.textScale)),
          child: _LanguageRebuild(
            language: display.language,
            child: DarkStatusBar(child: child!),
          ),
        ),
        home: SplashScreen(linkService: linkService),
      ),
    );
  }
}

/// Texts come from [tr], which no widget listens to, so when the language
/// changes every screen already open is rebuilt once.
class _LanguageRebuild extends StatefulWidget {
  const _LanguageRebuild({required this.language, required this.child});
  final String language;
  final Widget child;

  @override
  State<_LanguageRebuild> createState() => _LanguageRebuildState();
}

class _LanguageRebuildState extends State<_LanguageRebuild> {
  @override
  void didUpdateWidget(_LanguageRebuild old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) {
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
