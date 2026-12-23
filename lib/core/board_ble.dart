import 'dart:convert';

import 'package:flutter/services.dart';
import '../core/i18n.dart';

/// A master board seen over Bluetooth while it is in setup mode.
class BleBoard {
  const BleBoard({required this.name, required this.address, required this.rssi});
  final String name;
  final String address;
  final int rssi;

  /// The board id from the advertised name, when the name carries the full
  /// MAC ("SHM-A1B2C3D4E5F6" gives "shm-a1b2c3d4e5f6"). Null for older
  /// firmware that shows only 3 bytes ("SHM-D4E5F6").
  String? get boardId {
    final m = RegExp(r'^SHM-([0-9A-Fa-f]{12})$').firstMatch(name.trim());
    return m == null ? null : 'shm-${m[1]!.toLowerCase()}';
  }
}

/// A Wi-Fi network the board can see.
class BoardWifi {
  const BoardWifi({required this.ssid, required this.rssi, required this.open});
  final String ssid;
  final int rssi;
  final bool open;
}

/// A Bluetooth step that failed, with a code from the Android side:
/// permission, bluetooth_off, not_found, connect_failed, session_failed,
/// send_failed, no_endpoint, disconnected, wifi_failed, busy, timeout, failed.
class BoardBleException implements Exception {
  BoardBleException(this.code, [this.detail]);
  final String code;
  final String? detail;

  String get message => switch (code) {
        'permission' => tr('The app is not allowed to use Bluetooth.'),
        'bluetooth_off' => tr('Bluetooth is off. Turn it on and try again.'),
        'not_found' => tr('The board is no longer seen. Search again.'),
        'connect_failed' => tr('Could not connect to the board. Stay close to it and try again.'),
        'session_failed' =>
          tr('The board refused the secure connection (wrong board code).'),
        'timeout' => tr('The board did not answer in time.'),
        'wifi_failed' => tr('The board did not accept the Wi-Fi settings.'),
        'send_failed' => tr('The board did not answer. Stay close to it and try again.'),
        'disconnected' => tr('The Bluetooth link to the board was lost.'),
        'no_endpoint' => tr('The firmware of this board is too old for this. Update the board.'),
        'bad_answer' => tr('The board sent an answer the app does not understand.'),
        _ => tr('Bluetooth error ({code}).', {'code': code}),
      };

  @override
  String toString() => 'BoardBleException($code, $detail)';
}

/// Talks to a master board over Bluetooth with Espressif's unified
/// provisioning, Security 2 (APP_SPEC v1.1, section 3). Android only.
class BoardBle {
  static const _ch = MethodChannel('myhome/board_ble');
  static const username = 'wifiprov';

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw BoardBleException(e.code, e.message);
    } on MissingPluginException {
      throw BoardBleException('failed', tr('Bluetooth setup works on Android only.'));
    }
  }

  /// Asks for the Bluetooth permissions. Returns granted, denied,
  /// bluetooth_off or no_ble.
  Future<String> permissions() async => await _call<String>('permissions') ?? 'denied';

  /// Looks for boards in setup mode for [time].
  Future<List<BleBoard>> scan({Duration time = const Duration(seconds: 6)}) async {
    final raw = await _call<List>('scan', {'prefix': 'SHM-', 'millis': time.inMilliseconds});
    return [
      for (final r in raw ?? const [])
        if (r is Map)
          BleBoard(
            name: '${r['name']}',
            address: '${r['address']}',
            rssi: (r['rssi'] as num?)?.toInt() ?? -100,
          ),
    ];
  }

  /// Connects and opens the Security 2 session with [pop].
  Future<void> connect(BleBoard b, String pop) =>
      _call('connect', {'address': b.address, 'pop': pop, 'user': username});

  /// Sends a JSON object to a custom endpoint and returns the JSON answer.
  Future<Map<String, dynamic>> sendJson(String path, Map<String, Object?> body) async {
    final answer = await _call<String>('send', {'path': path, 'data': jsonEncode(body)});
    try {
      final v = jsonDecode(answer ?? '');
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    throw BoardBleException('bad_answer', answer);
  }

  Future<List<BoardWifi>> wifiScan() async {
    final raw = await _call<List>('wifiScan');
    return [
      for (final r in raw ?? const [])
        if (r is Map)
          BoardWifi(
            ssid: '${r['ssid']}',
            rssi: (r['rssi'] as num?)?.toInt() ?? -100,
            open: (r['auth'] as num?)?.toInt() == 0,
          ),
    ];
  }

  /// Sends the Wi-Fi name and password (standard prov-config) and applies them.
  Future<void> wifiConfig(String ssid, String password) =>
      _call('wifiConfig', {'ssid': ssid, 'password': password});

  Future<void> disconnect() async {
    try {
      await _call('disconnect');
    } catch (_) {}
  }
}
