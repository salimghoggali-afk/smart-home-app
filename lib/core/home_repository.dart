import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import '../core/i18n.dart';
import 'user_access.dart';

/// Room types offered in the configuration.
const roomTypes = <String>[
  'living room',
  'bedroom',
  'kitchen',
  'dining room',
  'bathroom',
  'toilet',
  'office',
  'hall',
  'corridor',
  'stairs',
  'balcony',
  'garage',
  'garden',
  'entrance',
];

/// A real lamp, stored in its floor's `lamps` list. Every lamp is a dimmer
/// (since v1.8; `mode` is still written as "dimmer" for the board, not read).
///
/// The app writes `order` ("none", then 0 to 100) and `locked` ("none", then
/// true or false). The board writes `state` (0 to 100) and `lockstate`.
class Lamp {
  Lamp({
    required this.index,
    required this.name,
    this.state = 0,
    this.order,
    this.locked,
    this.lockstate = false,
  });

  /// Place in the floor's list, from 0. Rooms refer to it as `index + 1`.
  final int index;
  final String name;
  final int state;
  final Object? order;
  final Object? locked;
  final bool lockstate;

  int get position => index + 1;
  bool get isOn => state > 0;

  /// The level the app last asked for, when the board has not reached it yet.
  int? get pendingLevel {
    final o = order;
    if (o is num && o.round() != state) return o.round();
    return null;
  }

  /// The lock the app last asked for, when the board has not confirmed it.
  bool? get pendingLock {
    final l = locked;
    if (l is bool && l != lockstate) return l;
    return null;
  }
}

/// A room. Holds only references (`position`, from 1) to its floor's lamps,
/// and may hold one level of sub-rooms.
class Room {
  Room({
    required this.id,
    required this.name,
    required this.type,
    this.index = 0,
    this.subIndex,
    List<int>? lampPositions,
    List<Room>? subRooms,
  })  : lampPositions = lampPositions ?? [],
        subRooms = subRooms ?? [];

  /// Stable id on this phone, for example "0/1/2" (home/floor/room).
  final String id;
  final String name;
  final String type;
  final int index;
  final int? subIndex;
  final List<int> lampPositions;
  final List<Room> subRooms;

  bool get isSub => subIndex != null;
}

class Floor {
  Floor({
    required this.id,
    required this.name,
    this.index = 0,
    this.order = 0,
    this.simulatorState,
    this.simulatorOrder,
    this.partlyShown = false,
    List<Room>? rooms,
    List<Lamp>? lamps,
  })  : rooms = rooms ?? [],
        lamps = lamps ?? [];

  final String id;
  final String name;
  final int index;
  final int order;

  /// The presence simulator answer of this floor's board
  /// (floors/{f}/simulatorState, APP_SPEC v1.1). Null when no board wrote it.
  final bool? simulatorState;

  /// The presence simulator order of this floor (v2.3,
  /// floors/{f}/simulatorOrder): the app writes "none", then true or false;
  /// the floor's board answers in [simulatorState].
  final Object? simulatorOrder;

  /// True when the board says the simulator runs on this floor.
  bool get simulatorOn => simulatorState == true;

  /// The order the app last sent, while the board has not answered it.
  bool? get simulatorPending {
    final o = simulatorOrder;
    if (o is bool && o != simulatorOn) return o;
    return null;
  }

  /// True when this phone shows only some rooms of the floor ("Shown on
  /// this phone"). The wall switch locks then stay read-only, so a phone
  /// that sees part of a floor cannot lock switches for the whole floor.
  final bool partlyShown;
  final List<Room> rooms;

  /// The floor's lamps that are not removed.
  final List<Lamp> lamps;

  Lamp? lampAt(int position) {
    for (final l in lamps) {
      if (l.position == position) return l;
    }
    return null;
  }

  /// The lamps of a room (not its sub-rooms).
  List<Lamp> lampsOf(Room r) => [for (final p in r.lampPositions) ?lampAt(p)];

  /// The lamps of a room and its sub-rooms.
  List<Lamp> allLampsOf(Room r) => [
        ...lampsOf(r),
        for (final s in r.subRooms) ...lampsOf(s),
      ];

  /// Every room and sub-room of the floor.
  List<Room> get allRooms => [for (final r in rooms) ...[r, ...r.subRooms]];

  /// The room (or sub-room) that holds the lamp, if any.
  Room? roomOf(Lamp lamp) {
    for (final r in allRooms) {
      if (r.lampPositions.contains(lamp.position)) return r;
    }
    return null;
  }

  /// The floor with only the rooms that [keep] accepts, and only their
  /// lamps. Marked [partlyShown] when a room was left out.
  Floor onlyRooms(bool Function(Room) keep) {
    final kept = [for (final r in rooms) if (keep(r)) r];
    final used = {
      for (final r in kept) ...[
        ...r.lampPositions,
        for (final s in r.subRooms) ...s.lampPositions,
      ],
    };
    return Floor(
      id: id,
      name: name,
      index: index,
      order: order,
      simulatorState: simulatorState,
      simulatorOrder: simulatorOrder,
      partlyShown: partlyShown || kept.length < rooms.length,
      rooms: kept,
      lamps: [for (final l in lamps) if (used.contains(l.position)) l],
    );
  }

  /// Lamps that no room refers to.
  List<Lamp> get freeLamps {
    final used = <int>{
      for (final r in rooms) ...[
        ...r.lampPositions,
        for (final s in r.subRooms) ...s.lampPositions,
      ],
    };
    return [for (final l in lamps) if (!used.contains(l.position)) l];
  }
}

class Home {
  Home({
    required this.id,
    required this.name,
    required this.floors,
    this.index = 0,
    this.simulatorOrder,
    this.simulatorState = false,
    this.partOnly = false,
  });
  final String id;
  final String name;
  final int index;
  final List<Floor> floors;

  /// True for a user who got only some floors of this home (v2.3): they
  /// cannot rename the home itself.
  final bool partOnly;

  /// Before v2.3 (not written any more): the app wrote one `simulatorOrder` per home
  /// ("none", then true or false); each floor's board answers in its
  /// floor's `simulatorState`. The home-level `simulatorState` is only read
  /// for older boards that wrote it there.
  final Object? simulatorOrder;
  final bool simulatorState;

  /// The same home with other floors (used by the per-phone filter).
  Home withFloors(List<Floor> f) => Home(
        id: id,
        name: name,
        floors: f,
        index: index,
        simulatorOrder: simulatorOrder,
        simulatorState: simulatorState,
        partOnly: partOnly,
      );

  Home asPartOnly() => Home(
        id: id,
        name: name,
        floors: floors,
        index: index,
        simulatorOrder: simulatorOrder,
        simulatorState: simulatorState,
        partOnly: true,
      );

  int get roomCount => floors.fold(0, (n, f) => n + f.rooms.length);
  int get lampCount => floors.fold(0, (n, f) => n + f.lamps.length);
}

/// Reads and writes the homes in the Realtime Database.
///
/// Layout (lists, so the board can find things by number; items are never
/// deleted, only marked `archived: true`, so numbers never move):
///   homes/{h}: name, createdAt, createdBy
///   homes/{h}/floors/{f}: name, simulatorOrder (app), simulatorState (the
///     floor's board)
///   homes/{h}/floors/{f}/lamps/{l}: name, order, state, locked, lockstate, mode
///   homes/{h}/floors/{f}/rooms/{r}: name, type, lamps/{i}/position
///   homes/{h}/floors/{f}/rooms/{r}/rooms/{s}: name, type, lamps/{i}/position
class HomeRepository {
  HomeRepository({FirebaseDatabase? db}) : _dbOverride = db;
  final FirebaseDatabase? _dbOverride;
  FirebaseDatabase get _db => _dbOverride ?? FirebaseDatabase.instance;

  DatabaseReference get _homes => _db.ref('homes');
  DatabaseReference _home(int h) => _homes.child('$h');
  DatabaseReference _floor(int h, int f) => _home(h).child('floors/$f');
  DatabaseReference _lamp(int h, int f, int l) => _floor(h, f).child('lamps/$l');
  DatabaseReference _room(int h, int f, Room r) => r.isSub
      ? _floor(h, f).child('rooms/${r.index}/rooms/${r.subIndex}')
      : _floor(h, f).child('rooms/${r.index}');

  /// The uid of a user made by the owner (v2.2). When set, the app sees
  /// only the homes, floors and rooms the owner gave this user
  /// (`access/{uid}`), with the user's own names (`users/{uid}/labels`), and
  /// renaming saves the user's own names. Null for the owner.
  String? userScope;

  /// All homes that are not removed, live (for a user: only theirs).
  Stream<List<Home>> watchHomes() {
    final uid = userScope;
    if (uid != null) return _watchScoped(uid);
    return _homes.onValue.map((e) => parseHomes(e.snapshot.value));
  }

  /// A user's homes. The rules do not let a user read the whole `homes`
  /// list, so each given home is read on its own; with only some floors,
  /// the home's name and each given floor are read on their own (v2.3).
  Stream<List<Home>> _watchScoped(String uid) {
    late final StreamController<List<Home>> out;
    StreamSubscription<DatabaseEvent>? accessSub, labelsSub;
    // One listener per database path, with its last value.
    final subs = <String, StreamSubscription<DatabaseEvent>>{};
    final values = <String, Object?>{};
    var grants = <int, HomeGrant>{};
    var labels = Labels.empty;
    var gotAccess = false, gotLabels = false;

    List<String> pathsOf(int h, HomeGrant g) => g.all
        ? ['homes/$h']
        : ['homes/$h/name', 'homes/$h/archived', for (final f in g.floors) 'homes/$h/floors/$f'];

    void emit() {
      if (!gotAccess || !gotLabels || out.isClosed) return;
      final needed = [for (final e in grants.entries) ...pathsOf(e.key, e.value)];
      // Wait until every path answered once.
      if (needed.any((p) => !values.containsKey(p))) return;
      final homes = <Home>[];
      for (final h in grants.keys.toList()..sort()) {
        final g = grants[h]!;
        Object? m;
        if (g.all) {
          m = values['homes/$h'];
        } else {
          final name = values['homes/$h/name'];
          if (name == null) continue; // the home does not exist
          m = {
            'name': name,
            'archived': values['homes/$h/archived'],
            'floors': {
              for (final f in g.floors)
                if (values['homes/$h/floors/$f'] is Map) '$f': values['homes/$h/floors/$f'],
            },
          };
        }
        if (m is! Map || _archived(m)) continue;
        homes.add(labels.apply(g.apply(parseHome(h, m))));
      }
      out.add(homes);
    }

    void onAccess(Object? value) {
      grants = AppUser.parseGrants(value);
      gotAccess = true;
      final needed = {for (final e in grants.entries) ...pathsOf(e.key, e.value)};
      for (final p in subs.keys.toList()) {
        if (!needed.contains(p)) {
          subs.remove(p)?.cancel();
          values.remove(p);
        }
      }
      for (final p in needed) {
        subs[p] ??= _db.ref(p).onValue.listen(
          (e) {
            values[p] = e.snapshot.value;
            emit();
          },
          onError: (_) {
            values[p] = null;
            emit();
          },
        );
      }
      emit();
    }

    out = StreamController<List<Home>>(
      onListen: () {
        accessSub = _db.ref('access/$uid').onValue.listen(
            (e) => onAccess(e.snapshot.value),
            onError: out.addError);
        labelsSub = _db.ref('users/$uid/labels').onValue.listen((e) {
          labels = Labels.parse(e.snapshot.value);
          gotLabels = true;
          emit();
        }, onError: (_) {
          gotLabels = true;
          emit();
        });
      },
      onCancel: () async {
        await accessSub?.cancel();
        await labelsSub?.cancel();
        for (final s in subs.values) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return out.stream;
  }

  /// Saves a user's own name for something (see [Labels]).
  Future<void> _label(String key, String name) =>
      _db.ref('users/$userScope/labels/$key').set(name.trim());

  /// The next free number in a list.
  Future<int> _next(DatabaseReference list) async {
    final s = await list.orderByKey().limitToLast(1).get();
    var n = 0;
    for (final c in s.children) {
      final k = int.tryParse(c.key ?? '');
      if (k != null && k + 1 > n) n = k + 1;
    }
    return n;
  }

  Future<int> createHome(String name, String uid, {List<String> floors = const []}) async {
    final h = await _next(_homes);
    await _home(h).set({
      'name': name.trim(),
      'createdAt': ServerValue.timestamp,
      'createdBy': uid,
      if (floors.isNotEmpty)
        'floors': {
          for (var i = 0; i < floors.length; i++)
            '$i': {'name': floors[i], 'simulatorOrder': 'none'},
        },
    });
    return h;
  }

  Future<void> renameHome(int h, String name) => userScope != null
      ? _label(Labels.homeKey(h), name)
      : _home(h).child('name').set(name.trim());

  Future<void> archiveHome(int h) => _home(h).child('archived').set(true);

  Future<void> addFloor(int h, String name) async {
    final list = _home(h).child('floors');
    final f = await _next(list);
    await list.child('$f').set({'name': name.trim(), 'simulatorOrder': 'none'});
  }

  Future<void> renameFloor(int h, int f, String name) => userScope != null
      ? _label(Labels.floorKey(h, f), name)
      : _floor(h, f).child('name').set(name.trim());

  Future<void> archiveFloor(int h, Floor floor) async {
    await _turnOff(h, floor.index, floor.lamps);
    await _floor(h, floor.index).child('archived').set(true);
  }

  Future<void> addRoom(int h, int f, String name, String type, {Room? parent}) async {
    final list = parent == null
        ? _floor(h, f).child('rooms')
        : _floor(h, f).child('rooms/${parent.index}/rooms');
    final r = await _next(list);
    await list.child('$r').set({'name': name.trim(), 'type': type});
  }

  Future<void> updateRoom(int h, int f, Room r, String name, String type) =>
      userScope != null
          ? _label(Labels.roomKey(h, f, r), name)
          : _room(h, f, r).update({'name': name.trim(), 'type': type});

  /// Removes a room: its lamps are turned off and marked removed too.
  Future<void> archiveRoom(int h, Floor floor, Room r) async {
    final lamps = floor.allLampsOf(r);
    await _turnOff(h, floor.index, lamps);
    for (final l in lamps) {
      await _lamp(h, floor.index, l.index).child('archived').set(true);
    }
    await _room(h, floor.index, r).child('archived').set(true);
  }

  static Map<String, Object> _newLamp(String name) => {
        'name': name.trim(),
        'order': 'none',
        'state': 0,
        'locked': 'none',
        'lockstate': false,
        'mode': 'dimmer',
      };

  /// Adds a new lamp to the floor's list and puts it in the room.
  Future<void> addLamp(int h, Floor floor, Room r, String name) async {
    final list = _floor(h, floor.index).child('lamps');
    final l = await _next(list);
    await list.child('$l').set(_newLamp(name));
    await _setRoomLamps(h, floor.index, r, [...r.lampPositions, l + 1]);
  }

  /// Adds [count] lamps to the floor's list, in no room yet, named
  /// "Lamp n" by their number on the floor.
  Future<void> addFloorLamps(int h, int f, int count) async {
    final list = _floor(h, f).child('lamps');
    final first = await _next(list);
    await list.update({
      for (var i = first; i < first + count; i++) '$i': _newLamp(tr('Lamp {a}', {'a': i + 1})),
    });
  }

  /// Sets exactly which floor lamps (by position, from 1) belong to [room].
  /// A lamp taken from another room of the same floor leaves that room, so
  /// each lamp is in one room at most.
  Future<void> setRoomLamps(int h, Floor floor, Room room, List<int> positions) async {
    final chosen = positions.toSet();
    for (final r in floor.allRooms) {
      if (r.id == room.id) continue;
      final keep = [for (final p in r.lampPositions) if (!chosen.contains(p)) p];
      if (keep.length != r.lampPositions.length) {
        await _setRoomLamps(h, floor.index, r, keep);
      }
    }
    await _setRoomLamps(h, floor.index, room, positions);
  }

  /// Takes a lamp out of a room. The lamp stays on the floor, free for
  /// another room.
  Future<void> unassignLamp(int h, int f, Room r, Lamp lamp) => _setRoomLamps(
      h, f, r, [for (final p in r.lampPositions) if (p != lamp.position) p]);

  /// Puts a lamp that is already on the floor into the room.
  Future<void> assignLamp(int h, int f, Room r, Lamp lamp) =>
      _setRoomLamps(h, f, r, [...r.lampPositions, lamp.position]);

  Future<void> renameLamp(int h, int f, Lamp lamp, String name) => userScope != null
      ? _label(Labels.lampKey(h, f, lamp.index), name)
      : _lamp(h, f, lamp.index).child('name').set(name.trim());

  /// Turns the lamp off, takes it out of every room and marks it removed.
  Future<void> archiveLamp(int h, Floor floor, Lamp lamp) async {
    await _turnOff(h, floor.index, [lamp]);
    for (final r in floor.allRooms) {
      if (r.lampPositions.contains(lamp.position)) {
        await _setRoomLamps(h, floor.index, r,
            [for (final p in r.lampPositions) if (p != lamp.position) p]);
      }
    }
    await _lamp(h, floor.index, lamp.index).child('archived').set(true);
  }

  Future<void> _setRoomLamps(int h, int f, Room r, List<int> positions) =>
      _room(h, f, r).child('lamps').set({
        for (var i = 0; i < positions.length; i++) '$i': {'position': positions[i]},
      });

  Future<void> _turnOff(int h, int f, List<Lamp> lamps) async {
    for (final l in lamps) {
      if (l.isOn || (l.order is num && l.order != 0)) {
        try {
          await setLevel(h, f, l, 0);
        } catch (_) {}
      }
    }
  }

  // ----- Control -----

  /// Asks the board for a level: writes "none", then the number (0 to 100).
  Future<void> setLevel(int h, int f, Lamp lamp, int level) async {
    final ref = _lamp(h, f, lamp.index).child('order');
    await ref.set('none');
    await ref.set(level.clamp(0, 100));
  }

  /// Asks a floor's board to start (true) or stop (false) its presence
  /// simulator (v2.3): writes "none", then the boolean, in
  /// floors/{f}/simulatorOrder.
  Future<void> setFloorSimulator(int h, int f, bool on) async {
    final ref = _floor(h, f).child('simulatorOrder');
    await ref.set('none');
    await ref.set(on);
  }

  /// The master button: the same order to each floor, in its own field.
  Future<void> setSimulator(int h, Iterable<int> floors, bool on) async {
    await Future.wait([for (final f in floors) setFloorSimulator(h, f, on)]);
  }

  /// Asks the board to ignore (true) or obey (false) the wall switch.
  Future<void> setLocked(int h, int f, Lamp lamp, bool locked) async {
    final ref = _lamp(h, f, lamp.index).child('locked');
    await ref.set('none');
    await ref.set(locked);
  }

  // ----- Reading -----

  /// Reads a Firebase list, which comes back as a List (with gaps as null)
  /// or as a Map with number keys.
  static List<(int, Map)> _items(Object? raw) {
    final out = <(int, Map)>[];
    if (raw is List) {
      for (var i = 0; i < raw.length; i++) {
        final v = raw[i];
        if (v is Map) out.add((i, v));
      }
    } else if (raw is Map) {
      raw.forEach((k, v) {
        final i = int.tryParse(k.toString());
        if (i != null && v is Map) out.add((i, v));
      });
      out.sort((a, b) => a.$1.compareTo(b.$1));
    }
    return out;
  }

  static bool _archived(Map m) => m['archived'] == true;

  static int _level(Object? v) {
    if (v is num) return v.round().clamp(0, 100);
    if (v is String) {
      if (v == 'on') return 100;
      return (num.tryParse(v)?.round() ?? 0).clamp(0, 100);
    }
    if (v == true) return 100;
    return 0;
  }

  static List<Home> parseHomes(Object? raw) => [
        for (final (h, m) in _items(raw))
          if (!_archived(m)) parseHome(h, m),
      ];

  static Home parseHome(int h, Map m) {
    final floors = <Floor>[];
    for (final (f, fv) in _items(m['floors'])) {
      if (_archived(fv)) continue;
      final lamps = <Lamp>[
        for (final (l, lv) in _items(fv['lamps']))
          if (!_archived(lv))
            Lamp(
              index: l,
              name: (lv['name'] ?? tr('Lamp {a}', {'a': l + 1})).toString(),
              state: _level(lv['state']),
              order: lv['order'],
              locked: lv['locked'],
              lockstate: lv['lockstate'] == true,
            ),
      ];
      final live = {for (final l in lamps) l.position};
      List<int> refs(Map rv) => [
            for (final (_, x) in _items(rv['lamps']))
              if (x['position'] is num && live.contains((x['position'] as num).toInt()))
                (x['position'] as num).toInt(),
          ];
      final rooms = <Room>[];
      for (final (r, rv) in _items(fv['rooms'])) {
        if (_archived(rv)) continue;
        rooms.add(Room(
          id: '$h/$f/$r',
          name: (rv['name'] ?? tr('Room {a}', {'a': r + 1})).toString(),
          type: (rv['type'] ?? 'living room').toString(),
          index: r,
          lampPositions: refs(rv),
          subRooms: [
            for (final (s, sv) in _items(rv['rooms']))
              if (!_archived(sv))
                Room(
                  id: '$h/$f/$r/$s',
                  name: (sv['name'] ?? tr('Room {a}', {'a': s + 1})).toString(),
                  type: (sv['type'] ?? 'living room').toString(),
                  index: r,
                  subIndex: s,
                  lampPositions: refs(sv),
                ),
          ],
        ));
      }
      floors.add(Floor(
        id: '$h/$f',
        name: (fv['name'] ?? (f == 0 ? tr('Ground floor') : tr('Floor {f}', {'f': f}))).toString(),
        index: f,
        order: f,
        simulatorState: fv['simulatorState'] is bool ? fv['simulatorState'] as bool : null,
        simulatorOrder: fv['simulatorOrder'],
        rooms: rooms,
        lamps: lamps,
      ));
    }
    return Home(
      id: '$h',
      index: h,
      name: (m['name'] ?? tr('Home {a}', {'a': h + 1})).toString(),
      floors: floors,
      simulatorOrder: m['simulatorOrder'],
      simulatorState: m['simulatorState'] == true,
    );
  }
}
