import 'package:flutter_test/flutter_test.dart';
import 'package:smarthome/core/board_ble.dart';
import 'package:smarthome/core/board_pop.dart';
import 'package:smarthome/core/board_repository.dart';

void main() {
  test('board id comes from the full-MAC Bluetooth name only', () {
    expect(const BleBoard(name: 'SHM-A1B2C3D4E5F6', address: 'x', rssi: -50).boardId,
        'shm-a1b2c3d4e5f6');
    expect(const BleBoard(name: 'SHM-D4E5F6', address: 'x', rssi: -50).boardId, isNull);
    expect(const BleBoard(name: 'OTHER', address: 'x', rssi: -50).boardId, isNull);
  });

  test('PoP = first 16 hex of HMAC-SHA256(secret, "shm-pop-v1|" + boardId)', () async {
    // Reference value computed with Python's hmac module.
    final secret = List<int>.generate(32, (i) => i);
    expect(await BoardPop.derive(secret, 'shm-a1b2c3d4e5f6'), '441df09146964ee4');
    expect(await BoardPop.derive(secret, 'SHM-A1B2C3D4E5F6'), '441df09146964ee4');
    // Test vectors from the firmware 0.4.1 POP_SECRET file.
    expect(await BoardPop.derive(secret, 'SHM-000000000000'), '52d5b56a7c3249fc');
  });

  test('board record and online after 3 minutes of silence', () {
    final b = Board.parse('shm-a1b2c3d4e5f6', {
      'home': 0,
      'floor': '1',
      'name': 'Ground floor master',
      'account': 'uid1',
      'fw': '1.0.0',
      'lastSeen': 1000000,
      'rssi': -60,
      'stmLink': true,
      'cmd': 'none',
      'cmdAck': 'reboot',
    })!;
    expect(b.floor, 1);
    expect(b.onlineAt(1000000 + 179000), isTrue);
    expect(b.onlineAt(1000000 + 181000), isFalse);
    expect(Board.parse('x', {'name': 'no place'}), isNull);
    expect(BoardRepository.parse({
      'b': {'home': 1, 'floor': 0},
      'a': {'home': 0, 'floor': 2},
    }).map((x) => x.id), ['a', 'b']);
  });
}
