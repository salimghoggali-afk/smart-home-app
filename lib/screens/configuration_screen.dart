import 'package:material_ui/material_ui.dart';

import '../core/home_repository.dart';
import '../core/visibility_settings.dart';
import '../ui/room_icons.dart';
import '../core/i18n.dart';

/// Operator screen to create the homes, floors, rooms and lamps.
///
/// Nothing is ever deleted from Firebase: "Remove" marks the item
/// `archived: true`, so the numbers the board uses never move.
class ConfigurationScreen extends StatelessWidget {
  const ConfigurationScreen({super.key, required this.repo, required this.uid});

  final HomeRepository repo;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final vis = VisibilitySettings.instance;
    return ListenableBuilder(
      listenable: vis,
      builder: (context, _) => StreamBuilder<List<Home>>(
        stream: repo.watchHomes(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  tr('The database refused access. Check that the rules from the guide are published.'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final homes = snap.data;
          if (homes == null) return const Center(child: CircularProgressIndicator());
          final home = vis.pickAny(homes);
          return home == null
              ? _CreateHome(repo: repo, uid: uid)
              : _EditHome(repo: repo, uid: uid, home: home, homes: homes);
        },
      ),
    );
  }
}

Future<void> _run(BuildContext context, Future<void> Function() action,
    {String? done}) async {
  try {
    await action();
    if (done != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Could not save. Check the internet and the database rules.'))));
    }
  }
}

Future<String?> _askName(BuildContext context, String title, String initial,
    {String? label}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label ?? tr('Name')),
        onSubmitted: (v) => Navigator.pop(d, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('Save'))),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Remove'))),
        ],
      ),
    ) ==
    true;

String _floorName(int i) => i == 0 ? tr('Ground floor') : tr('Floor {i}', {'i': i});

/// "3 lamps" in the app's language (French uses the singular for 0 and 1).
String _plural(int n, String one, String many) =>
    '$n ${tr(n == 1 || (n == 0 && AppLanguage.code == 'fr') ? one : many)}';

class _CreateHome extends StatefulWidget {
  const _CreateHome({required this.repo, required this.uid, this.onDone});
  final HomeRepository repo;
  final String uid;
  final VoidCallback? onDone;

  @override
  State<_CreateHome> createState() => _CreateHomeState();
}

class _CreateHomeState extends State<_CreateHome> {
  final _name = TextEditingController(text: tr('My home'));
  int _floors = 1;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _busy = true);
    await _run(context, () async {
      final h = await widget.repo.createHome(_name.text, widget.uid,
          floors: [for (var i = 0; i < _floors; i++) _floorName(i)]);
      await VisibilitySettings.instance.selectHome(h);
    }, done: tr('Home created. Now add the rooms and lamps.'));
    if (mounted) setState(() => _busy = false);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(tr('Create a home'),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
            tr('This saves the home in the Realtime Database of the linked project, under homes. You can rename everything later.'),
            style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 28),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              labelText: tr('Home name'), prefixIcon: Icon(Icons.home_outlined)),
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              const Icon(Icons.layers_outlined),
              const SizedBox(width: 16),
              Expanded(
                child: Text(tr('Number of floors'),
                    style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
              IconButton.filledTonal(
                onPressed: _floors > 1 ? () => setState(() => _floors--) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(
                width: 40,
                child: Text('$_floors', textAlign: TextAlign.center, style: text.titleLarge),
              ),
              IconButton.filledTonal(
                onPressed: _floors < 10 ? () => setState(() => _floors++) : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.add_home_outlined),
          label: Text(tr('Create home')),
        ),
      ],
    );
  }
}

class _EditHome extends StatelessWidget {
  const _EditHome({
    required this.repo,
    required this.uid,
    required this.home,
    required this.homes,
  });
  final HomeRepository repo;
  final String uid;
  final Home home;
  final List<Home> homes;

  Future<void> _homeMenu(BuildContext context, String v) async {
    switch (v) {
      case 'rename':
        final n = await _askName(context, tr('Rename home'), home.name);
        if (n != null && n.trim().isNotEmpty && context.mounted) {
          await _run(context, () => repo.renameHome(home.index, n));
        }
      case 'new':
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (c) => Scaffold(
            appBar: AppBar(title: Text(tr('New home'))),
            body: _CreateHome(
                repo: repo, uid: uid, onDone: () => Navigator.of(c).maybePop()),
          ),
        ));
      case 'remove':
        if (await _confirm(context, tr('Remove {name}?', {'name': home.name}),
                tr('It disappears from the app. Its data stays in Firebase, marked as removed.')) &&
            context.mounted) {
          await _run(context, () => repo.archiveHome(home.index), done: tr('Home removed.'));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Stack(children: [
      ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
        children: [
          if (homes.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final h in homes)
                  ChoiceChip(
                    avatar: const Icon(Icons.home_outlined, size: 18),
                    label: Text(h.name),
                    selected: h.index == home.index,
                    onSelected: (_) => VisibilitySettings.instance.selectHome(h.index),
                  ),
              ]),
            ),
          Card(
            color: scheme.primaryContainer,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              leading: Icon(Icons.home_rounded, color: scheme.onPrimaryContainer),
              title: Text(home.name,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer)),
              subtitle: Text(
                  tr('{a} · {b} · {c}\nFirebase: homes/{index}', {'a': _plural(home.floors.length, 'floor', 'floors'), 'b': _plural(home.roomCount, 'room', 'rooms'), 'c': _plural(home.lampCount, 'lamp', 'lamps'), 'index': home.index}),
                  style: TextStyle(color: scheme.onPrimaryContainer)),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                iconColor: scheme.onPrimaryContainer,
                onSelected: (v) => _homeMenu(context, v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rename', child: Text(tr('Rename home'))),
                  PopupMenuItem(value: 'new', child: Text(tr('Add another home'))),
                  PopupMenuItem(value: 'remove', child: Text(tr('Remove home'))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          for (final f in home.floors)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  initiallyExpanded: true,
                  shape: const Border(),
                  leading: const Icon(Icons.layers_outlined),
                  title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      tr('{a} · {b} · floors/{index}', {'a': _plural(f.rooms.length, 'room', 'rooms'), 'b': _plural(f.lamps.length, 'lamp', 'lamps'), 'index': f.index})),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'rename') {
                        final n = await _askName(context, tr('Rename floor'), f.name);
                        if (n != null && n.trim().isNotEmpty && context.mounted) {
                          await _run(context, () => repo.renameFloor(home.index, f.index, n));
                        }
                      } else if (v == 'remove') {
                        if (await _confirm(context, tr('Remove {name}?', {'name': f.name}),
                                tr('Its lamps are turned off, and the floor with its rooms disappears from the app.')) &&
                            context.mounted) {
                          await _run(context, () => repo.archiveFloor(home.index, f));
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                      PopupMenuItem(value: 'remove', child: Text(tr('Remove'))),
                    ],
                  ),
                  children: [
                    ListTile(
                      leading: const Icon(Icons.lightbulb_outline_rounded),
                      title: Text(tr('Lamps of this floor')),
                      subtitle: Text(tr('{a} · {length} in no room', {'a': _plural(f.lamps.length, 'lamp', 'lamps'), 'length': f.freeLamps.length})),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) =>
                            _FloorLamps(repo: repo, homeIndex: home.index, floorIndex: f.index),
                      )),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    for (final r in f.rooms)
                      ListTile(
                        leading: Icon(roomIcon(r.type)),
                        title: Text(r.name),
                        subtitle: Text([
                          roomTypeLabel(r.type),
                          _plural(f.allLampsOf(r).length, 'lamp', 'lamps'),
                          if (r.subRooms.isNotEmpty)
                            _plural(r.subRooms.length, 'sub-room', 'sub-rooms'),
                        ].join(' · ')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openRoom(context, repo, home.index, f.index, r.id),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () async {
                            final res = await _roomForm(context);
                            if (res != null && context.mounted) {
                              await _run(context,
                                  () => repo.addRoom(home.index, f.index, res.$1, res.$2),
                                  done: tr('Room added. Tap it to add lamps.'));
                            }
                          },
                          icon: const Icon(Icons.add_rounded),
                          label: Text(tr('Add room')),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (home.floors.isEmpty)
            Text(tr('No floors yet. Tap "Add floor".'), style: text.bodyMedium),
        ],
      ),
      Positioned(
        right: 20,
        bottom: 20,
        child: FloatingActionButton.extended(
          onPressed: () async {
            final n = await _askName(context, tr('New floor'), _floorName(home.floors.length));
            if (n != null && n.trim().isNotEmpty && context.mounted) {
              await _run(context, () => repo.addFloor(home.index, n), done: tr('Floor added.'));
            }
          },
          icon: const Icon(Icons.add_rounded),
          label: Text(tr('Add floor')),
        ),
      ),
    ]);
  }
}

void _openRoom(BuildContext context, HomeRepository repo, int h, int f, String roomId) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => _RoomEditor(repo: repo, homeIndex: h, floorIndex: f, roomId: roomId),
  ));
}

/// One room: its name and type, its lamps and its sub-rooms.
class _RoomEditor extends StatelessWidget {
  const _RoomEditor({
    required this.repo,
    required this.homeIndex,
    required this.floorIndex,
    required this.roomId,
  });
  final HomeRepository repo;
  final int homeIndex;
  final int floorIndex;
  final String roomId;

  static (Floor, Room)? _find(List<Home> homes, int h, int f, String id) {
    for (final home in homes) {
      if (home.index != h) continue;
      for (final floor in home.floors) {
        if (floor.index != f) continue;
        for (final r in floor.rooms) {
          if (r.id == id) return (floor, r);
          for (final s in r.subRooms) {
            if (s.id == id) return (floor, s);
          }
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Home>>(
      stream: repo.watchHomes(),
      builder: (context, snap) {
        final found = snap.data == null ? null : _find(snap.data!, homeIndex, floorIndex, roomId);
        if (found == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: snap.data == null
                  ? const CircularProgressIndicator()
                  : Text(tr('This room was removed.')),
            ),
          );
        }
        final (floor, room) = found;
        return Scaffold(
          appBar: AppBar(title: Text(room.name)),
          body: _body(context, floor, room),
        );
      },
    );
  }

  Widget _body(BuildContext context, Floor floor, Room room) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final lamps = floor.lampsOf(room);
    final free = floor.freeLamps;
    final path = room.isSub
        ? 'floors/${floor.index}/rooms/${room.index}/rooms/${room.subIndex}'
        : 'floors/${floor.index}/rooms/${room.index}';

    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
          child: Text(t, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(roomIcon(room.type), color: scheme.onPrimaryContainer),
            ),
            title: Text(room.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${roomTypeLabel(room.type)} · ${floor.name}\n$path'),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: tr('Edit name and type'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final res = await _roomForm(context, room: room);
                if (res != null && context.mounted) {
                  await _run(context,
                      () => repo.updateRoom(homeIndex, floorIndex, room, res.$1, res.$2));
                }
              },
            ),
          ),
        ),
        section(tr('Lamps')),
        if (lamps.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(tr('No lamps yet.'), style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
        for (final l in lamps)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.tungsten_outlined),
                title: Text(l.name),
                subtitle: Text(tr('Dimmer · lamp {position} (floors/{index}/lamps/{a})', {'position': l.position, 'index': floor.index, 'a': l.index})),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'rename') {
                      final n = await _askName(context, tr('Rename lamp'), l.name);
                      if (n != null && n.trim().isNotEmpty && context.mounted) {
                        await _run(context, () => repo.renameLamp(homeIndex, floorIndex, l, n));
                      }
                    } else if (v == 'out') {
                      await _run(context,
                          () => repo.unassignLamp(homeIndex, floorIndex, room, l),
                          done: tr('{name} is now free for another room.', {'name': l.name}));
                    } else if (v == 'remove') {
                      await _removeLamp(context, repo, homeIndex, floor, l);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                    PopupMenuItem(value: 'out', child: Text(tr('Take out of this room'))),
                    PopupMenuItem(value: 'remove', child: Text(tr('Remove lamp from the floor'))),
                  ],
                ),
              ),
            ),
          ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: floor.lamps.isEmpty
                ? null
                : () async {
                    final pick = await _chooseLamps(context, floor, room);
                    if (pick != null && context.mounted) {
                      await _run(context,
                          () => repo.setRoomLamps(homeIndex, floor, room, pick),
                          done: tr('Lamps of {name} saved.', {'name': room.name}));
                    }
                  },
            icon: const Icon(Icons.checklist_rounded),
            label: Text(tr('Choose lamps ({length} free)', {'length': free.length})),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () async {
              final n = await _askName(
                  context, tr('New lamp'), tr('Lamp {a}', {'a': floor.lamps.length + 1}),
                  label: tr('Lamp name'));
              if (n != null && context.mounted) {
                await _run(context,
                    () => repo.addLamp(homeIndex, floor, room,
                        n.trim().isEmpty ? tr('Lamp {a}', {'a': floor.lamps.length + 1}) : n),
                    done: tr('Lamp added to the floor and to this room.'));
              }
            },
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('New lamp')),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
              tr('Choose lamps: tick the floor lamps that belong to this room. A lamp ticked here leaves the room it was in.'),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ),
        if (!room.isSub) ...[
          section(tr('Sub-rooms')),
          for (final s in room.subRooms)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(roomIcon(s.type)),
                  title: Text(s.name),
                  subtitle: Text(
                      '${roomTypeLabel(s.type)} · ${_plural(floor.lampsOf(s).length, 'lamp', 'lamps')}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _openRoom(context, repo, homeIndex, floorIndex, s.id),
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final res = await _roomForm(context, sub: true);
                if (res != null && context.mounted) {
                  await _run(context,
                      () => repo.addRoom(homeIndex, floorIndex, res.$1, res.$2, parent: room),
                      done: tr('Sub-room added.'));
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Add sub-room')),
            ),
          ),
          Text(tr('A sub-room, like a bathroom inside a bedroom, is shown inside the same panel.'),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
        const SizedBox(height: 28),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
          onPressed: () async {
            if (await _confirm(context, tr('Remove {name}?', {'name': room.name}),
                    tr('Its lamps are turned off and the room disappears from the app.')) &&
                context.mounted) {
              await _run(context, () => repo.archiveRoom(homeIndex, floor, room));
              if (context.mounted) Navigator.of(context).maybePop();
            }
          },
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text(room.isSub ? tr('Remove sub-room') : tr('Remove room')),
        ),
      ],
    );
  }
}

Future<void> _removeLamp(
    BuildContext context, HomeRepository repo, int h, Floor floor, Lamp l) async {
  if (await _confirm(context, tr('Remove {name}?', {'name': l.name}),
          tr('The lamp is turned off, taken out of its room and disappears from the app. Its number ({position}) stays reserved for the board.', {'position': l.position})) &&
      context.mounted) {
    await _run(context, () => repo.archiveLamp(h, floor, l), done: tr('Lamp removed.'));
  }
}

/// Lets the operator tick which floor lamps belong to [room].
Future<List<int>?> _chooseLamps(BuildContext context, Floor floor, Room room) =>
    showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _LampChooser(floor: floor, room: room),
    );

class _LampChooser extends StatefulWidget {
  const _LampChooser({required this.floor, required this.room});
  final Floor floor;
  final Room room;

  @override
  State<_LampChooser> createState() => _LampChooserState();
}

class _LampChooserState extends State<_LampChooser> {
  late final List<int> _chosen = [...widget.room.lampPositions];
  bool _onlyFree = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final floor = widget.floor;
    final lamps = [
      for (final l in floor.lamps)
        if (!_onlyFree ||
            _chosen.contains(l.position) ||
            floor.roomOf(l) == null)
          l,
    ];
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
          child: Row(children: [
            Expanded(
              child: Text(tr('Lamps of {name}', {'name': widget.room.name}),
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(tr('{length} chosen', {'length': _chosen.length}), style: text.titleSmall),
          ]),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          title: Text(tr('Show only free lamps')),
          value: _onlyFree,
          onChanged: (v) => setState(() => _onlyFree = v),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(children: [
            for (final l in lamps)
              Builder(builder: (_) {
                final other = floor.roomOf(l);
                final inOther = other != null && other.id != widget.room.id;
                final on = _chosen.contains(l.position);
                return CheckboxListTile(
                  value: on,
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _chosen.add(l.position);
                    } else {
                      _chosen.remove(l.position);
                    }
                  }),
                  secondary: CircleAvatar(
                    radius: 16,
                    child: Text('${l.position}', style: const TextStyle(fontSize: 12)),
                  ),
                  title: Text(l.name),
                  subtitle: Text(
                    inOther
                        ? (on ? tr('Will move here from {name}', {'name': other.name}) : tr('In {name}', {'name': other.name}))
                        : (other == null && !on ? tr('Free') : tr('In this room')),
                    style: TextStyle(
                        color: inOther && on ? scheme.error : scheme.onSurfaceVariant),
                  ),
                );
              }),
            if (lamps.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Text(tr('No free lamps. Add lamps in "Lamps of this floor".'),
                    textAlign: TextAlign.center),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(
              onPressed: () {
                _chosen.sort();
                Navigator.pop(context, _chosen);
              },
              child: Text(tr('Save')),
            ),
          ),
        ),
      ]),
    );
  }
}

/// All the lamps of one floor: add many at once, rename, see their room,
/// remove. Room membership is chosen in each room.
class _FloorLamps extends StatelessWidget {
  const _FloorLamps({required this.repo, required this.homeIndex, required this.floorIndex});
  final HomeRepository repo;
  final int homeIndex;
  final int floorIndex;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Home>>(
      stream: repo.watchHomes(),
      builder: (context, snap) {
        Floor? floor;
        for (final h in snap.data ?? const <Home>[]) {
          if (h.index != homeIndex) continue;
          for (final f in h.floors) {
            if (f.index == floorIndex) floor = f;
          }
        }
        if (floor == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: snap.data == null
                  ? const CircularProgressIndicator()
                  : Text(tr('This floor was removed.')),
            ),
          );
        }
        final f = floor;
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(title: Text(tr('Lamps · {name}', {'name': f.name}))),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              final n = await showDialog<int>(
                context: context,
                builder: (_) => _CountDialog(start: f.lamps.length),
              );
              if (n != null && n > 0 && context.mounted) {
                await _run(context, () => repo.addFloorLamps(homeIndex, floorIndex, n),
                    done: tr('{a} added. Now choose them in each room.', {'a': _plural(n, 'lamp', 'lamps')}));
              }
            },
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('Add lamps')),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                    tr('{a} on this floor, {length} in no room. The number is the one the board uses.', {'a': _plural(f.lamps.length, 'lamp', 'lamps'), 'length': f.freeLamps.length}),
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ),
              for (final l in f.lamps)
                Builder(builder: (_) {
                  final r = f.roomOf(l);
                  return ListTile(
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text('${l.position}', style: const TextStyle(fontSize: 12)),
                    ),
                    title: Text(l.name),
                    subtitle: Text(r == null ? tr('Free, in no room') : tr('In {name}', {'name': r.name}),
                        style: TextStyle(
                            color: r == null ? scheme.tertiary : scheme.onSurfaceVariant)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'rename') {
                          final n = await _askName(context, tr('Rename lamp'), l.name);
                          if (n != null && n.trim().isNotEmpty && context.mounted) {
                            await _run(context,
                                () => repo.renameLamp(homeIndex, floorIndex, l, n));
                          }
                        } else if (v == 'out' && r != null) {
                          await _run(context,
                              () => repo.unassignLamp(homeIndex, floorIndex, r, l));
                        } else if (v == 'remove') {
                          await _removeLamp(context, repo, homeIndex, f, l);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'rename', child: Text(tr('Rename'))),
                        if (r != null)
                          PopupMenuItem(value: 'out', child: Text(tr('Take out of {name}', {'name': r.name}))),
                        PopupMenuItem(value: 'remove', child: Text(tr('Remove lamp'))),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}

class _CountDialog extends StatefulWidget {
  const _CountDialog({required this.start});
  final int start;

  @override
  State<_CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<_CountDialog> {
  late final _c = TextEditingController(text: widget.start == 0 ? '32' : '1');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  int? get _n {
    final n = int.tryParse(_c.text.trim());
    return n != null && n >= 1 && n <= 128 ? n : null;
  }

  @override
  Widget build(BuildContext context) {
    final n = _n;
    return AlertDialog(
      title: Text(tr('Add lamps')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('How many lamps (1 to 128)')),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Text(n == null
            ? tr('Type a number from 1 to 128.')
            : tr('They get numbers {a} to {b} and names "Lamp {c}"... You can rename them.', {'a': widget.start + 1, 'b': widget.start + n, 'c': widget.start + 1})),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: n == null ? null : () => Navigator.pop(context, n),
          child: Text(tr('Add')),
        ),
      ],
    );
  }
}

Future<(String, String)?> _roomForm(BuildContext context, {Room? room, bool sub = false}) =>
    showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RoomForm(room: room, sub: sub),
    );

class _RoomForm extends StatefulWidget {
  const _RoomForm({this.room, this.sub = false});
  final Room? room;
  final bool sub;

  @override
  State<_RoomForm> createState() => _RoomFormState();
}

class _RoomFormState extends State<_RoomForm> {
  late final _name = TextEditingController(text: widget.room?.name ?? '');
  late String _type = widget.room?.type ?? (widget.sub ? 'bathroom' : roomTypes.first);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = widget.room != null
        ? tr('Edit room')
        : (widget.sub ? tr('New sub-room') : tr('New room'));
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: widget.room == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('Room name')),
            ),
            const SizedBox(height: 16),
            Text(tr('Type'), style: text.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in roomTypes)
                  ChoiceChip(
                    avatar: Icon(roomIcon(t), size: 18),
                    label: Text(roomTypeLabel(t)),
                    selected: _type == t,
                    onSelected: (_) => setState(() {
                      final auto = _name.text.isEmpty ||
                          roomTypes.any((x) => roomTypeLabel(x) == _name.text);
                      _type = t;
                      if (auto) _name.text = roomTypeLabel(t);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () {
                final n = _name.text.trim().isEmpty ? roomTypeLabel(_type) : _name.text.trim();
                Navigator.pop(context, (n, _type));
              },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
  }
}
