import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/board_repository.dart';
import '../core/display_settings.dart';
import '../core/home_repository.dart';
import '../core/visibility_settings.dart';
import '../ui/room_icons.dart';
import '../core/i18n.dart';

/// Colors of the floor screen, for light and dark themes.
class FloorPalette {
  const FloorPalette._({
    required this.dark,
    required this.ink,
    required this.muted,
    required this.line,
    required this.segBg,
    required this.pill,
    required this.sheet,
    required this.scrim,
    required this.tileOn,
    required this.tileOff,
    required this.off,
    required this.offIcon,
    required this.accent,
    required this.tints,
  });

  final bool dark;
  final Color ink, muted, line, segBg, pill, sheet, scrim;
  final Color tileOn, tileOff, off, offIcon, accent;
  final Map<String, Color> tints;

  static const warm = Color(0xFFFFC857);
  static const onWarm = Color(0xFF3A2600);

  static const light = FloorPalette._(
    dark: false,
    ink: Color(0xFF10262B),
    muted: Color(0xFF465F66),
    line: Color(0x2410262B),
    segBg: Color(0xFFBCCAC7),
    pill: Color(0xFFE9EFEE),
    sheet: Color(0xFFDFE7E5),
    scrim: Color(0x2E10262B),
    tileOn: Color(0xFFF6E9C8),
    tileOff: Color(0xFFCCD8D6),
    off: Color(0xFFB7C6C3),
    offIcon: Color(0xFF5F777C),
    accent: Color(0xFF0B8F80),
    tints: {
      'hall': Color(0xFFC6D0D5),
      'living': Color(0xFFBCD1D8),
      'kitchen': Color(0xFFD8D1B2),
      'bathroom': Color(0xFFB8D5DB),
      'stairs': Color(0xFFCDC4DE),
      'bedroom': Color(0xFFC7C4E3),
    },
  );

  static const night = FloorPalette._(
    dark: true,
    ink: Color(0xFFEEF6F5),
    muted: Color(0xFF9FB7BB),
    line: Color(0x1AFFFFFF),
    segBg: Color(0x14FFFFFF),
    pill: Color(0xFF1C3C47),
    sheet: Color(0xFF10262F),
    scrim: Color(0x66040C10),
    tileOn: Color(0xFF173843),
    tileOff: Color(0xFF142F38),
    off: Color(0x12FFFFFF),
    offIcon: Color(0xFF8FA9AE),
    accent: Color(0xFF3FE0C5),
    tints: {
      'hall': Color(0xFF1F2A31),
      'living': Color(0xFF173441),
      'kitchen': Color(0xFF2A2B1D),
      'bathroom': Color(0xFF11343F),
      'stairs': Color(0xFF28233A),
      'bedroom': Color(0xFF211F3E),
    },
  );

  static FloorPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? night : light;

  Color tint(String type) => tints[_family(type)]!;

  static String _family(String type) => switch (type) {
        'living room' || 'dining room' || 'livingroom' => 'living',
        'bedroom' || 'office' => 'bedroom',
        'kitchen' => 'kitchen',
        'bathroom' || 'toilet' => 'bathroom',
        'stairs' || 'corridor' => 'stairs',
        _ => 'hall',
      };
}

/// Shows a snack bar when sending to the board fails.
Future<void> _send(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(tr('Could not send. Check the internet connection.'))));
    }
  }
}

/// "3 lamps" in the app's language (French uses the singular for 0 and 1).
String _countLabel(int n, String one, String many) =>
    '$n ${tr(n == 1 || (n == 0 && AppLanguage.code == 'fr') ? one : many)}';

/// The Home page: floors as tabs, each room as a panel. Tap a panel to open
/// it on top of the floor and control its lamps.
class FloorHomeView extends StatefulWidget {
  const FloorHomeView({
    super.key,
    required this.repo,
    required this.boards,
    required this.isOwner,
    required this.onConfigure,
  });

  final HomeRepository repo;
  final BoardMonitor boards;
  final bool isOwner;
  final VoidCallback onConfigure;

  @override
  State<FloorHomeView> createState() => _FloorHomeViewState();
}

class _FloorHomeViewState extends State<FloorHomeView> {
  final _homes = ValueNotifier<List<Home>?>(null);
  StreamSubscription<List<Home>>? _sub;
  Object? _error;
  int _floor = 0;

  VisibilitySettings get _vis => VisibilitySettings.instance;

  @override
  void initState() {
    super.initState();
    _sub = widget.repo.watchHomes().listen(
      (h) {
        _homes.value = h;
        if (_error != null) setState(() => _error = null);
      },
      onError: (Object e) {
        if (mounted) setState(() => _error = e);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _homes.dispose();
    super.dispose();
  }

  /// The home as this phone shows it.
  Home? _current() {
    final all = _homes.value;
    if (all == null) return null;
    final h = _vis.pick(all);
    return h == null ? null : _vis.filter(h);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return HomeMessage(
        icon: Icons.cloud_off_rounded,
        title: tr('Could not load the home'),
        body: tr('Check the internet connection and the database rules.'),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([_vis, _homes, widget.boards]),
      builder: (context, _) {
        final all = _homes.value;
        if (all == null) return const Center(child: CircularProgressIndicator());
        final home = _current();
        final shown = _vis.visible(all);
        if (home == null && all.isNotEmpty) {
          return HomeMessage(
            icon: Icons.visibility_off_outlined,
            title: tr('No home shown'),
            body: tr('Every home is hidden on this phone. Show one in Settings > Shown on this phone.'),
          );
        }
        if (home == null) {
          return HomeMessage(
            icon: Icons.add_home_outlined,
            title: tr('No home yet'),
            body: widget.isOwner
                ? tr('Open Operator > Configuration to create the home, its floors, rooms and lamps.')
                : tr('The owner has not given you a home yet.'),
            action: widget.isOwner
                ? FilledButton.icon(
                    onPressed: widget.onConfigure,
                    icon: const Icon(Icons.tune_rounded),
                    label: Text(tr('Open Configuration')),
                  )
                : null,
          );
        }
        if (_vis.limited && home.roomCount == 0) {
          return HomeMessage(
            icon: Icons.visibility_off_outlined,
            title: tr('Nothing to show'),
            body: tr('This phone shows only chosen rooms, and none is chosen yet. Choose them in Settings > Shown on this phone.'),
          );
        }
        final fi = home.floors.isEmpty ? 0 : _floor.clamp(0, home.floors.length - 1);
        return _FloorPage(
          home: home,
          homeCount: shown.length,
          floorIndex: fi,
          onFloor: (i) => setState(() => _floor = i),
          onPickHome: () => _pickHome(shown),
          onOpen: (floor, room) => _openRoom(home.index, floor.index, room.id),
          repo: widget.repo,
          boards: widget.boards,
        );
      },
    );
  }

  Future<void> _pickHome(List<Home> homes) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final h in homes)
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: Text(h.name),
              subtitle: Text(
                  '${_countLabel(h.floors.length, 'floor', 'floors')} · ${_countLabel(h.roomCount, 'room', 'rooms')}'),
              trailing: h.index == _vis.pick(homes)?.index
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(c, h.index),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (chosen != null) {
      setState(() => _floor = 0);
      await _vis.selectHome(chosen);
    }
  }

  void _openRoom(int homeIndex, int floorIndex, String roomId) {
    final p = FloorPalette.of(context);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tr('Close'),
      barrierColor: p.scrim,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (c, a, b) => ListenableBuilder(
        listenable: Listenable.merge([_vis, _homes]),
        builder: (c, _) {
          final home = _current();
          Floor? floor;
          for (final f in home?.floors ?? const <Floor>[]) {
            if (f.index == floorIndex) floor = f;
          }
          final room = floor == null ? null : _findRoom(floor, roomId);
          if (home == null || home.index != homeIndex || floor == null || room == null) {
            return const SizedBox.shrink();
          }
          return _RoomSheet(repo: widget.repo, home: home, floor: floor, room: room);
        },
      ),
      transitionBuilder: (c, anim, _, child) {
        final curve = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween(begin: 0.94, end: 1.0).animate(curve),
            alignment: Alignment.topCenter,
            child: child,
          ),
        );
      },
    );
  }
}

/// The pseudo room that holds a floor's lamps that no room uses.
Room freeLampsRoom(Floor f) => Room(
      id: 'free:${f.id}',
      name: tr('Other lamps'),
      type: 'hall',
      lampPositions: [for (final l in f.freeLamps) l.position],
    );

Room? _findRoom(Floor f, String id) {
  if (id.startsWith('free:')) {
    return f.freeLamps.isEmpty ? null : freeLampsRoom(f);
  }
  for (final r in f.rooms) {
    if (r.id == id) return r;
  }
  return null;
}

class _FloorPage extends StatelessWidget {
  const _FloorPage({
    required this.home,
    required this.homeCount,
    required this.floorIndex,
    required this.onFloor,
    required this.onPickHome,
    required this.onOpen,
    required this.repo,
    required this.boards,
  });

  final Home home;
  final int homeCount;
  final int floorIndex;
  final ValueChanged<int> onFloor;
  final VoidCallback onPickHome;
  final void Function(Floor, Room) onOpen;
  final HomeRepository repo;
  final BoardMonitor boards;

  /// Long press on a floor tab: starts or stops the presence simulator of
  /// that floor only (v2.3).
  void _holdFloor(BuildContext context, Floor f) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    if (f.partlyShown) {
      messenger.showSnackBar(SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(tr('This floor is only partly shown on this phone, so its presence simulator cannot be changed here.'))));
      return;
    }
    HapticFeedback.mediumImpact();
    final start = !(f.simulatorPending ?? f.simulatorOn);
    messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(start
            ? tr('Starting the presence simulator on {floor}...', {'floor': f.name})
            : tr('Stopping the presence simulator on {floor}...', {'floor': f.name}))));
    _send(context, () => repo.setFloorSimulator(home.index, f.index, start));
  }

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final text = Theme.of(context).textTheme;
    final allLamps = [for (final f in home.floors) ...f.lamps];
    final on = allLamps.where((l) => l.isOn).length;
    final locked = allLamps.where((l) => l.lockstate).length;
    final floor = home.floors.isEmpty ? null : home.floors[floorIndex];
    final display = DisplaySettings.instance;
    final sim = SimulatorSummary.of(home, boards);
    final status = floor == null ? null : boards.floorStatus(home.index, floor.index);
    final offline = status != null && !status.online;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      children: [
        Row(children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: homeCount > 1 ? onPickHome : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Flexible(
                    child: Text(home.name,
                        overflow: TextOverflow.ellipsis,
                        style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800, color: p.ink)),
                  ),
                  if (homeCount > 1)
                    Icon(Icons.expand_more_rounded, color: p.muted),
                ]),
              ),
            ),
          ),
          IconButton.filledTonal(
            tooltip: p.dark ? tr('Light mode') : tr('Dark mode'),
            onPressed: () =>
                display.setMode(p.dark ? ThemeMode.light : ThemeMode.dark),
            icon: Icon(p.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _Chip(
            glow: on > 0,
            icon: Icons.lightbulb_rounded,
            label: on == 0 ? tr('All lights off') : tr('{a} on', {'a': _countLabel(on, 'light', 'lights')}),
          ),
          _Chip(
            icon: Icons.lock_rounded,
            label: locked == 0 ? tr('No switch locked') : tr('{locked} locked', {'locked': locked}),
          ),
        ]),
        // Hidden when every floor is only partly shown on this phone (like
        // the lock buttons); otherwise it acts on the fully shown floors.
        if (sim.floors.isNotEmpty) ...[
          const SizedBox(height: 12),
          SimulatorCard(
            key: ValueKey('sim${home.index}'),
            sim: sim,
            onSet: (v) => _send(context, () => repo.setSimulator(home.index, sim.floors, v)),
          ),
        ],
        const SizedBox(height: 18),
        if (home.floors.isEmpty)
          Text(tr('No floors yet. Add them in Operator > Configuration.'),
              style: text.bodyMedium?.copyWith(color: p.muted))
        else ...[
          _FloorTabs(
            home: home,
            selected: floorIndex,
            onSelect: onFloor,
            status: (f) => boards.floorStatus(home.index, f.index),
            onHold: (f) => _holdFloor(context, f),
          ),
          const SizedBox(height: 16),
          if (offline) ...[
            OfflineBoardNotice(lastSeen: status.lastSeen),
            const SizedBox(height: 12),
          ],
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            // Greyed and not tappable while the floor's board is offline:
            // orders would not be carried out.
            child: IgnorePointer(
              key: ValueKey('${floor!.id}/$offline'),
              ignoring: offline,
              child: Opacity(
                opacity: offline ? 0.4 : 1,
                child: _RoomGrid(
                  floor: floor,
                  onOpen: (r) => onOpen(floor, r),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// What the floors' boards say about the presence simulator of a home
/// (v2.3: one order and one state per floor).
class SimulatorSummary {
  const SimulatorSummary({
    required this.on,
    required this.total,
    this.floors = const [],
    this.pending,
    this.offline = const [],
  });

  /// Floors counted (connected boards) and how many of them say on.
  final int on;
  final int total;

  /// The floors the master button sends to: every floor fully shown on
  /// this phone (a partly shown floor is left out, like its locks).
  final List<int> floors;

  /// The order last sent and not answered yet by every floor, if any.
  final bool? pending;

  /// Names of the floors whose board is not connected.
  final List<String> offline;

  bool get allOn => total > 0 && on == total;
  bool get partial => on > 0 && on < total;

  static SimulatorSummary of(Home home, BoardMonitor boards) {
    final targets = [for (final f in home.floors) if (!f.partlyShown) f];
    final hasBoards = targets.any((f) => boards.floorStatus(home.index, f.index) != null);
    final counted = <Floor>[];
    final offline = <String>[];
    for (final f in targets) {
      final st = boards.floorStatus(home.index, f.index);
      if (hasBoards) {
        if (st == null) continue;
        st.online ? counted.add(f) : offline.add(f.name);
      } else {
        // No board records yet: count what the boards wrote.
        counted.add(f);
      }
    }
    bool? pending;
    for (final f in counted) {
      pending ??= f.simulatorPending;
    }
    return SimulatorSummary(
      on: counted.where((f) => f.simulatorOn).length,
      total: counted.length,
      floors: [for (final f in targets) f.index],
      pending: pending,
      offline: offline,
    );
  }
}

/// The master presence simulator button of the home. It shows only what
/// the boards answer (each floor's `simulatorState`). A long press stops
/// every floor when any floor runs it, otherwise starts every floor, each in
/// its own `simulatorOrder` (v2.3). One floor alone: long press on its tab.
class SimulatorCard extends StatefulWidget {
  const SimulatorCard({super.key, required this.sim, required this.onSet});
  final SimulatorSummary sim;
  final ValueChanged<bool> onSet;

  @override
  State<SimulatorCard> createState() => _SimulatorCardState();
}

class _SimulatorCardState extends State<SimulatorCard> {
  static const _answerWait = Duration(seconds: 6);
  static const _partColor = Color(0xFFEF6C00);
  Timer? _timer;
  bool _late = false;

  @override
  void initState() {
    super.initState();
    if (widget.sim.pending != null) _startWait();
  }

  @override
  void didUpdateWidget(SimulatorCard old) {
    super.didUpdateWidget(old);
    final waiting = widget.sim.pending != null;
    if (!waiting) {
      _timer?.cancel();
      _late = false;
    } else if (old.sim.pending != widget.sim.pending) {
      _startWait();
    }
  }

  void _startWait() {
    _timer?.cancel();
    _late = false;
    _timer = Timer(_answerWait, () {
      if (mounted) setState(() => _late = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final sim = widget.sim;
    final error = Theme.of(context).colorScheme.error;
    final on = sim.allOn;
    final part = sim.partial;
    final pending = sim.pending;
    // Any floor on: stop them all. None on: start them all.
    final target = sim.on == 0;
    final String status;
    if (pending != null && _late) {
      status = part ? tr('Not every floor answered.') : tr('The board did not answer.');
    } else if (pending != null) {
      status = pending ? tr('Starting...') : tr('Stopping...');
    } else if (sim.total == 0) {
      status = tr('Boards not connected');
    } else if (part) {
      status = tr('Partly on, {on} of {total} floors', {'on': sim.on, 'total': sim.total});
    } else {
      status = on ? tr('On') : tr('Off');
    }
    final hint = sim.on > 0 ? tr('Hold to stop every floor') : tr('Hold to start every floor');
    return Material(
      color: on || part ? p.tileOn : p.tileOff,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Long press only, so a pocket touch or a quick tap never changes it.
        onTap: () => ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
              duration: const Duration(seconds: 2),
              backgroundColor: error,
              content: Text(sim.on > 0
                  ? tr('Hold the button to stop the presence simulator on every floor. Hold a floor tab for one floor only.')
                  : tr('Hold the button to start the presence simulator on every floor. Hold a floor tab for one floor only.')))),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          widget.onSet(target);
          setState(_startWait);
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on || part ? const Color(0x55FFC857) : p.line),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // Red while the simulator runs, orange when only some floors
                // run it, so it is seen at once.
                color: on
                    ? const Color(0xFFD32F2F)
                    : part
                        ? _partColor
                        : p.off,
                boxShadow: on
                    ? const [BoxShadow(color: Color(0x80D32F2F), blurRadius: 10)]
                    : part
                        ? const [BoxShadow(color: Color(0x80EF6C00), blurRadius: 10)]
                        : null,
              ),
              child: Icon(Icons.person_pin_circle_rounded,
                  color: on || part ? Colors.white : p.offIcon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Presence simulator'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.ink)),
                const SizedBox(height: 2),
                Text(status,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: part && pending == null ? FontWeight.w700 : null,
                        color: pending != null && _late
                            ? error
                            : pending != null
                                ? const Color(0xFFB7791F)
                                : part
                                    ? _partColor
                                    : p.muted)),
                if (sim.offline.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(tr('Not connected: {a}', {'a': sim.offline.join(', ')}),
                        style: TextStyle(fontSize: 12, color: error)),
                  ),
                if (pending == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(children: [
                      Icon(Icons.touch_app_rounded, size: 14, color: error),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(hint,
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700, color: error)),
                      ),
                    ]),
                  ),
              ]),
            ),
            if (pending != null && !_late)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: p.accent)),
              ),
            // Shows the boards' answer only, so it is not tappable itself.
            IgnorePointer(
              child: Switch(
                value: on,
                activeThumbColor: FloorPalette.onWarm,
                activeTrackColor: FloorPalette.warm,
                onChanged: (_) {},
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Red notice above the rooms of a floor whose board is not connected.
class OfflineBoardNotice extends StatelessWidget {
  const OfflineBoardNotice({super.key, this.lastSeen});
  final DateTime? lastSeen;

  static String since(DateTime? t) {
    if (t == null) return tr('has not connected yet');
    final l = t.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(l.hour)}:${two(l.minute)}';
    final today = l.year == now.year && l.month == now.month && l.day == now.day;
    return today ? tr('offline since {time}', {'time': time}) : tr('offline since {a}/{b} {time}', {'a': two(l.day), 'b': two(l.month), 'time': time});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Icon(Icons.cloud_off_rounded, color: scheme.onErrorContainer),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            tr('The board of this floor is {a}. Orders won\'t be carried out.', {'a': since(lastSeen)}),
            style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, this.glow = false});
  final IconData icon;
  final String label;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final bg = glow
        ? (p.dark ? const Color(0x24FFC857) : const Color(0xFFFFF1CF))
        : (p.dark ? const Color(0x10FFFFFF) : Colors.white);
    final fg = glow ? (p.dark ? const Color(0xFFFFD98A) : const Color(0xFF7A4F00)) : p.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.line),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: glow ? FloorPalette.warm : fg),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13)),
      ]),
    );
  }
}

class _FloorTabs extends StatelessWidget {
  const _FloorTabs({
    required this.home,
    required this.selected,
    required this.onSelect,
    required this.status,
    required this.onHold,
  });
  final Home home;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Long press: the presence simulator of that floor only.
  final ValueChanged<Floor> onHold;

  /// The floor's board, or null when it has none.
  final FloorBoardStatus? Function(Floor) status;

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.segBg, borderRadius: BorderRadius.circular(999)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < home.floors.length; i++)
            _tab(context, p, home.floors[i], i == selected, () => onSelect(i)),
        ]),
      ),
    );
  }

  Widget _tab(BuildContext context, FloorPalette p, Floor f, bool sel, VoidCallback tap) {
    final on = f.lamps.where((l) => l.isOn).length;
    final board = status(f);
    final simOn = f.simulatorOn;
    final simWait = f.simulatorPending != null;
    return GestureDetector(
      onTap: tap,
      onLongPress: () => onHold(f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? p.pill : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: sel && !p.dark
              ? const [BoxShadow(color: Color(0x1A10262B), blurRadius: 8, offset: Offset(0, 2))]
              : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // Green: the floor's board is connected. Red: it is not.
          if (board != null) ...[
            Tooltip(
              message: board.online ? tr('Board connected') : tr('Board not connected'),
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: board.online ? const Color(0xFF2E9E4F) : const Color(0xFFD32F2F),
                ),
              ),
            ),
            const SizedBox(width: 7),
          ],
          Text(f.name,
              style: TextStyle(
                  color: sel ? p.ink : p.muted,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w600)),
          // The floor's board says its presence simulator runs (red), or an
          // order waits for the board's answer (orange).
          if (simOn || simWait) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: simWait
                  ? tr('Presence simulator: waiting for the board')
                  : tr('Presence simulator on'),
              child: Container(
                key: ValueKey('simtab${f.index}'),
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: simWait ? const Color(0xFFEF6C00) : const Color(0xFFD32F2F),
                ),
                child: const Icon(Icons.person_pin_circle_rounded, size: 14, color: Colors.white),
              ),
            ),
          ],
          if (on > 0) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                  color: FloorPalette.warm, borderRadius: BorderRadius.circular(999)),
              child: Text(tr('{on} on', {'on': on}),
                  style: const TextStyle(
                      color: FloorPalette.onWarm, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ],
        ]),
      ),
    );
  }
}

class _RoomGrid extends StatelessWidget {
  const _RoomGrid({required this.floor, required this.onOpen});
  final Floor floor;
  final ValueChanged<Room> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final rooms = [
      ...floor.rooms,
      if (floor.freeLamps.isNotEmpty) freeLampsRoom(floor),
    ];
    if (rooms.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(tr('No rooms on this floor yet.'),
            textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
      );
    }
    return LayoutBuilder(builder: (context, c) {
      const gap = 12.0;
      final half = (c.maxWidth - gap) / 2;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final r in rooms)
          SizedBox(
            width: r.subRooms.isEmpty ? half : c.maxWidth,
            child: _RoomCard(floor: floor, room: r, onTap: () => onOpen(r)),
          ),
      ]);
    });
  }
}

/// Lock label for a set of lamps, from what the board reports.
String _lockLabel(List<Lamp> lamps) {
  final n = lamps.where((l) => l.lockstate).length;
  if (n == 0) return tr('Unlocked');
  if (n == lamps.length) return tr('Locked');
  return tr('{n} locked', {'n': n});
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({required this.floor, required this.room, required this.onTap});
  final Floor floor;
  final Room room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final lamps = floor.allLampsOf(room);
    final on = lamps.where((l) => l.isOn).length;
    final avg = lamps.isEmpty ? 0.0 : lamps.fold<int>(0, (s, l) => s + l.state) / lamps.length;
    final glow = on == 0 ? 0.0 : 0.25 + 0.55 * (avg / 100);
    final wide = room.subRooms.isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: on == 0 ? p.tint(room.type) : null,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.line),
            gradient: on == 0
                ? null
                : RadialGradient(
                    center: const Alignment(0.8, -1.0),
                    radius: 1.3,
                    colors: [
                      FloorPalette.warm.withValues(alpha: glow),
                      p.tint(room.type),
                    ],
                    stops: const [0, 0.75],
                  ),
          ),
          child: Stack(children: [
            Positioned(
              right: -14,
              bottom: -18,
              child: Icon(roomIcon(room.type),
                  size: 110, color: p.ink.withValues(alpha: p.dark ? 0.07 : 0.06)),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: wide ? 0 : 156),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: wide ? _wide(p, lamps) : _single(p, lamps, on),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _badge(FloorPalette p, List<Lamp> lamps) {
    final label = lamps.isEmpty ? tr('No lamps') : _lockLabel(lamps);
    final locked = lamps.any((l) => l.lockstate);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.dark ? const Color(0x14FFFFFF) : const Color(0xB3FFFFFF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(locked ? Icons.lock_rounded : Icons.lock_open_rounded, size: 12, color: p.muted),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(fontSize: 11, color: p.muted, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _icon(FloorPalette p, bool lit) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: lit ? FloorPalette.warm : (p.dark ? const Color(0x14FFFFFF) : const Color(0xCCFFFFFF)),
          borderRadius: BorderRadius.circular(12),
          boxShadow: lit
              ? const [BoxShadow(color: Color(0x73FFC857), blurRadius: 14)]
              : null,
        ),
        child: Icon(roomIcon(room.type),
            size: 21, color: lit ? FloorPalette.onWarm : p.offIcon),
      );

  Widget _single(FloorPalette p, List<Lamp> lamps, int on) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _icon(p, on > 0),
          const SizedBox(height: 18),
          Text(roomTypeLabel(room.type).toUpperCase(),
              style: TextStyle(
                  fontSize: 10, letterSpacing: 1, color: p.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(room.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink)),
          const SizedBox(height: 4),
          Text(
              lamps.isEmpty
                  ? tr('No lamps')
                  : tr('{a} · {on} on', {'a': _countLabel(lamps.length, 'lamp', 'lamps'), 'on': on}),
              style: TextStyle(fontSize: 12, color: p.muted)),
          const SizedBox(height: 6),
          _badge(p, lamps),
        ],
      );

  Widget _wide(FloorPalette p, List<Lamp> all) {
    final parts = [room, ...room.subRooms];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _icon(p, all.any((l) => l.isOn)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(roomTypeLabel(room.type).toUpperCase(),
                style: TextStyle(
                    fontSize: 10, letterSpacing: 1, color: p.muted, fontWeight: FontWeight.w700)),
            Text(room.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink)),
          ]),
        ),
        _badge(p, all),
      ]),
      const SizedBox(height: 22),
      IntrinsicHeight(
        child: Row(children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0)
              Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 10), color: p.line),
            Expanded(child: _section(p, parts[i], i == 0)),
          ],
        ]),
      ),
    ]);
  }

  Widget _section(FloorPalette p, Room r, bool main) {
    final lamps = floor.lampsOf(r);
    final on = lamps.where((l) => l.isOn).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(roomIcon(r.type), size: 14, color: on > 0 ? const Color(0xFFE0A21C) : p.muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(main ? tr('Main') : r.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink)),
        ),
      ]),
      const SizedBox(height: 2),
      Text(lamps.isEmpty ? tr('No lamps') : tr('{length} · {on} on', {'length': lamps.length, 'on': on}),
          style: TextStyle(fontSize: 12, color: p.muted)),
    ]);
  }
}

/// The opened room, on top of the floor.
class _RoomSheet extends StatelessWidget {
  const _RoomSheet({
    required this.repo,
    required this.home,
    required this.floor,
    required this.room,
  });

  final HomeRepository repo;
  final Home home;
  final Floor floor;
  final Room room;

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final size = MediaQuery.of(context).size;
    final all = floor.allLampsOf(room);
    final parts = [room, ...room.subRooms];

    Future<void> setAll(bool on) => _send(context, () async {
          for (final l in all) {
            await repo.setLevel(home.index, floor.index, l, on ? 100 : 0);
          }
        });

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: size.height * 0.12, left: 12, right: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 520, maxHeight: size.height * 0.74),
            child: Material(
              color: p.sheet,
              elevation: 10,
              shadowColor: const Color(0x5510262B),
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 8, 8),
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                          color: p.tint(room.type), borderRadius: BorderRadius.circular(14)),
                      child: Icon(roomIcon(room.type), color: p.ink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(room.name,
                            style: TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w800, color: p.ink)),
                        Text(
                            tr('{name} · {a} · {b} on', {'name': floor.name, 'a': _countLabel(all.length, 'lamp', 'lamps'), 'b': all.where((l) => l.isOn).length}),
                            style: TextStyle(color: p.muted, fontSize: 13)),
                      ]),
                    ),
                    IconButton(
                      tooltip: tr('Close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: p.muted),
                    ),
                  ]),
                ),
                if (all.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Row(children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            backgroundColor: FloorPalette.warm,
                            foregroundColor: FloorPalette.onWarm,
                          ),
                          onPressed: () => setAll(true),
                          icon: const Icon(Icons.lightbulb_rounded),
                          label: Text(tr('All on')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            foregroundColor: p.ink,
                            side: BorderSide(color: p.line),
                          ),
                          onPressed: () => setAll(false),
                          icon: const Icon(Icons.lightbulb_outline_rounded),
                          label: Text(tr('All off')),
                        ),
                      ),
                    ]),
                  ),
                if (all.isNotEmpty && floor.partlyShown)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
                    child: Row(children: [
                      Icon(Icons.lock_outline_rounded, size: 16, color: p.muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                            tr('Only part of {name} is shown on this phone, so the wall switch lock buttons are hidden.', {'name': floor.name}),
                            style: TextStyle(color: p.muted, fontSize: 12.5)),
                      ),
                    ]),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                    children: [
                      if (all.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                              tr('No lamps in this room yet. Add them in Operator > Configuration.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.muted)),
                        ),
                      for (final part in parts) ...[
                        if (parts.length > 1 && floor.lampsOf(part).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                            child: Row(children: [
                              Icon(roomIcon(part.type), size: 16, color: p.muted),
                              const SizedBox(width: 6),
                              Text(part == room ? room.name : part.name,
                                  style: TextStyle(
                                      color: p.muted, fontWeight: FontWeight.w700)),
                            ]),
                          ),
                        for (final l in floor.lampsOf(part))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: LampTile(
                              key: ValueKey('${floor.id}/${l.index}'),
                              lamp: l,
                              lockEnabled: !floor.partlyShown,
                              onLevel: (v) => _send(
                                  context, () => repo.setLevel(home.index, floor.index, l, v)),
                              onLock: (v) => _send(
                                  context, () => repo.setLocked(home.index, floor.index, l, v)),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// One lamp, always a dimmer.
///
/// Everything shown comes from what the board answers (`state`, `lockstate`),
/// never from what the app asked (`order`, `locked`). While the finger is on
/// the slider it follows the finger; on release the app writes the order and
/// the slider goes back to the board's `state`. If the board does not change
/// `state`, the slider returns to where it was.
class LampTile extends StatefulWidget {
  const LampTile({
    super.key,
    required this.lamp,
    required this.onLevel,
    required this.onLock,
    this.lockEnabled = true,
  });

  final Lamp lamp;

  /// False when the floor is only partly shown on this phone: the lock
  /// button is hidden.
  final bool lockEnabled;
  final ValueChanged<int> onLevel;
  final ValueChanged<bool> onLock;

  @override
  State<LampTile> createState() => _LampTileState();
}

class _LampTileState extends State<LampTile> {
  static const _answerWait = Duration(seconds: 6);

  double? _drag;
  Timer? _timer;
  bool _late = false;

  @override
  void didUpdateWidget(LampTile old) {
    super.didUpdateWidget(old);
    final l = widget.lamp;
    final waiting = l.pendingLevel != null || l.pendingLock != null;
    final was = old.lamp.pendingLevel != null || old.lamp.pendingLock != null;
    final changed = old.lamp.order != l.order || old.lamp.locked != l.locked;
    if (!waiting) {
      _timer?.cancel();
      _late = false;
    } else if (!was || changed) {
      _startWait();
    }
  }

  @override
  void initState() {
    super.initState();
    final l = widget.lamp;
    if (l.pendingLevel != null || l.pendingLock != null) _startWait();
  }

  void _startWait() {
    _timer?.cancel();
    _late = false;
    _timer = Timer(_answerWait, () {
      if (mounted) setState(() => _late = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = FloorPalette.of(context);
    final l = widget.lamp;
    final on = l.isOn;
    final pending = l.pendingLevel;
    final lockPending = l.pendingLock;
    final shown = _drag?.round() ?? l.state;
    final String status;
    if (pending != null) {
      final what = pending == 0 ? 'off' : '$pending%';
      status = _late
          ? tr('The board did not answer ({what}). Showing the real level.', {'what': what})
          : tr('Sent {what}, waiting for the board', {'what': what});
    } else if (lockPending != null) {
      status = _late
          ? tr('The board did not answer the lock.')
          : (lockPending ? tr('Locking the wall switch...') : tr('Unlocking the wall switch...'));
    } else {
      status = on ? tr('On') : tr('Off');
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: on ? p.tileOn : p.tileOff,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: on ? const Color(0x55FFC857) : p.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Semantics(
            button: true,
            label: on ? tr('Turn {name} off', {'name': l.name}) : tr('Turn {name} on', {'name': l.name}),
            child: GestureDetector(
              onTap: () {
                widget.onLevel(on ? 0 : 100);
                setState(_startWait);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? FloorPalette.warm : p.off,
                  boxShadow: on
                      ? [
                          BoxShadow(
                              color: const Color(0x8CFFC857), blurRadius: 8 + l.state / 4)
                        ]
                      : null,
                ),
                child: Icon(on ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                    color: on ? FloorPalette.onWarm : p.offIcon),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.ink)),
              const SizedBox(height: 2),
              Text(status,
                  maxLines: 2,
                  style: TextStyle(
                      fontSize: 12,
                      color: _late && (pending != null || lockPending != null)
                          ? Theme.of(context).colorScheme.error
                          : (pending != null || lockPending != null)
                              ? const Color(0xFFB7791F)
                              : p.muted)),
            ]),
          ),
          Text('$shown%',
              style: TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w800, color: on ? p.ink : p.muted)),
          const SizedBox(width: 4),
          if (widget.lockEnabled)
            Tooltip(
            message: l.lockstate
                ? tr('Wall switch locked. Tap to unlock.')
                : tr('Wall switch works. Tap to lock it.'),
            child: InkResponse(
              onTap: () {
                widget.onLock(!l.lockstate);
                setState(_startWait);
              },
              radius: 24,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Stack(alignment: Alignment.center, children: [
                  Icon(
                    l.lockstate ? Icons.lock_rounded : Icons.lock_open_rounded,
                    color: l.lockstate ? p.accent : p.muted,
                  ),
                  if (lockPending != null && !_late)
                    SizedBox(
                      width: 34,
                      height: 34,
                      child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                    ),
                ]),
              ),
            ),
          ),
        ]),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: FloorPalette.warm,
            thumbColor: FloorPalette.warm,
            inactiveTrackColor: p.off,
            trackHeight: 8,
          ),
          child: Slider(
            value: (_drag ?? l.state.toDouble()).clamp(0, 100),
            min: 0,
            max: 100,
            divisions: 20,
            label: '$shown%',
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              setState(() => _drag = null);
              widget.onLevel(v.round());
              setState(_startWait);
            },
          ),
        ),
      ]),
    );
  }
}

/// A centered icon, title and text, used for empty and error states.
class HomeMessage extends StatelessWidget {
  const HomeMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(height: 24),
            Text(title,
                textAlign: TextAlign.center,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(body,
                textAlign: TextAlign.center,
                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}
