import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smarthome/ui/dark_status_bar.dart';
import 'package:smarthome/ui/theme.dart';

Widget _app(Brightness b) => MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(top: 24)),
      child: MaterialApp(
        theme: buildTheme(b),
        builder: (context, child) => DarkStatusBar(child: child!),
        home: Scaffold(appBar: AppBar(title: const Text('Home'))),
      ),
    );

Finder _band() => find.byWidgetPredicate(
    (w) => w is ColoredBox && w.color == AppColors.night);

void main() {
  testWidgets('light theme paints a dark band with white icons',
      (tester) async {
    await tester.pumpWidget(_app(Brightness.light));
    expect(_band(), findsOneWidget);
    expect(tester.getSize(_band()).height, 24);
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.ancestor(
            of: _band(),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>)));
    expect(region.value.statusBarIconBrightness, Brightness.light);
  });

  testWidgets('dark theme is unchanged', (tester) async {
    await tester.pumpWidget(_app(Brightness.dark));
    expect(_band(), findsNothing);
  });
}
