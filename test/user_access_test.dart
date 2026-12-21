import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smarthome/core/firebase_link_config.dart';
import 'package:smarthome/core/home_repository.dart';
import 'package:smarthome/core/user_access.dart';
import 'package:smarthome/core/visibility_settings.dart';
import 'package:smarthome/screens/share_qr_sheet.dart';

const _key = 'AIzaSyA1234567890abcdefghijklmnopqrstuv';

Home _home() => HomeRepository.parseHome(0, {
      'name': 'Villa',
      'floors': [
        {
          'name': 'Ground',
          'lamps': [
            {'name': 'L1', 'state': 0},
            {'name': 'L2', 'state': 0},
            {'name': 'L3', 'state': 0},
          ],
          'rooms': [
            {'name': 'Living', 'type': 'living room', 'lamps': [{'position': 1}]},
            {'name': 'Kitchen', 'type': 'kitchen', 'lamps': [{'position': 2}]},
          ],
        },
        {
          'name': 'First',
          'lamps': [
            {'name': 'L1', 'state': 0},
          ],
          'rooms': [
            {'name': 'Son', 'type': 'bedroom', 'lamps': [{'position': 1}]},
          ],
        },
      ],
    });

void main() {
  test('whole home grant shows everything', () {
    final g = HomeGrant.parse({'all': true});
    expect(g.all, isTrue);
    expect(g.apply(_home()).roomCount, 3);
    expect(g.toJson(), {'all': true});
  });

  test('a whole floor and single rooms', () {
    final g = HomeGrant.parse({
      'floors': {'1': true},
      'rooms': {'0': {'1': true}},
    });
    final h = g.apply(_home());
    expect(h.floors.map((f) => f.name), ['Ground', 'First']);
    final ground = h.floors.first;
    expect(ground.rooms.map((r) => r.name), ['Kitchen']);
    expect(ground.lamps.map((l) => l.position), [2]);
    // Only part of the ground floor: locks and simulator hidden there.
    expect(ground.partlyShown, isTrue);
    expect(h.floors.last.partlyShown, isFalse);
  });

  test('floors without anything given are left out', () {
    final h = HomeGrant.parse({'rooms': {'1': {'0': true}}}).apply(_home());
    expect(h.floors.map((f) => f.name), ['First']);
    expect(h.floors.single.partlyShown, isFalse);
  });

  test('ticking and unticking', () {
    var g = const HomeGrant();
    expect(g.isEmpty, isTrue);
    expect(g.toJson(), isNull);
    g = g.withRoom(0, 1, true);
    expect(g.toJson(), {'rooms': {'0': {'1': true}}});
    g = g.withFloor(0, true);
    expect(g.toJson(), {'floors': {'0': true}});
    expect(g.hasRoom(0, 0), isTrue);
    g = g.withFloor(0, false);
    expect(g.isEmpty, isTrue);
  });

  test('grants of a user, from the database', () {
    final m = AppUser.parseGrants({
      '0': {'all': true},
      '2': {'rooms': {'1': {'3': true}}},
      '5': {'floors': {}},
    });
    expect(m.keys, [0, 2]);
    expect(m[2]!.hasRoom(1, 3), isTrue);
  });

  test('a user\'s own names replace the names they see', () {
    final l = Labels.parse({'h0': 'Home', 'h0f1': 'Up', 'h0f0r1': 'Cooking', 'h0f0l0': 'Big light'});
    final h = l.apply(_home());
    expect(h.name, 'Home');
    expect(h.floors[1].name, 'Up');
    expect(h.floors[0].rooms[1].name, 'Cooking');
    expect(h.floors[0].lamps[0].name, 'Big light');
    expect(h.floors[0].rooms[0].name, 'Living');
  });

  test('"Shown on this phone" keeps a floor partly shown by the owner', () async {
    SharedPreferences.setMockInitialValues({});
    final v = VisibilitySettings.instance;
    await v.load('p-users');
    final given = HomeGrant.parse({'rooms': {'0': {'0': true, '1': true}, '1': {'0': true}}})
        .apply(_home());
    // Every room of the ground floor is given, so it is not partly shown.
    expect(given.floors.first.partlyShown, isFalse);
    await v.setMode(0, HomeShow.chosen);
    await v.setRooms({'0/0/0', '0/1/0'});
    final shown = v.filter(given);
    expect(shown.floors.first.partlyShown, isTrue);
    expect(shown.floors.last.partlyShown, isFalse);
    final g2 = HomeGrant.parse({'rooms': {'0': {'0': true}}}).apply(_home());
    await v.setRooms({'0/0/0'});
    expect(v.filter(g2).floors.single.partlyShown, isTrue);
  });

  test('QR link carries the email, never a password', () {
    final c = FirebaseLinkConfig.parse('{"v":1,"apiKey":"$_key",'
        '"appId":"1:1234:android:abcdef","projectId":"my-home-1",'
        '"messagingSenderId":"1234"}');
    expect(c.signInEmail, isNull);
    final shared = c.forEmail('son@x.dz').encode();
    expect(shared, isNot(contains('password')));
    final back = FirebaseLinkConfig.parse(shared);
    expect(back.signInEmail, 'son@x.dz');
    expect(back.projectId, 'my-home-1');
  });

  testWidgets('QR page shows the code and the email', (t) async {
    final c = FirebaseLinkConfig.parse('{"v":1,"apiKey":"$_key",'
        '"appId":"1:1234:android:abcdef","projectId":"my-home-1",'
        '"messagingSenderId":"1234"}');
    await t.pumpWidget(MaterialApp(
        home: ShareQrPage(config: c, email: 'son@x.dz', name: 'Son')));
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('son@x.dz'), findsOneWidget);
    final note = find.text('The password is not in the QR code. Tell it to the person yourself.');
    await t.scrollUntilVisible(note, 200);
    expect(note, findsOneWidget);
  });
}
