import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'admin_lock.dart';

/// The Bluetooth proof of possession (PoP) of a board (APP_SPEC v1.1, 3.2).
///
///   PoP = first 16 characters of lower-case hex of
///         HMAC-SHA256(POP_SECRET, "shm-pop-v1|" + boardId)
///
/// POP_SECRET is built into the firmware and into this app. It is not in the
/// source code: the release build gets it as two random-looking halves with
/// `--dart-define-from-file=board-pop-key.json` (keys POP_A and POP_B), joined
/// with XOR only when a PoP is needed, like the operator key.
class BoardPop {
  static const _shareA = String.fromEnvironment('POP_A');
  static const _shareB = String.fromEnvironment('POP_B');

  /// Firmware test builds use this PoP on every board.
  static const testPop = 'abcd1234';

  /// True when this copy of the app has the secret.
  static bool get available => AdminLock.joinShares(_shareA, _shareB) != null;

  /// The PoP of [boardId] ("shm-" + 12 hex), or null without the secret.
  static Future<String?> forBoard(String boardId) async {
    final secret = AdminLock.joinShares(_shareA, _shareB);
    if (secret == null) return null;
    return derive(secret, boardId);
  }

  /// Pure function, shared with the tests.
  static Future<String> derive(List<int> secret, String boardId) async {
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode('shm-pop-v1|${boardId.toLowerCase()}'),
      secretKey: SecretKey(secret),
    );
    final hex = StringBuffer();
    for (final b in mac.bytes) {
      hex.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString().substring(0, 16);
  }
}
