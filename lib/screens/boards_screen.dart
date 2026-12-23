import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/board_pop.dart';
import '../core/board_repository.dart';
import '../core/home_repository.dart';
import 'board_setup_screen.dart';
import 'floor_view.dart' show OfflineBoardNotice;
import '../core/i18n.dart';

/// Operator > Boards: the master boards of every home (APP_SPEC v1.1).
class BoardsScreen extends StatefulWidget {
  const BoardsScreen({super.key, required this.monitor, required this.homes});
  final BoardMonitor monitor;
  final HomeRepository homes;

  @override
  State<BoardsScreen> createState() => _BoardsScreenState();
}

class _BoardsScreenState extends State<BoardsScreen> {
  StreamSubscription<List<Home>>? _sub;
  List<Home> _homes = const [];

  BoardRepository get _repo => widget.monitor.repo;

  @override
  void initState() {
    super.initState();
    _sub = widget.homes.watchHomes().listen((h) {
      if (mounted) setState(() => _homes = h);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _place(Board b) {
    final home = [for (final h in _homes) if (h.index == b.home) h].firstOrNull;
    final floor = [for (final f in home?.floors ?? const <Floor>[]) if (f.index == b.floor) f]
        .firstOrNull;
    final h = home?.name ?? tr('Home {a}', {'a': b.home + 1});
    return '$h · ${floor?.name ?? tr('Floor {f}', {'f': b.floor})}';
  }

  Future<void> _add() async {
    await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => BoardSetupScreen(
        mode: BoardSetupMode.add,
        boards: _repo,
        homes: widget.homes,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Add a board')),
      ),
      body: ListenableBuilder(
        listenable: widget.monitor,
        builder: (context, _) {
          final m = widget.monitor;
          if (!m.loaded) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (!BoardPop.available)
                Card(
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      tr('This copy of the app has no board key, so you will have to type each board\'s code. Install the official version.'),
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                ),
              if (m.boards.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
                  child: Column(children: [
                    Icon(Icons.developer_board_rounded, size: 56, color: scheme.primary),
                    const SizedBox(height: 12),
                    Text(tr('No board yet'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(
                      tr('Each floor has one master board. Power it on, stay close, and tap "Add a board".'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ]),
                ),
              for (final b in m.boards)
                Card(
                  child: ListTile(
                    leading: _Dot(online: m.isOnline(b)),
                    title: Text(b.label),
                    subtitle: Text([
                      _place(b),
                      m.isOnline(b) ? tr('Online') : OfflineBoardNotice.since(_seen(b)),
                      if (b.fw != null) tr('fw {fw}', {'fw': b.fw}),
                      if (b.rssi != null && m.isOnline(b)) tr('{rssi} dBm', {'rssi': b.rssi}),
                    ].join(' · ')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _open(b),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static DateTime? _seen(Board b) =>
      b.lastSeen == null ? null : DateTime.fromMillisecondsSinceEpoch(b.lastSeen!);

  Future<void> _open(Board b) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _BoardSheet(
        id: b.id,
        monitor: widget.monitor,
        place: _place,
        onMove: (board) async {
          await Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => BoardSetupScreen(
              mode: BoardSetupMode.move,
              boards: _repo,
              homes: widget.homes,
              board: board,
            ),
          ));
        },
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.online});
  final bool online;

  @override
  Widget build(BuildContext context) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: online ? const Color(0xFF2E9E4F) : const Color(0xFFD32F2F),
        ),
      );
}

/// One board: status and actions.
class _BoardSheet extends StatefulWidget {
  const _BoardSheet({
    required this.id,
    required this.monitor,
    required this.place,
    required this.onMove,
  });
  final String id;
  final BoardMonitor monitor;
  final String Function(Board) place;
  final Future<void> Function(Board) onMove;

  @override
  State<_BoardSheet> createState() => _BoardSheetState();
}

class _BoardSheetState extends State<_BoardSheet> {
  String? _waitingFor;
  bool _sawCmd = false; // our command reached the record
  String? _ackBefore;
  Timer? _timeout;

  BoardRepository get _repo => widget.monitor.repo;

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  void _snack(String t, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ));
  }

  Future<void> _command(Board b, BoardCommand c) async {
    try {
      await _repo.send(b, c);
      setState(() {
        _waitingFor = c.wire;
        _sawCmd = false;
        _ackBefore = b.cmdAck;
      });
      _timeout?.cancel();
      _timeout = Timer(const Duration(seconds: 90), () {
        if (mounted && _waitingFor != null) {
          setState(() => _waitingFor = null);
          _snack(tr('The board did not answer.'), error: true);
        }
      });
    } catch (e) {
      _snack(tr('Could not send: {e}', {'e': e}), error: true);
    }
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  Future<void> _rename(Board b) async {
    final c = TextEditingController(text: b.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Board name')),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(tr('Save'))),
        ],
      ),
    );
    c.dispose();
    if (name != null) await _repo.rename(b, name);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.monitor,
      builder: (context, _) {
        final b = [for (final x in widget.monitor.boards) if (x.id == widget.id) x].firstOrNull;
        if (b == null) {
          return Padding(
            padding: EdgeInsets.all(32),
            child: Text(tr('This board was removed.'), textAlign: TextAlign.center),
          );
        }
        // The board answers in cmdAck.
        // It puts cmd back to "none" and writes cmdAck when done.
        final w = _waitingFor;
        if (w != null && b.cmd == w) _sawCmd = true;
        if (w != null && b.cmdAck == w && b.cmd != w && (_sawCmd || _ackBefore != w)) {
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted || _waitingFor == null) return;
            _timeout?.cancel();
            setState(() => _waitingFor = null);
            if (w == 'factory_reset') {
              final nav = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(context);
              await _repo.remove(b);
              nav.pop();
              messenger.showSnackBar(SnackBar(
                  content: Text(tr('The board was reset and removed. It is in setup mode again.'))));
            } else {
              _snack(tr('The board did it.'));
            }
          });
        }
        final online = widget.monitor.isOnline(b);
        final scheme = Theme.of(context).colorScheme;
        Widget row(String k, String v) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 130, child: Text(k, style: TextStyle(color: scheme.onSurfaceVariant))),
                Expanded(child: Text(v)),
              ]),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _Dot(online: online),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(b.label,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
                IconButton(onPressed: () => _rename(b), icon: const Icon(Icons.edit_outlined)),
              ]),
              const SizedBox(height: 8),
              row(tr('Place'), widget.place(b)),
              row(tr('Status'), online ? tr('Online') : OfflineBoardNotice.since(
                  b.lastSeen == null ? null : DateTime.fromMillisecondsSinceEpoch(b.lastSeen!))),
              row(tr('Board id'), b.id),
              if (b.fw != null) row(tr('Firmware'), b.fw!),
              if (b.rssi != null) row(tr('Wi-Fi signal'), tr('{rssi} dBm', {'rssi': b.rssi})),
              if (b.uptime != null) row(tr('Running for'), _duration(b.uptime!)),
              if (b.lamps != null) row(tr('Lamps'), '${b.lamps}'),
              if (b.stmLink != null) row(tr('Switch bus'), b.stmLink! ? tr('Running') : tr('Not running')),
              const SizedBox(height: 16),
              if (w != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(tr('Waiting for the board ({w})... it checks about once a minute.', {'w': w}))),
                  ]),
                ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: w != null ? null : () => _command(b, BoardCommand.identify),
                  icon: const Icon(Icons.highlight_rounded),
                  label: Text(tr('Identify')),
                ),
                OutlinedButton.icon(
                  onPressed: w != null
                      ? null
                      : () async {
                          if (await _confirm(tr('Restart the board?'),
                              tr('The lamps of this floor do not answer for a few seconds.'), tr('Restart'))) {
                            await _command(b, BoardCommand.reboot);
                          }
                        },
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: Text(tr('Restart')),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onMove(b);
                  },
                  icon: const Icon(Icons.swap_vert_rounded),
                  label: Text(tr('Move to another floor')),
                ),
              ]),
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                onPressed: w != null || !online
                    ? null
                    : () async {
                        if (await _confirm(
                            tr('Factory reset this board?'),
                            tr('The board forgets its Wi-Fi, its sign-in and its presence-simulator history, and goes back to setup mode. Its record is then removed.'),
                            tr('Factory reset'))) {
                          await _command(b, BoardCommand.factoryReset);
                        }
                      },
                icon: const Icon(Icons.restore_rounded),
                label: Text(tr('Factory reset')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  if (await _confirm(
                      tr('Remove this board from the list?'),
                      tr('The board can no longer use the database at once. Use this for a board that was reset with its own buttons (hold SETUP 10 s, or hold BOOT 10 s, release, then press BOOT once within 5 s), lost or replaced.'),
                      tr('Remove'))) {
                    await _repo.remove(b);
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
                child: Text(tr('Remove from the list'), style: TextStyle(color: scheme.error)),
              ),
            ]),
          ),
        );
      },
    );
  }

  static String _duration(int s) {
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60;
    if (d > 0) return '$d d $h h';
    if (h > 0) return tr('{h} h {m} min', {'h': h, 'm': m});
    return tr('{m} min', {'m': m});
  }
}
