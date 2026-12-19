import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

/// Commands a board understands (`boards/{id}/cmd`).
enum BoardCommand { reboot, factoryReset, identify, ota }

extension BoardCommandName on BoardCommand {
  String get wire => switch (this) {
        BoardCommand.reboot => 'reboot',
        BoardCommand.factoryReset => 'factory_reset',
        BoardCommand.identify => 'identify',
        BoardCommand.ota => 'ota',
      };
}

/// A master board record, `boards/{boardId}` (APP_SPEC v1.1, section 2.3).
class Board {
  Board({
    required this.id,
    required this.home,
    required this.floor,
    this.name = '',
    this.account,
    this.fw,
    this.lastSeen,
    this.rssi,
    this.uptime,
    this.lamps,
    this.stmLink,
    this.cmd,
    this.cmdAck,
  });

  /// "shm-" + 12 hex of the MAC.
  final String id;
  final int home;
  final int floor;
  final String name;

  /// The board's own sign-in account (uid).
  final String? account;
  final String? fw;

  /// Server time in ms of the board's last check-in.
  final int? lastSeen;
  final int? rssi;
  final int? uptime;
  final int? lamps;
  final bool? stmLink;
  final String? cmd;
  final String? cmdAck;

  static const offlineAfter = Duration(minutes: 3);

  /// Online when it checked in during the last 3 minutes (server time).
  bool onlineAt(int serverNowMs) =>
      lastSeen != null && serverNowMs - lastSeen! < offlineAfter.inMilliseconds;

  String get label => name.trim().isEmpty ? id : name.trim();

  static int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v');

  static Board? parse(String id, Object? raw) {
    if (raw is! Map) return null;
    final h = _int(raw['home']);
    final f = _int(raw['floor']);
    if (h == null || f == null) return null;
    return Board(
      id: id,
      home: h,
      floor: f,
      name: (raw['name'] ?? '').toString(),
      account: raw['account']?.toString(),
      fw: raw['fw']?.toString(),
      lastSeen: _int(raw['lastSeen']),
      rssi: _int(raw['rssi']),
      uptime: _int(raw['uptime']),
      lamps: _int(raw['lamps']),
      stmLink: raw['stmLink'] is bool ? raw['stmLink'] as bool : null,
      cmd: raw['cmd']?.toString(),
      cmdAck: raw['cmdAck']?.toString(),
    );
  }
}

/// What the app knows about the board(s) of one floor.
class FloorBoardStatus {
  const FloorBoardStatus({required this.online, this.lastSeen});

  /// At least one board of the floor checked in during the last 3 minutes.
  final bool online;

  /// The most recent check-in of the floor's boards.
  final DateTime? lastSeen;
}

/// A new board sign-in account, made by the app at setup.
class BoardAccount {
  const BoardAccount({required this.uid, required this.email, required this.password});
  final String uid;
  final String email;
  final String password;
}

/// Reads and writes boards/ and boardAccounts/ (APP_SPEC v1.1).
class BoardRepository {
  BoardRepository({FirebaseDatabase? db}) : _dbOverride = db;
  final FirebaseDatabase? _dbOverride;
  FirebaseDatabase get _db => _dbOverride ?? FirebaseDatabase.instance;

  DatabaseReference get _boards => _db.ref('boards');
  DatabaseReference _board(String id) => _boards.child(id);
  DatabaseReference _account(String uid) => _db.ref('boardAccounts/$uid');

  Stream<List<Board>> watchBoards() => _boards.onValue.map((e) => parse(e.snapshot.value));

  Stream<Board?> watchBoard(String id) =>
      _board(id).onValue.map((e) => Board.parse(id, e.snapshot.value));

  Future<Board?> readBoard(String id) async =>
      Board.parse(id, (await _board(id).get()).value);

  static List<Board> parse(Object? raw) {
    final out = <Board>[];
    if (raw is Map) {
      raw.forEach((k, v) {
        final b = Board.parse('$k', v);
        if (b != null) out.add(b);
      });
    }
    out.sort((a, b) {
      final c = a.home.compareTo(b.home);
      if (c != 0) return c;
      final d = a.floor.compareTo(b.floor);
      return d != 0 ? d : a.id.compareTo(b.id);
    });
    return out;
  }

  /// Firebase server time offset, live.
  Stream<int> watchServerOffset() => _db
      .ref('.info/serverTimeOffset')
      .onValue
      .map((e) => (e.snapshot.value as num?)?.toInt() ?? 0);

  Future<int> serverNowMs() async {
    try {
      final o = await watchServerOffset().first.timeout(const Duration(seconds: 5));
      return DateTime.now().millisecondsSinceEpoch + o;
    } catch (_) {
      return DateTime.now().millisecondsSinceEpoch;
    }
  }

  /// The database address and web API key the board needs (cloud-config).
  ({String dbUrl, String apiKey}) cloudSettings() {
    final o = Firebase.app().options;
    var url = _db.databaseURL ?? o.databaseURL;
    url ??= 'https://${o.projectId}-default-rtdb.firebaseio.com';
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    return (dbUrl: url, apiKey: o.apiKey);
  }

  /// Creates a sign-in account just for this board, with a random
  /// password, through a second hidden Firebase connection so the owner
  /// stays signed in on this phone. The password is not stored anywhere.
  Future<BoardAccount> createBoardAccount(String boardId) async {
    final rnd = Random.secure();
    const letters = 'abcdefghijkmnopqrstuvwxyz23456789';
    const pwChars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789-_.';
    String pick(String from, int n) =>
        List.generate(n, (_) => from[rnd.nextInt(from.length)]).join();
    final email = '$boardId.${pick(letters, 6)}@board.invalid';
    final password = pick(pwChars, 24);
    final app = await Firebase.initializeApp(
      name: 'board-setup-${DateTime.now().millisecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      final cred = await auth.createUserWithEmailAndPassword(email: email, password: password);
      final uid = cred.user!.uid;
      await auth.signOut();
      return BoardAccount(uid: uid, email: email, password: password);
    } finally {
      try {
        await app.delete();
      } catch (_) {}
    }
  }

  /// Links the account to its floor (for the rules) and writes the record.
  /// Must come before the board signs in, so the rules let it in.
  Future<void> register({
    required String boardId,
    required int home,
    required int floor,
    required String name,
    required String accountUid,
  }) async {
    await _account(accountUid).set({
      'home': '$home',
      'floor': '$floor',
      'boardId': boardId,
    });
    await _board(boardId).update({
      'home': home,
      'floor': floor,
      'name': name.trim(),
      'account': accountUid,
      'created': ServerValue.timestamp,
      'cmd': 'none',
    });
  }

  /// Puts the record back as it was before a setup that was not finished.
  Future<void> undoRegister({required String boardId, required String accountUid, Board? before}) async {
    try {
      await _account(accountUid).remove();
    } catch (_) {}
    try {
      if (before == null) {
        await _board(boardId).remove();
      } else {
        await _board(boardId).update({
          'home': before.home,
          'floor': before.floor,
          'name': before.name,
          'account': before.account,
        });
      }
    } catch (_) {}
  }

  /// Removes the sign-in link of an old account (after a new setup).
  Future<void> dropAccount(String uid) => _account(uid).remove();

  /// Moves the board to another home or floor in the database.
  Future<void> move(Board b, int home, int floor) async {
    if (b.account != null) {
      await _account(b.account!).update({'home': '$home', 'floor': '$floor'});
    }
    await _board(b.id).update({'home': home, 'floor': floor});
  }

  Future<void> rename(Board b, String name) => _board(b.id).child('name').set(name.trim());

  /// Sends a command: "none" first, then the command, like the lamps.
  Future<void> send(Board b, BoardCommand c) async {
    final ref = _board(b.id).child('cmd');
    await ref.set('none');
    await ref.set(c.wire);
  }

  /// Deletes the record and the account link. The board can no longer
  /// write to the database.
  Future<void> remove(Board b) async {
    if (b.account != null) {
      try {
        await _account(b.account!).remove();
      } catch (_) {}
    }
    await _board(b.id).remove();
  }
}

/// Live board list with server time, refreshed every 20 s so "offline"
/// shows up without any database change.
class BoardMonitor extends ChangeNotifier {
  BoardMonitor(this.repo, {Duration? tick = const Duration(seconds: 20)}) {
    _sub = repo.watchBoards().listen((b) {
      boards = b;
      loaded = true;
      notifyListeners();
    }, onError: (_) {
      loaded = true;
      notifyListeners();
    });
    _offSub = repo.watchServerOffset().listen((o) {
      _offset = o;
      notifyListeners();
    }, onError: (_) {});
    if (tick != null) _tick = Timer.periodic(tick, (_) => notifyListeners());
  }

  final BoardRepository repo;
  List<Board> boards = const [];
  bool loaded = false;
  int _offset = 0;
  StreamSubscription<List<Board>>? _sub;
  StreamSubscription<int>? _offSub;
  Timer? _tick;

  int get serverNowMs => DateTime.now().millisecondsSinceEpoch + _offset;

  bool isOnline(Board b) => b.onlineAt(serverNowMs);

  List<Board> ofHome(int home) => [for (final b in boards) if (b.home == home) b];

  /// Null when the floor has no board record.
  FloorBoardStatus? floorStatus(int home, int floor) {
    final list = [for (final b in boards) if (b.home == home && b.floor == floor) b];
    if (list.isEmpty) return null;
    final now = serverNowMs;
    int? last;
    for (final b in list) {
      if (b.lastSeen != null && (last == null || b.lastSeen! > last)) last = b.lastSeen;
    }
    return FloorBoardStatus(
      online: list.any((b) => b.onlineAt(now)),
      lastSeen: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _offSub?.cancel();
    _tick?.cancel();
    super.dispose();
  }
}
