import 'home_repository.dart';

/// What the owner gave one user in one home (v2.2).
///
/// Stored at `access/{uid}/{h}`:
///   - `{all: true}`: the whole home, with floors and rooms added later;
///   - otherwise `floors/{f}: true` (a whole floor, with rooms added later)
///     and `rooms/{f}/{r}: true` (one room with its sub-rooms and lamps).
///
/// The Firebase rules only let a user read and control the homes listed
/// under their `access`; floors and rooms are left out by the app.
class HomeGrant {
  const HomeGrant({this.all = false, this.floors = const {}, this.rooms = const {}});

  /// The whole home.
  const HomeGrant.whole() : this(all: true);

  final bool all;
  final Set<int> floors;

  /// Floor number → room numbers.
  final Map<int, Set<int>> rooms;

  bool get isEmpty => !all && floors.isEmpty && rooms.values.every((r) => r.isEmpty);

  bool hasFloor(int f) => all || floors.contains(f);
  bool hasRoom(int f, int r) => hasFloor(f) || (rooms[f]?.contains(r) ?? false);

  static Set<int> _keys(Object? raw) {
    final out = <int>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        final i = int.tryParse(k.toString());
        if (i != null && v == true) out.add(i);
      });
    } else if (raw is List) {
      for (var i = 0; i < raw.length; i++) {
        if (raw[i] == true) out.add(i);
      }
    }
    return out;
  }

  static HomeGrant parse(Object? raw) {
    if (raw == true) return const HomeGrant.whole();
    if (raw is! Map) return const HomeGrant();
    if (raw['all'] == true) return const HomeGrant.whole();
    final rooms = <int, Set<int>>{};
    final r = raw['rooms'];
    void add(int f, Object? v) {
      final set = _keys(v);
      if (set.isNotEmpty) rooms[f] = set;
    }
    if (r is Map) {
      r.forEach((k, v) {
        final f = int.tryParse(k.toString());
        if (f != null) add(f, v);
      });
    } else if (r is List) {
      for (var f = 0; f < r.length; f++) {
        add(f, r[f]);
      }
    }
    return HomeGrant(floors: _keys(raw['floors']), rooms: rooms);
  }

  /// The value to write, or null when nothing is given (remove the node).
  Object? toJson() {
    if (all) return {'all': true};
    if (isEmpty) return null;
    return {
      if (floors.isNotEmpty) 'floors': {for (final f in floors) '$f': true},
      if (rooms.values.any((r) => r.isNotEmpty))
        'rooms': {
          for (final e in rooms.entries)
            if (e.value.isNotEmpty) '${e.key}': {for (final r in e.value) '$r': true},
        },
    };
  }

  HomeGrant withFloor(int f, bool on) {
    final fl = {...floors};
    on ? fl.add(f) : fl.remove(f);
    final rm = {for (final e in rooms.entries) e.key: {...e.value}};
    if (on) rm.remove(f); // the whole floor covers its rooms
    return HomeGrant(floors: fl, rooms: rm);
  }

  HomeGrant withRoom(int f, int r, bool on) {
    final rm = {for (final e in rooms.entries) e.key: {...e.value}};
    final set = rm.putIfAbsent(f, () => <int>{});
    on ? set.add(r) : set.remove(r);
    if (set.isEmpty) rm.remove(f);
    return HomeGrant(floors: floors, rooms: rm);
  }

  /// The home as the user may see it. Floors with nothing given are left
  /// out; a floor with only some rooms is marked [Floor.partlyShown], so its
  /// wall switch locks and the presence simulator stay hidden there.
  Home apply(Home h) {
    if (all) return h;
    final out = <Floor>[];
    for (final f in h.floors) {
      if (floors.contains(f.index)) {
        out.add(f);
        continue;
      }
      final given = rooms[f.index];
      if (given == null || given.isEmpty) continue;
      out.add(f.onlyRooms((r) => given.contains(r.index)));
    }
    return h.withFloors(out);
  }
}

/// A user's own names for things ("Names" in a user's Settings). They change
/// only what this user sees, never the owner's names. Stored at
/// `users/{uid}/labels/{key}`.
class Labels {
  const Labels(this.map);
  static const empty = Labels({});

  final Map<String, String> map;

  static Labels parse(Object? raw) {
    if (raw is! Map) return empty;
    return Labels({
      for (final e in raw.entries)
        if (e.value is String && (e.value as String).trim().isNotEmpty)
          e.key.toString(): (e.value as String).trim(),
    });
  }

  static String homeKey(int h) => 'h$h';
  static String floorKey(int h, int f) => 'h${h}f$f';
  static String roomKey(int h, int f, Room r) =>
      r.isSub ? 'h${h}f${f}r${r.index}s${r.subIndex}' : 'h${h}f${f}r${r.index}';
  static String lampKey(int h, int f, int l) => 'h${h}f${f}l$l';

  Home apply(Home h) {
    if (map.isEmpty) return h;
    String n(String key, String name) => map[key] ?? name;
    Room room(int f, Room r) => Room(
          id: r.id,
          name: n(roomKey(h.index, f, r), r.name),
          type: r.type,
          index: r.index,
          subIndex: r.subIndex,
          lampPositions: r.lampPositions,
          subRooms: [for (final s in r.subRooms) room(f, s)],
        );
    final floors = [
      for (final f in h.floors)
        Floor(
          id: f.id,
          name: n(floorKey(h.index, f.index), f.name),
          index: f.index,
          order: f.order,
          simulatorState: f.simulatorState,
          partlyShown: f.partlyShown,
          rooms: [for (final r in f.rooms) room(f.index, r)],
          lamps: [
            for (final l in f.lamps)
              Lamp(
                index: l.index,
                name: n(lampKey(h.index, f.index, l.index), l.name),
                state: l.state,
                order: l.order,
                locked: l.locked,
                lockstate: l.lockstate,
              ),
          ],
        ),
    ];
    return Home(
      id: h.id,
      name: n(homeKey(h.index), h.name),
      floors: floors,
      index: h.index,
      simulatorOrder: h.simulatorOrder,
      simulatorState: h.simulatorState,
    );
  }
}

/// A user made by the owner (Settings > Users).
class AppUser {
  AppUser({
    required this.uid,
    required this.email,
    this.name = '',
    this.active = true,
    Map<int, HomeGrant>? grants,
  }) : grants = grants ?? {};

  final String uid;
  final String email;
  final String name;

  /// False once the owner removed the user's access.
  final bool active;
  final Map<int, HomeGrant> grants;

  String get title => name.isNotEmpty ? name : email;

  static Map<int, HomeGrant> parseGrants(Object? raw) {
    final out = <int, HomeGrant>{};
    void add(int h, Object? v) {
      final g = HomeGrant.parse(v);
      if (!g.isEmpty) out[h] = g;
    }
    if (raw is Map) {
      raw.forEach((k, v) {
        final h = int.tryParse(k.toString());
        if (h != null) add(h, v);
      });
    } else if (raw is List) {
      for (var h = 0; h < raw.length; h++) {
        add(h, raw[h]);
      }
    }
    return out;
  }
}
