import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smarthome/core/home_repository.dart';
import 'package:smarthome/core/visibility_settings.dart';
import 'package:smarthome/screens/configuration_screen.dart';
import 'package:smarthome/ui/theme.dart';

class _FakeRepo extends HomeRepository {
  final sent = <String>[];

  @override
  Stream<List<Home>> watchHomes() => Stream.value(HomeRepository.parseHomes([
        {
          'name': 'Villa',
          'floors': [
            {
              'name': 'Ground floor',
              'lamps': [
                for (var i = 1; i <= 6; i++) {'name': 'Lamp $i', 'state': 0},
              ],
              'rooms': [
                {'name': 'Kitchen', 'type': 'kitchen', 'lamps': [{'position': 1}, {'position': 2}]},
                {'name': 'Hall', 'type': 'hall', 'lamps': [{'position': 3}]},
              ],
            },
          ],
        },
      ]));

  @override
  Future<void> setRoomLamps(int h, Floor floor, Room room, List<int> positions) async =>
      sent.add('${room.name} $positions');

  @override
  Future<void> addFloorLamps(int h, int f, int count) async => sent.add('add $count');
}

Future<_FakeRepo> _pump(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  await VisibilitySettings.instance.load('test-config');
  t.view.physicalSize = const Size(400 * 3, 900 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final repo = _FakeRepo();
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: ConfigurationScreen(repo: repo, uid: 'u')),
  ));
  await t.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('floor lamps list shows rooms and adds many lamps', (t) async {
    final repo = await _pump(t);
    expect(find.text('Lamps of this floor'), findsOneWidget);
    expect(find.text('6 lamps · 3 in no room'), findsOneWidget);
    await t.tap(find.text('Lamps of this floor'));
    await t.pumpAndSettle();
    expect(find.text('In Kitchen'), findsNWidgets(2));
    expect(find.text('Free, in no room'), findsNWidgets(3));
    await t.tap(find.text('Add lamps'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '26');
    await t.pump();
    expect(find.textContaining('numbers 7 to 32'), findsOneWidget);
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    expect(repo.sent, ['add 26']);
  });

  testWidgets('room lamps are chosen from the floor list, after creation', (t) async {
    final repo = await _pump(t);
    await t.tap(find.text('Kitchen'));
    await t.pumpAndSettle();
    expect(find.text('Choose lamps (3 free)'), findsOneWidget);
    await t.tap(find.text('Choose lamps (3 free)'));
    await t.pumpAndSettle();
    // Untick lamp 2, tick lamp 3 (taken from the hall) and lamp 5.
    await t.tap(find.widgetWithText(CheckboxListTile, 'Lamp 2'));
    await t.tap(find.widgetWithText(CheckboxListTile, 'Lamp 3'));
    await t.tap(find.widgetWithText(CheckboxListTile, 'Lamp 5'));
    await t.pump();
    expect(find.text('Will move here from Hall'), findsOneWidget);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(repo.sent, ['Kitchen [1, 3, 5]']);
  });
}
