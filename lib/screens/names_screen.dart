import 'package:material_ui/material_ui.dart';

import '../core/home_repository.dart';
import '../core/visibility_settings.dart';
import '../ui/room_icons.dart';
import '../core/i18n.dart';

/// Settings > Names: rename the home, its floors, rooms and lamps, without
/// the operator code. Nothing can be added or removed here (that stays in
/// Operator > Configuration). Shows the homes and rooms this phone shows.
/// A user made by the owner (v2.2) saves their own names instead.
class NamesScreen extends StatelessWidget {
  const NamesScreen({super.key, required this.repo, required this.isOwner});

  final HomeRepository repo;
  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    final vis = VisibilitySettings.instance;
    return ListenableBuilder(
      listenable: vis,
      builder: (context, _) => StreamBuilder<List<Home>>(
        stream: repo.watchHomes(),
        builder: (context, snap) {
          if (snap.hasError) {
            return _Message(
              tr('Could not load the home. Check the internet.'),
            );
          }
          final all = snap.data;
          if (all == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final homes = [for (final h in vis.visible(all)) vis.filter(h)];
          if (homes.isEmpty) {
            return _Message(tr('No home is shown on this phone.'));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Text(
                  isOwner
                      ? tr('Tap a name to change it. To add or remove floors, rooms or lamps, use Operator > Configuration.')
                      : tr('Tap a name to change it: your floors, and the home when it is entirely yours. Your names are only for you: the owner and the other users keep theirs.'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final h in homes)
                // The owner renames everything for everyone. A user renames
                // only their floors, and the home when it is entirely theirs;
                // the names are their own (HomeRepository.userScope).
                _HomeNames(repo: repo, home: h, enabled: true, floorsOnly: !isOwner),
            ],
          );
        },
      ),
    );
  }
}

class _HomeNames extends StatelessWidget {
  const _HomeNames({
    required this.repo,
    required this.home,
    required this.enabled,
    this.floorsOnly = false,
  });

  final HomeRepository repo;
  final Home home;
  final bool enabled;

  /// A user (v2.3): only the home and floor names are shown.
  final bool floorsOnly;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _NameTile(
                icon: Icons.home_rounded,
                kind: tr('Home'),
                name: home.name,
                bold: true,
                enabled: enabled && !(floorsOnly && home.partOnly),
                onSave: (n) => repo.renameHome(home.index, n),
              ),
              for (final f in home.floors) ...[
                const Divider(height: 1, indent: 16, endIndent: 16),
                _NameTile(
                  icon: Icons.layers_outlined,
                  kind: tr('Floor'),
                  name: f.name,
                  indent: 12,
                  bold: true,
                  enabled: enabled,
                  onSave: (n) => repo.renameFloor(home.index, f.index, n),
                ),
                if (!floorsOnly)
                for (final r in f.rooms) ...[
                  _roomTile(f, r, 28),
                  for (final s in r.subRooms) _roomTile(f, s, 44),
                ],
                if (!floorsOnly && f.freeLamps.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 8, 16, 2),
                    child: Text(
                      tr('Lamps in no room'),
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  for (final l in f.freeLamps) _lampTile(f, l, 44),
                ],
              ],
              if (home.floors.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    tr('No floors yet.'),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roomTile(Floor f, Room r, double indent) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _NameTile(
        icon: roomIcon(r.type),
        kind: r.isSub ? tr('Part of a room') : tr('Room'),
        name: r.name,
        indent: indent,
        enabled: enabled,
        onSave: (n) => repo.updateRoom(home.index, f.index, r, n, r.type),
      ),
      for (final l in f.lampsOf(r)) _lampTile(f, l, indent + 16),
    ],
  );

  Widget _lampTile(Floor f, Lamp l, double indent) => _NameTile(
    icon: Icons.tungsten_outlined,
    kind: tr('Lamp {position}', {'position': l.position}),
    name: l.name,
    indent: indent,
    dense: true,
    enabled: enabled,
    onSave: (n) => repo.renameLamp(home.index, f.index, l, n),
  );
}

class _NameTile extends StatelessWidget {
  const _NameTile({
    required this.icon,
    required this.kind,
    required this.name,
    required this.enabled,
    required this.onSave,
    this.indent = 0,
    this.bold = false,
    this.dense = false,
  });

  final IconData icon;
  final String kind;
  final String name;
  final bool enabled;
  final Future<void> Function(String) onSave;
  final double indent;
  final bool bold;
  final bool dense;

  Future<void> _edit(BuildContext context) async {
    final c = TextEditingController(text: name);
    final n = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Rename {a}', {'a': kind.toLowerCase()})),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr('Name')),
          onSubmitted: (v) => Navigator.pop(d, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    final value = n?.trim() ?? '';
    if (value.isEmpty || value == name || !context.mounted) return;
    try {
      await onSave(value);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(tr('Renamed to "{value}".', {'value': value}))));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Could not save. Check the internet and the database rules.'),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: dense,
      contentPadding: EdgeInsets.only(left: 16 + indent, right: 8),
      leading: Icon(icon),
      title: Text(
        name,
        style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
      subtitle: Text(kind),
      trailing: enabled ? const Icon(Icons.edit_outlined) : null,
      onTap: enabled ? () => _edit(context) : null,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
