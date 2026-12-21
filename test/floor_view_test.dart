import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smarthome/core/board_repository.dart';
import 'package:smarthome/core/home_repository.dart';
import 'package:smarthome/core/visibility_settings.dart';
import 'package:smarthome/screens/floor_view.dart';
import 'package:smarthome/ui/theme.dart';

class _FakeRepo extends HomeRepository {
  _FakeRepo(this.raw);
  final Object raw;
  final sent = <String>[];

  @override
  Stream<List<Home>> watchHomes() => Stream.value(HomeRepository.parseHomes(raw));

  @override
  Future<void> setLevel(int h, int f, Lamp lamp, int level) async =>
      sent.add('level ${lamp.name} $level');

  @override
  Future<void> setSimulator(int h, Iterable<int> floors, bool on) async =>
      sent.add('simulator ${floors.join(',')} $on');

  @override
  Future<void> setFloorSimulator(int h, int f, bool on) async => sent.add('floor sim $f $on');

  @override
  Future<void> setLocked(int h, int f, Lamp lamp, bool locked) async =>
      sent.add('lock ${lamp.name} $locked');
}

class _FakeBoards extends BoardRepository {
  _FakeBoards(this.boards);
  final List<Board> boards;
  @override
  Stream<List<Board>> watchBoards() => Stream.value(boards);
  @override
  Stream<int> watchServerOffset() => Stream.value(0);
}

int get _now => DateTime.now().millisecondsSinceEpoch;

final _raw = [
  {
    'name': 'Villa',
    'floors': [
      {
        'name': 'Ground floor',
        'simulatorOrder': true,
        'simulatorState': false,
        'lamps': [
          {'name': 'Ceiling', 'order': 60, 'state': 60, 'lockstate': true, 'mode': 'dimmer'},
          {'name': 'Bedside lamp with a long name', 'order': 0, 'state': 0, 'mode': 'switch'},
          {'name': 'Mirror', 'order': 100, 'state': 0, 'mode': 'switch'},
          {'name': 'Hall', 'state': 100},
        ],
        'rooms': [
          {
            'name': 'Chambre 1',
            'type': 'bedroom',
            'lamps': [{'position': 1}, {'position': 2}],
            'rooms': [
              {'name': 'Salle de bain', 'type': 'bathroom', 'lamps': [{'position': 3}]},
            ],
          },
          {'name': 'Hall', 'type': 'hall', 'lamps': [{'position': 4}]},
          {'name': 'Kitchen', 'type': 'kitchen'},
        ],
      },
      {'name': 'First floor'},
    ],
  },
];

Future<_FakeRepo> _pump(WidgetTester t, Brightness b,
    {Object? raw, List<Board> boards = const []}) async {
  SharedPreferences.setMockInitialValues({});
  await VisibilitySettings.instance.load('test');
  t.view.physicalSize = const Size(360 * 3, 760 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final repo = _FakeRepo(raw ?? _raw);
  final monitor = BoardMonitor(_FakeBoards(boards), tick: null);
  addTearDown(monitor.dispose);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(b),
    home: Scaffold(
      body: FloorHomeView(repo: repo, boards: monitor, isOwner: true, onConfigure: () {}),
    ),
  ));
  await t.pumpAndSettle();
  return repo;
}

void main() {
  for (final b in Brightness.values) {
    testWidgets('floor shows rooms and the opened room controls lamps (${b.name})',
        (t) async {
      final repo = await _pump(t, b);
      expect(find.text('Villa'), findsOneWidget);
      expect(find.text('Chambre 1'), findsOneWidget);
      expect(find.text('Ground floor'), findsOneWidget);

      await t.tap(find.text('Chambre 1'));
      await t.pumpAndSettle();
      expect(find.text('Salle de bain'), findsWidgets);
      expect(find.text('Sent 100%, waiting for the board'), findsOneWidget);

      await t.tap(find.text('All off'));
      await t.pumpAndSettle();
      expect(repo.sent, contains('level Ceiling 0'));

      // Every lamp is a dimmer: no On / Off choice any more.
      expect(find.text('On / Off'), findsNothing);
      expect(find.byType(Slider), findsNWidgets(3));

      // Mirror was asked 100% but the board says 0: the slider shows 0.
      final mirror = t.widget<Slider>(find.byType(Slider).at(2));
      expect(mirror.value, 0);

      // Dragging sends the order; the slider then goes back to the state.
      await t.drag(find.byType(Slider).at(1), const Offset(150, 0));
      await t.pumpAndSettle();
      expect(repo.sent.last, startsWith('level Bedside lamp with a long name '));
      expect(t.widget<Slider>(find.byType(Slider).at(1)).value, 0);

      // After a few seconds without an answer the tile says so.
      await t.pump(const Duration(seconds: 7));
      expect(find.textContaining('did not answer'), findsWidgets);
    });
  }

  testWidgets('presence simulator shows the board state and sends the order', (t) async {
    final repo = await _pump(t, Brightness.light);
    expect(find.text('Presence simulator'), findsOneWidget);
    // Order true but the board still says false: the switch shows off.
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    // (pumpAndSettle already waited past the 6 s answer time.)
    expect(find.text('The board did not answer.'), findsOneWidget);
    // A short tap only shows a hint.
    await t.tap(find.text('Presence simulator'));
    await t.pump();
    expect(repo.sent.where((x) => x.startsWith('simulator')), isEmpty);
    expect(find.textContaining('Hold the button'), findsOneWidget);
    expect(find.text('Hold to start'), findsNothing); // waiting, hint hidden
    // A long press sends the order.
    await t.longPress(find.text('Presence simulator'));
    await t.pump();
    expect(repo.sent.last, 'simulator 0,1 true'); // each floor its own order
    expect(find.text('Starting...'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('floor tabs show the board dot; an offline floor is greyed', (t) async {
    await _pump(t, Brightness.light, boards: [
      Board(id: 'shm-000000000001', home: 0, floor: 0, lastSeen: _now - 10 * 60 * 1000),
      Board(id: 'shm-000000000002', home: 0, floor: 1, lastSeen: _now - 30 * 1000),
    ]);
    expect(find.byTooltip('Board not connected'), findsOneWidget);
    expect(find.byTooltip('Board connected'), findsOneWidget);
    expect(find.textContaining('The board of this floor is offline since'), findsOneWidget);
    expect(find.textContaining('Not connected: Ground floor'), findsOneWidget);
    // Rooms of the offline floor cannot be opened.
    await t.tap(find.text('Chambre 1'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('All off'), findsNothing); // the room sheet did not open
    // The connected floor has no notice.
    await t.ensureVisible(find.text('First floor'));
    await t.pumpAndSettle();
    await t.tap(find.text('First floor'));
    await t.pumpAndSettle();
    expect(find.textContaining('The board of this floor is'), findsNothing);
  });

  testWidgets('simulator: an order and a state per floor; master stops all', (t) async {
    final raw = [
      {
        'name': 'Villa',
        'floors': [
          {'name': 'Ground floor', 'simulatorOrder': true, 'simulatorState': true},
          {'name': 'First floor', 'simulatorOrder': true, 'simulatorState': false},
        ],
      },
    ];
    final repo = await _pump(t, Brightness.light, raw: raw, boards: [
      Board(id: 'shm-000000000001', home: 0, floor: 0, lastSeen: _now),
      Board(id: 'shm-000000000002', home: 0, floor: 1, lastSeen: _now),
    ]);
    // Waiting for the first floor: after 6 s it says not every floor answered.
    expect(find.text('Not every floor answered.'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    // The ground floor tab shows it runs, the first floor tab that it waits.
    expect(find.byTooltip('Presence simulator on'), findsOneWidget);
    expect(find.byTooltip('Presence simulator: waiting for the board'), findsOneWidget);
    await t.longPress(find.text('Presence simulator'));
    await t.pump();
    expect(repo.sent.last, 'simulator 0,1 false'); // one floor on: stop all
  });

  testWidgets('long press on a floor tab switches that floor only', (t) async {
    final raw = [
      {
        'name': 'Villa',
        'floors': [
          {'name': 'Ground floor', 'simulatorOrder': 'none', 'simulatorState': false},
          {'name': 'First floor', 'simulatorOrder': 'none', 'simulatorState': true},
        ],
      },
    ];
    final repo = await _pump(t, Brightness.light, raw: raw);
    expect(find.byKey(const ValueKey('simtab1')), findsOneWidget);
    expect(find.byKey(const ValueKey('simtab0')), findsNothing);
    await t.longPress(find.text('Ground floor'));
    await t.pump();
    expect(repo.sent.last, 'floor sim 0 true');
    expect(find.text('Starting the presence simulator on Ground floor...'), findsOneWidget);
    await t.longPress(find.text('First floor'));
    await t.pump();
    expect(repo.sent.last, 'floor sim 1 false');
  });

  testWidgets('a partly shown floor: no simulator changes', (t) async {
    final repo = await _pump(t, Brightness.light);
    await VisibilitySettings.instance.setMode(0, HomeShow.chosen);
    await VisibilitySettings.instance.setRooms({'0/0/0'});
    await t.pumpAndSettle();
    // Only part of the ground floor is shown: no master button.
    expect(find.text('Presence simulator'), findsNothing);
    await t.longPress(find.text('Ground floor'));
    await t.pump();
    expect(repo.sent.where((x) => x.contains('sim')), isEmpty);
    expect(find.textContaining('only partly shown'), findsOneWidget);
  });

  testWidgets('simulator shows "Partly on" when floors differ without a pending order',
      (t) async {
    final raw = [
      {
        'name': 'Villa',
        'floors': [
          {'name': 'Ground floor', 'simulatorState': true},
          {'name': 'First floor', 'simulatorState': false},
          {'name': 'Second floor', 'simulatorState': true},
        ],
      },
    ];
    await _pump(t, Brightness.dark, raw: raw);
    expect(find.text('Partly on, 2 of 3 floors'), findsOneWidget);
    expect(find.text('Hold to stop every floor'), findsOneWidget);
  });
}
