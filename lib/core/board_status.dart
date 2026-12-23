import 'i18n.dart';

enum StatusLevel { good, busy, problem, unknown }

/// One chip of the console: a part of the board, its state in short words
/// and, when something must be done, the fix.
class StatusChip {
  const StatusChip(this.name, this.level, this.text, [this.fix]);
  final String name;
  final StatusLevel level;
  final String text;
  final String? fix;
}

/// The answer to the console's "status" request (APP_SPEC v1.6, 8.6, board
/// firmware 1.3.1). Codes the app does not know are shown as "?".
class BoardStatus {
  const BoardStatus(this.raw);
  final Map<String, dynamic> raw;

  int? _int(String k) => (raw[k] as num?)?.toInt();

  String? get fw => raw['fw']?.toString();
  int? get lamps => _int('lamps');

  /// Seconds before Bluetooth closes; -1 = it stays on.
  int? get bleLeft => _int('bleLeft');

  StatusChip get wifi {
    final name = tr('Wi-Fi');
    final rssi = _int('rssi') ?? 0;
    return switch (raw['wifi']) {
      'connected' => StatusChip(name, StatusLevel.good,
          rssi == 0 ? tr('Connected') : tr('{rssi} dBm', {'rssi': rssi})),
      'connecting' => StatusChip(name, StatusLevel.busy, tr('Connecting')),
      'not_configured' => _notSetUp(name),
      'not_found' => StatusChip(name, StatusLevel.problem, tr('Not found'),
          tr('The board does not see the Wi-Fi. Check that the router is on, close enough and in 2.4 GHz. If the Wi-Fi name changed, use Settings > Board Wi-Fi.')),
      'wrong_password' => StatusChip(name, StatusLevel.problem, tr('Wrong password'),
          tr('The Wi-Fi password is wrong. Enter it again in Settings > Board Wi-Fi.')),
      'failed' => StatusChip(name, StatusLevel.problem, tr('Failed'),
          tr('The board cannot join the Wi-Fi (reason {n}). Restart the router, then look at the log in Details.', {'n': _int('wifiReason') ?? '?'})),
      _ => _unknownCode(name),
    };
  }

  StatusChip get account {
    final name = tr('Account');
    return switch (raw['account']) {
      'ok' => StatusChip(name, StatusLevel.good, tr('OK')),
      'unknown' => _notTried(name),
      'not_configured' => _notSetUp(name),
      'refused' => StatusChip(name, StatusLevel.problem, tr('Refused'),
          tr('The board\'s account is wrong or was deleted. Add the board again in Operator > Boards.')),
      _ => _unknownCode(name),
    };
  }

  StatusChip get database {
    final name = tr('Database');
    return switch (raw['db']) {
      'ok' => StatusChip(name, StatusLevel.good, tr('OK')),
      'unknown' => _notTried(name),
      'not_configured' => _notSetUp(name),
      'rules_refused' => StatusChip(name, StatusLevel.problem, tr('Refused'),
          tr('The database rules refuse the board. Publish the app\'s latest rules in Firebase. If they are already there, add the board again in Operator > Boards.')),
      // The fix is on the Certificates chip.
      'cert_refused' => StatusChip(name, StatusLevel.problem, tr('Certificate refused')),
      'unreachable' => StatusChip(name, StatusLevel.problem, tr('Not reached'),
          tr('The board does not reach Firebase. Check the internet connection of the home.')),
      _ => _unknownCode(name),
    };
  }

  StatusChip get stm32 => switch (raw['stm']) {
        'up' => StatusChip('STM32', StatusLevel.good, tr('OK')),
        'down' => StatusChip('STM32', StatusLevel.problem, tr('No answer'),
            tr('The STM32 does not answer. Check the wiring and the STM32 firmware.')),
        'demo' => StatusChip('STM32', StatusLevel.busy, tr('Demo'),
            tr('This is a demo firmware without STM32: it does not switch real lamps.')),
        _ => _unknownCode('STM32'),
      };

  StatusChip get certificates {
    final name = tr('Certificates');
    if (raw['certProblem'] == true || raw['db'] == 'cert_refused') {
      return StatusChip(name, StatusLevel.problem, tr('Refused'),
          tr('The board does not accept Firebase\'s certificate. It needs a new certificate list.'));
    }
    final list = raw['certs'];
    if (list == null) return _unknownCode(name);
    return StatusChip(name, StatusLevel.good,
        list == 'built-in' ? tr('Built-in') : tr('List {v}', {'v': list}));
  }

  List<StatusChip> get chips => [wifi, account, database, stm32, certificates];

  /// What to do now, each fix once.
  List<String> get fixes => {for (final c in chips) ?c.fix}.toList();

  bool get allGood => chips.every((c) => c.level == StatusLevel.good);

  /// A firmware update in progress, or null.
  String? get updateNote => switch (raw['fwState']) {
        'validating' =>
          tr('The new firmware is still being checked by the board. Keep the board powered.'),
        'receiving' || 'installing' =>
          tr('The board is receiving a new firmware. Keep the board powered.'),
        _ => null,
      };

  /// The codes as the board sent them, for a copied log.
  String get asText =>
      [for (final e in raw.entries) if (e.key != 'v' && e.key != 'ok') '${e.key}=${e.value}'].join(' ');

  static StatusChip _notSetUp(String name) => StatusChip(name, StatusLevel.unknown,
      tr('Not set up'), tr('The board is not set up yet. Add it in Operator > Boards.'));
  static StatusChip _notTried(String name) =>
      StatusChip(name, StatusLevel.unknown, tr('Not tried yet'));
  static StatusChip _unknownCode(String name) => StatusChip(name, StatusLevel.unknown, '?');
}
