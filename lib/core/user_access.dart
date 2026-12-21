import 'home_repository.dart';

/// What the owner gave one user in one home.
///
/// Stored at `access/{uid}/{h}` (v2.3, floors only):
///   - `{all: true}`: the whole home, with floors added later;
///   - otherwise `floors/{f}: true` for each floor given.
/// Room choices written by v2.2 are ignored.
///
/// The Firebase rules let a user read and control only these floors; with
/// some floors only, the user also reads the home's name.
class HomeGrant {
  const HomeGrant({this.all = false, this.floors = const {}});

  /// The whole home.
  const HomeGrant.whole() : this(all: true);

  final bool all;
  final Set<int> floors;

  bool get isEmpty => !all && floors.isEmpty;

  bool hasFloor(int f) => all || floors.contains(f);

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
    return HomeGrant(floors: _keys(raw['floors']));
  }

  /// The value to write, or null when nothing is given (remove the node).
  Object? toJson() {
    if (all) return {'all': true};
    if (isEmpty) return null;
    return {
      'floors': {for (final f in floors) '$f': true},
    };
  }

  HomeGrant withFloor(int f, bool on) {
    final fl = {...floors};
    on ? fl.add(f) : fl.remove(f);
    return HomeGrant(floors: fl);
  }

  /// The home as the user may see it: only the given floors. A user with
  /// some floors only gets [Home.partOnly].
  Home apply(Home h) {
    if (all) return h;
    return h.withFloors([for (final f in h.floors) if (floors.contains(f.index)) f]).asPartOnly();
  }
}

/// A user's own names ("Names" in a user's Settings). They change only what
/// this user sees, never the owner's names. Stored at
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

  /// Only the home's name (when the whole home is the user's) and the
  /// floors' names can be the user's own (v2.3).
  Home apply(Home h) {
    if (map.isEmpty) return h;
    final floors = [
      for (final f in h.floors)
        Floor(
          id: f.id,
          name: map[floorKey(h.index, f.index)] ?? f.name,
          index: f.index,
          order: f.order,
          simulatorState: f.simulatorState,
          simulatorOrder: f.simulatorOrder,
          partlyShown: f.partlyShown,
          rooms: f.rooms,
          lamps: f.lamps,
        ),
    ];
    return Home(
      id: h.id,
      name: h.partOnly ? h.name : (map[homeKey(h.index)] ?? h.name),
      floors: floors,
      index: h.index,
      simulatorOrder: h.simulatorOrder,
      simulatorState: h.simulatorState,
      partOnly: h.partOnly,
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
