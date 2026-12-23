import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smarthome/core/board_ble.dart';
import 'package:smarthome/core/board_console.dart';
import 'package:smarthome/core/i18n.dart';
import 'package:smarthome/core/strings_fr.dart';
import 'package:smarthome/screens/board_connect.dart';
import 'package:smarthome/screens/board_console_screen.dart';

/// A board that answers like APP_SPEC v1.5, section 8.
class _Board {
  final log = <String>[];
  int firstKept = 0; // lines before this one were overwritten
  int perAnswer = 3;
  final requests = <Map<String, Object?>>[];
  bool linkLost = false;
  bool _busy = false;
  bool overlapped = false;

  Future<Map<String, dynamic>> send(String path, Map<String, Object?> body) async {
    if (_busy) overlapped = true;
    _busy = true;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    _busy = false;
    if (linkLost) throw BoardBleException('disconnected');
    if (path == 'dev-info') {
      return {'v': 1, 'ok': true, 'deviceId': 'shm-a1b2c3d4e5f6', 'fw': '1.3.0', 'provisioned': true};
    }
    expect(path, 'console');
    expect(body['v'], 1);
    requests.add(body);
    if (body['op'] == 'cmd') {
      final line = body['line'];
      if (line == 'pop') return {'v': 1, 'ok': false, 'err': 'not_allowed'};
      log.addAll(['> $line', 'I (00:02:00.000) diag: heap 120000']);
      return {'v': 1, 'ok': true};
    }
    final since = body['since'] as int;
    final from = since < firstKept ? firstKept : since;
    final to = from + perAnswer > log.length ? log.length : from + perAnswer;
    return {
      'v': 1,
      'ok': true,
      'next': to,
      'more': to < log.length,
      'lost': from - since,
      'lines': log.sublist(from, to),
    };
  }
}

class _FakeBle extends BoardBle {
  _FakeBle(this.board);
  final _Board board;
  int connects = 0;

  @override
  Future<String> permissions() async => 'granted';
  @override
  Future<List<BleBoard>> scan({Duration time = const Duration(seconds: 6)}) async =>
      const [BleBoard(name: 'SHM-A1B2C3D4E5F6', address: 'x', rssi: -50)];
  @override
  Future<void> connect(BleBoard b, String pop) async => connects++;
  @override
  Future<Map<String, dynamic>> sendJson(String path, Map<String, Object?> body) =>
      board.send(path, body);
  @override
  Future<void> disconnect() async {}
}

void main() {
  tearDown(() => AppLanguage.code = 'en');

  test('colours and hints of the typical lines', () {
    expect(ConsoleLine.levelOf('E (00:00:01.000) net: x'), ConsoleLevel.error);
    expect(ConsoleLine.levelOf('W (00:00:01.000) net: x'), ConsoleLevel.warning);
    expect(ConsoleLine.levelOf('I (00:00:01.000) net: x'), ConsoleLevel.info);
    expect(ConsoleLine.levelOf('> diag'), ConsoleLevel.echo);
    expect(ConsoleLine.levelOf('Everything else'), ConsoleLevel.other);
    const lines = {
      'W (1) net: disconnected (reason 201, x)': 'Wi-Fi name',
      'W (1) net: disconnected (reason 15)': 'password',
      'W (1) net: disconnected (reason 204)': 'password',
      'W (1) cloud: device login refused': 'account',
      'E (1) cloud: refused by security rules': 'database rules',
      'E (1) cloud: server certificate refused': 'certificate list',
      'W (1) uart_link: ack timeout': 'STM32',
    };
    lines.forEach((l, h) => expect(ConsoleLine.hintOf(l), contains(h), reason: l));
    expect(ConsoleLine.hintOf('W (1) net: disconnected (reason 8)'), isNull);
    expect(ConsoleLine.hintOf('I (1) net: connected'), isNull);
  });

  test('reads everything, reports lost lines, runs commands one at a time', () async {
    final b = _Board()
      ..log.addAll([for (var i = 0; i < 10; i++) 'I (1) boot: $i'])
      ..firstKept = 2;
    final c = BoardConsole(b.send, pollEvery: const Duration(milliseconds: 20));
    final run = c.run();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(c.lines.first.text, '... 2 lines skipped');
    expect(c.lines.skip(1).map((l) => l.text), b.log.skip(2));

    final r = await Future.wait([c.command('diag'), c.command('pop')]);
    expect(r, [null, 'not_allowed']);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(c.asText, contains('> diag\nI (00:02:00.000) diag: heap'));
    expect(b.overlapped, isFalse);
    c.stop();
    await run;
    expect(c.running, isFalse);
    await expectLater(c.command('diag'), throwsA(isA<BoardBleException>()));
  });

  test('a lost link ends the console, bad answers are retried then end it', () async {
    final b = _Board()..linkLost = true;
    await expectLater(BoardConsole(b.send).run(), throwsA(isA<BoardBleException>()));

    var calls = 0;
    final c = BoardConsole((_, _) async {
      calls++;
      return {'v': 1, 'ok': false};
    }, pollEvery: const Duration(milliseconds: 1));
    await expectLater(c.run(),
        throwsA(isA<BoardBleException>().having((e) => e.code, 'code', 'bad_answer')));
    expect(calls, 3);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('screen: connect, follow the log, command, copy, reconnect', (t) async {
    t.view.physicalSize = const Size(1080, 2160);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method == 'Clipboard.setData') copied = (m.arguments as Map)['text'] as String;
      return null;
    });
    final b = _Board()
      ..perAnswer = 8
      ..log.addAll([for (var i = 0; i < 99; i++) 'I (1) boot: step $i'])
      ..log.add('W (00:01:15.187) cloud: device login refused (400)');
    final ble = _FakeBle(b);
    await t.pumpWidget(MaterialApp(
      home: BoardConsoleScreen(ble: ble, labelOf: (_) => 'Ground floor master'),
    ));
    await t.pumpAndSettle();
    expect(find.text('Press the BLE button twice.'), findsOneWidget);
    await t.tap(find.text('Ground floor master'));
    await settle(t);
    // No board key in the tests: the app asks for the code.
    if (ble.connects == 0) {
      await t.enterText(find.byType(TextField), 'abcd1234');
      await t.tap(find.text('Connect'));
      await settle(t);
    }
    expect(ble.connects, 1);
    // The last line is on the screen, with its meaning.
    expect(find.textContaining('device login refused').hitTestable(), findsOneWidget);
    expect(find.textContaining('Add the board again'), findsOneWidget);
    expect(find.text('Bluetooth open, 59 min left at most'), findsOneWidget);

    await t.tap(find.text('diag'));
    await settle(t);
    expect(find.text('> diag').hitTestable(), findsOneWidget);

    await t.enterText(find.byType(TextField), 'pop');
    await t.tap(find.byIcon(Icons.send_rounded));
    await settle(t);
    expect(find.text('The board does not allow "pop" over Bluetooth.'), findsOneWidget);

    await t.tap(find.text('Copy all'));
    await t.pump();
    expect(copied, startsWith('Ground floor master · shm-a1b2c3d4e5f6 · fw 1.3.0\nI (1) boot: step 0\n'));
    expect(copied, contains('> diag'));

    b.linkLost = true;
    await settle(t);
    expect(find.textContaining('link to the board was lost'), findsOneWidget);
    b.linkLost = false;
    await t.tap(find.text('Connect'));
    await settle(t);
    if (ble.connects == 1) {
      await t.enterText(find.byType(TextField).last, 'abcd1234');
      await t.tap(find.text('Connect').last);
      await settle(t);
    }
    expect(find.textContaining('min left at most'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('screen in French, commands that need values', (t) async {
    t.view.physicalSize = const Size(1080, 2160);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    AppLanguage.code = 'fr';
    expect(frStrings[('Press the BLE button twice.')], openBluetoothHelp);
    final ble = _FakeBle(_Board()..log.add('I (1) boot'));
    await t.pumpWidget(MaterialApp(home: BoardConsoleScreen(ble: ble)));
    await t.pumpAndSettle();
    await t.tap(find.text('SHM-A1B2C3D4E5F6'));
    await settle(t);
    if (ble.connects == 0) {
      await t.enterText(find.byType(TextField), 'abcd1234');
      await t.pump();
      await t.tap(find.byType(FilledButton));
      await settle(t);
    }
    expect(find.text('Tout copier'), findsOneWidget);
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await settle(t);
    await t.tap(find.text('order <lamp> <0-100>'));
    await settle(t);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'order ');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
