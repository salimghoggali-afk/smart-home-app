import 'package:material_ui/material_ui.dart';

import '../core/board_ble.dart';
import '../core/board_pop.dart';
import '../core/i18n.dart';

/// Finding a board over Bluetooth and opening its secure session, shared by
/// the board setup and the board console.

/// How to open the Bluetooth of a board, in Salim's words. The only place to
/// change it (and its French line). Two short presses: holding the button 10 s
/// is a factory reset (APP_SPEC v1.5, section 6).
String get openBluetoothHelp => tr('Press the BLE button twice.');

/// Asks for the permissions, then looks for boards. [problem] says why the
/// search could not run.
Future<({List<BleBoard> boards, String? problem})> findBoards(BoardBle ble) async {
  try {
    final p = await ble.permissions();
    if (p != 'granted') {
      return (
        boards: const <BleBoard>[],
        problem: switch (p) {
          'bluetooth_off' => tr('Bluetooth is off. Turn it on, then search again.'),
          'no_ble' => tr('This phone has no Bluetooth Low Energy.'),
          _ => tr('Allow "Nearby devices" (Bluetooth) for My Home, then search again.'),
        },
      );
    }
    return (boards: await ble.scan(), problem: null);
  } on BoardBleException catch (e) {
    return (boards: const <BleBoard>[], problem: e.message);
  }
}

String signalText(int rssi) => rssi >= -60
    ? tr('Strong signal')
    : rssi >= -75
        ? tr('Good signal')
        : tr('Weak signal, come closer');

/// What a board says about itself (dev-info).
class BoardInfo {
  const BoardInfo({required this.id, this.fw, this.provisioned = false});
  final String id;
  final String? fw;
  final bool provisioned;
}

/// The board's id is not the one in its Bluetooth name.
class BoardIdMismatch implements Exception {
  const BoardIdMismatch(this.id);
  final String id;
  String get message =>
      tr('The board gave another id ({id}) than its name. Contact the installer.', {'id': id});
}

/// Connects to [b] with its derived PoP and reads dev-info. Asks for the code
/// when the app cannot work it out or the board refuses it. Null when the
/// person cancels. Throws [BoardBleException] or [BoardIdMismatch], with the
/// link closed.
Future<BoardInfo?> openBoardSession(BuildContext context, BoardBle ble, BleBoard b) async {
  final idFromName = b.boardId;
  var pop = idFromName == null ? null : await BoardPop.forBoard(idFromName);
  var firstTry = true;
  while (true) {
    if (pop == null) {
      if (!context.mounted) return null;
      pop = await _askPop(context, firstTry: firstTry);
      if (pop == null) return null;
    }
    firstTry = false;
    try {
      await ble.connect(b, pop);
      final info = await ble.sendJson('dev-info', {'v': 1});
      final id = info['deviceId']?.toString();
      if (info['ok'] == false || id == null || !id.startsWith('shm-')) {
        throw BoardBleException('bad_answer');
      }
      if (idFromName != null && idFromName != id) throw BoardIdMismatch(id);
      return BoardInfo(
        id: id,
        fw: info['fw']?.toString(),
        provisioned: info['provisioned'] == true,
      );
    } on BoardBleException catch (e) {
      await ble.disconnect();
      if (e.code != 'session_failed') rethrow;
      pop = null; // ask for the code
    } catch (_) {
      await ble.disconnect();
      rethrow;
    }
  }
}

Future<String?> _askPop(BuildContext context, {required bool firstTry}) async {
  var typed = '';
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.key_rounded),
      title: Text(tr('Board code')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(firstTry
            ? tr('The app cannot work out this board\'s code. Type it (test boards use {testPop}).', {'testPop': BoardPop.testPop})
            : tr('The board refused the code. Type the board code to try again (test boards use {testPop}).', {'testPop': BoardPop.testPop})),
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => typed = v,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Board code (PoP)')),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, typed.trim()), child: Text(tr('Connect'))),
      ],
    ),
  );
  return (r == null || r.isEmpty) ? null : r;
}
