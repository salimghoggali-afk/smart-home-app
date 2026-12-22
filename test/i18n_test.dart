import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smarthome/core/display_settings.dart';
import 'package:smarthome/core/i18n.dart';
import 'package:smarthome/screens/settings_screen.dart';

void main() {
  test('tr fills values and falls back to English', () {
    AppLanguage.code = 'fr';
    expect(tr('Lamp {a}', {'a': 3}), 'Lampe 3');
    expect(tr('Not in the list'), 'Not in the list');
    AppLanguage.code = 'en';
    expect(tr('Lamp {a}', {'a': 3}), 'Lamp 3');
  });

  testWidgets('Display page switches to French', (t) async {
    SharedPreferences.setMockInitialValues({});
    await DisplaySettings.instance.setLanguage('en');
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: DisplayScreen())));
    expect(find.text('THEME'), findsOneWidget);
    await t.tap(find.text('Français'));
    await t.pumpAndSettle();
    expect(find.text('THÈME'), findsOneWidget);
    expect(find.text('Auto suit le réglage du téléphone.'), findsOneWidget);
    await DisplaySettings.instance.setLanguage('en');
  });
}
