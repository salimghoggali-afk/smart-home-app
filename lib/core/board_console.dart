import 'dart:async';

import 'package:flutter/foundation.dart';

import 'board_ble.dart';
import 'board_status.dart';
import 'i18n.dart';

/// Sends a JSON object to an endpoint of the board (BoardBle.sendJson).
typedef BoardSend = Future<Map<String, dynamic>> Function(
    String path, Map<String, Object?> body);

enum ConsoleLevel { error, warning, info, echo, note, other }

/// One line on the console screen.
class ConsoleLine {
  const ConsoleLine(this.text, this.level, [this.hint]);

  /// A line written by the app itself, not by the board.
  const ConsoleLine.note(this.text)
      : level = ConsoleLevel.note,
        hint = null;

  factory ConsoleLine.fromBoard(String text) =>
      ConsoleLine(text, levelOf(text), hintOf(text));

  final String text;
  final ConsoleLevel level;

  /// What the line means, in plain words. Null for most lines.
  final String? hint;

  /// E = error, W = warning, I = info; "> diag" echoes a command.
  static ConsoleLevel levelOf(String text) {
    if (text.startsWith('>')) return ConsoleLevel.echo;
    return switch (RegExp(r'^([EWI]) \(').firstMatch(text)?[1]) {
      'E' => ConsoleLevel.error,
      'W' => ConsoleLevel.warning,
      'I' => ConsoleLevel.info,
      _ => ConsoleLevel.other,
    };
  }

  /// The typical lines of APP_SPEC v1.5, 8.5.
  static String? hintOf(String text) {
    final reason = RegExp(r'net: disconnected \(reason (\d+)').firstMatch(text)?[1];
    if (reason == '201') return tr('The Wi-Fi name was not found.');
    if (reason == '15' || reason == '204') return tr('The Wi-Fi password is wrong.');
    if (text.contains('cloud: device login refused')) {
      return tr('The board\'s account is wrong or was deleted. Add the board again.');
    }
    if (text.contains('refused by security rules')) {
      return tr('The database rules, or the board\'s entry in boardAccounts, do not allow this.');
    }
    if (text.contains('server certificate refused')) {
      return tr('The board needs a new certificate list.');
    }
    if (RegExp(r'uart_link:.*timeout').hasMatch(text)) {
      return tr('The STM32 does not answer. Check the wiring and the STM32 firmware.');
    }
    return null;
  }
}

/// The console of a master board over an open Bluetooth session (APP_SPEC
/// v1.5 and v1.6, section 8): reads the status and the log all the time and
/// runs commands. Requests go one after the other, never two at once.
class BoardConsole extends ChangeNotifier {
  BoardConsole(
    this._send, {
    this.pollEvery = const Duration(milliseconds: 500),
    this.statusEvery = const Duration(seconds: 2),
  });

  final BoardSend _send;
  final Duration pollEvery;
  final Duration statusEvery;

  static const endpoint = 'console';

  /// The oldest lines are dropped above this.
  static const maxLines = 3000;

  /// The same hint is not repeated within this many lines.
  static const _hintGap = 15;

  /// A log answer that cannot be used is asked again this many times.
  static const _maxBadAnswers = 3;

  final lines = <ConsoleLine>[];

  /// The last status, null until the board gave one.
  BoardStatus? get status => _status;
  BoardStatus? _status;

  /// False when the board's firmware has no "status" request (before 1.3.1).
  bool get statusSupported => _statusSupported;
  bool _statusSupported = true;
  bool _statusDue = true;
  Timer? _statusTimer;

  bool get running => _running;
  bool _running = false;
  bool _disposed = false;
  int _since = 0;
  Completer<void>? _wake;
  final _commands = <(String, Completer<String?>)>[];

  /// Reads the log until [stop] or until the link fails, which throws a
  /// [BoardBleException]. Starts from the board's oldest line each time,
  /// because a board that restarted counts its lines from zero again.
  Future<void> run() async {
    if (_running) return;
    _running = true;
    _since = 0;
    _statusDue = true;
    _statusSupported = true;
    var bad = 0;
    try {
      while (_running) {
        if (_commands.isNotEmpty) {
          await _runCommand();
          continue;
        }
        var again = false;
        try {
          if (_statusDue && _statusSupported) {
            _statusDue = false;
            _statusTimer = Timer(statusEvery, () {
              _statusDue = true;
              _wakeUp();
            });
            await _readStatus();
            if (!_running) break;
          }
          again = await _readLog();
          bad = 0;
        } on BoardBleException catch (e) {
          if (e.code != 'bad_answer' || ++bad >= _maxBadAnswers) rethrow;
        }
        if (_running && !again && _commands.isEmpty) await _pause();
      }
    } finally {
      _running = false;
      _statusTimer?.cancel();
      for (final (_, c) in _commands) {
        c.completeError(BoardBleException('disconnected'));
      }
      _commands.clear();
      _changed();
    }
  }

  void stop() {
    _running = false;
    _wakeUp();
  }

  /// Runs [line] on the board. Null when the board took it (its output comes
  /// in the log), or the board's error: not_allowed, unknown, too_long, busy.
  Future<String?> command(String line) {
    if (!_running) return Future.error(BoardBleException('disconnected'));
    final c = Completer<String?>();
    _commands.add((line, c));
    _wakeUp();
    return c.future;
  }

  void addNote(String text) {
    _add(ConsoleLine.note(text));
    _changed();
  }

  /// Empties the screen. The board keeps its own log.
  void clear() {
    lines.clear();
    _changed();
  }

  /// Everything on the screen, to paste in a message.
  String get asText => lines.map((l) => l.text).join('\n');

  Future<void> _runCommand() async {
    final (line, done) = _commands.removeAt(0);
    try {
      final r = await _send(endpoint, {'v': 1, 'op': 'cmd', 'line': line});
      done.complete(r['ok'] == true ? null : '${r['err'] ?? 'error'}');
    } on BoardBleException catch (e) {
      done.completeError(e);
      if (e.code != 'bad_answer') rethrow;
    }
  }

  Future<void> _readStatus() async {
    final r = await _send(endpoint, {'v': 1, 'op': 'status'});
    if (r['ok'] == true) {
      _status = BoardStatus(r);
    } else if (r['err'] != 'busy') {
      _status = null;
      _statusSupported = false;
    }
    _changed();
  }

  /// Reads one part of the log. True when the board has more to give now.
  Future<bool> _readLog() async {
    final r = await _send(endpoint, {'v': 1, 'op': 'log', 'since': _since});
    final next = r['next'];
    final got = r['lines'];
    if (r['ok'] != true || next is! num || got is! List) {
      throw BoardBleException('bad_answer', '$r');
    }
    final lost = r['lost'];
    if (lost is num && lost > 0) {
      _add(ConsoleLine.note(tr('... {n} lines skipped', {'n': lost.toInt()})));
    }
    for (final l in got) {
      _add(ConsoleLine.fromBoard('$l'));
    }
    final moved = next.toInt() != _since;
    _since = next.toInt();
    if (got.isNotEmpty || (lost is num && lost > 0)) _changed();
    // Without progress, wait as usual instead of asking in a tight loop.
    return r['more'] == true && moved;
  }

  void _add(ConsoleLine l) {
    final from = lines.length > _hintGap ? lines.length - _hintGap : 0;
    if (l.hint != null && lines.skip(from).any((x) => x.hint == l.hint)) {
      l = ConsoleLine(l.text, l.level);
    }
    lines.add(l);
    if (lines.length > maxLines) lines.removeRange(0, lines.length - maxLines);
  }

  Future<void> _pause() async {
    final wake = _wake = Completer<void>();
    final timer = Timer(pollEvery, _wakeUp);
    await wake.future;
    timer.cancel();
  }

  void _wakeUp() {
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
