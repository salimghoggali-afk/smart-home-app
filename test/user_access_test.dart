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

  test('chosen floors only', () {
    final g = HomeGrant.parse({'floors': {'1': true}, 'rooms': {'0': {'1': true}}});
    final h = g.apply(_home());
    // v2.2 room choices are ignored.
    expect(h.floors.map((f) => f.name), ['First']);
    expect(h.partOnly, isTrue);
    expect(h.floors.single.partlyShown, isFalse);
    expect(HomeGrant.parse({'all': true}).apply(_home()).partOnly, isFalse);
  });

  test('ticking and unticking floors', () {
    var g = const HomeGrant();
    expect(g.isEmpty, isTrue);
    expect(g.toJson(), isNull);
    g = g.withFloor(0, true).withFloor(1, true);
    expect(g.toJson(), {'floors': {'0': true, '1': true}});
    expect(g.hasFloor(1), isTrue);
    g = g.withFloor(0, false).withFloor(1, false);
    expect(g.isEmpty, isTrue);
  });

  test('grants of a user, from the database', () {
    final m = AppUser.parseGrants({
      '0': {'all': true},
      '2': {'floors': {'1': true}},
      '3': {'rooms': {'1': {'3': true}}},
      '5': {'floors': {}},
    });
    expect(m.keys, [0, 2]);
    expect(m[2]!.hasFloor(1), isTrue);
  });

  test('a user\'s own names: home (when whole) and floors only', () {
    final l = Labels.parse({'h0': 'Home', 'h0f1': 'Up', 'h0f0r1': 'Cooking'});
    final h = l.apply(_home());
    expect(h.name, 'Home');
    expect(h.floors[1].name, 'Up');
    expect(h.floors[0].rooms[1].name, 'Kitchen'); // rooms keep their names
    final part = l.apply(HomeGrant.parse({'floors': {'1': true}}).apply(_home()));
    expect(part.name, 'Villa'); // only some floors: the home name stays
    expect(part.floors.single.name, 'Up');
  });

  test('"Shown on this phone" still limits a user\'s floors', () async {
    SharedPreferences.setMockInitialValues({});
    final v = VisibilitySettings.instance;
    await v.load('p-users');
    final given = HomeGrant.parse({'floors': {'0': true}}).apply(_home());
    expect(given.floors.single.partlyShown, isFalse);
    await v.setMode(0, HomeShow.chosen);
    await v.setRooms({'0/0/0'});
    expect(v.filter(given).floors.single.partlyShown, isTrue);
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
