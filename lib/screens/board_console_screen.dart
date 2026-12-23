import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/board_ble.dart';
import '../core/board_console.dart';
import '../core/board_status.dart';
import '../core/i18n.dart';
import 'board_connect.dart';

/// Operator > Console: what a board is doing, read over Bluetooth, so it also
/// works when the board is offline (APP_SPEC v1.6, section 8). First five
/// chips with the fix for each problem; the log and the commands are under
/// Details.
class BoardConsoleScreen extends StatefulWidget {
  const BoardConsoleScreen({super.key, this.labelOf, this.ble});

  /// The name of a board the home already knows, or null.
  final String? Function(String boardId)? labelOf;

  /// For the tests.
  final BoardBle? ble;

  @override
  State<BoardConsoleScreen> createState() => _BoardConsoleScreenState();
}

class _BoardConsoleScreenState extends State<BoardConsoleScreen> {
  /// The board keeps Bluetooth open this long at most while the console is
  /// used (8.1). Firmware before 1.3.1 does not say how much is left, so the
  /// app counts from the moment it connected: the real time can be shorter.
  static const _bleLimit = Duration(minutes: 60);

  static const _quick = ['diag', 'stats', 'info', 'fw'];
  static const _more = ['help', 'sim', 'trace on', 'trace off', 'resync', 'order ', 'lock '];

  late final BoardBle _ble = widget.ble ?? BoardBle();
  late final _console = BoardConsole(_ble.sendJson)..addListener(_onLines);

  bool _scanning = false;
  List<BleBoard> _found = const [];
  String? _problem;

  BleBoard? _board;
  BoardInfo? _info;
  bool _connecting = false;
  DateTime? _connectedAt;
  Timer? _clock;

  bool _detailsOpen = false;
  final _scroll = ScrollController();
  bool _follow = true;
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _search();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _console.dispose();
    _ble.disconnect();
    _scroll.dispose();
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  String _label(BleBoard b) {
    final id = b.boardId;
    return (id == null ? null : widget.labelOf?.call(id)) ?? b.name;
  }

  Future<void> _search() async {
    setState(() {
      _scanning = true;
      _problem = null;
    });
    final r = await findBoards(_ble);
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _found = r.boards;
      _problem = r.problem;
    });
  }

  /// Connects to [b], then reads its log until the link ends.
  Future<void> _open(BleBoard b) async {
    final again = _board != null;
    setState(() {
      _board = b;
      _connecting = true;
      _problem = null;
    });
    String? problem;
    try {
      final info = await openBoardSession(context, _ble, b);
      if (!mounted) return;
      if (info == null) {
        setState(() {
          _connecting = false;
          if (!again) _board = null;
        });
        return;
      }
      if (again) {
        _console.addNote(tr('--- Connected again. The board repeats its last lines. ---'));
      }
      setState(() {
        _info = info;
        _connecting = false;
        _connectedAt = DateTime.now();
      });
      _clock?.cancel();
      _clock = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) setState(() {});
      });
      await _console.run();
    } on BoardBleException catch (e) {
      problem = e.message;
    } on BoardIdMismatch catch (e) {
      problem = e.message;
    } catch (e) {
      problem = tr('Could not read the board: {e}', {'e': e});
    }
    if (!mounted) return;
    _clock?.cancel();
    await _ble.disconnect();
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _problem = problem;
      if (_info == null) _board = null; // never connected: back to the list
    });
  }

  // ----- Log -----

  void _onScroll() {
    final p = _scroll.position;
    final follow = p.pixels >= p.maxScrollExtent - 40;
    if (follow != _follow) setState(() => _follow = follow);
  }

  void _onLines() {
    if (!mounted) return;
    setState(() {});
    if (_follow) _toEnd();
  }

  /// The height of a long list is an estimate until its end is laid out, so
  /// go again until the end stays put.
  void _toEnd([int tries = 5]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      if (p.pixels >= p.maxScrollExtent) return;
      _scroll.jumpTo(p.maxScrollExtent);
      if (tries > 1) {
        _toEnd(tries - 1);
        WidgetsBinding.instance.scheduleFrame();
      }
    });
  }

  Future<void> _copyAll() async {
    final info = _info;
    final status = _console.status;
    final head = [
      if (_board != null) _label(_board!),
      if (info != null) info.id,
      if (info?.fw != null) tr('fw {fw}', {'fw': info!.fw}),
    ].join(' · ');
    await Clipboard.setData(ClipboardData(
        text: [head, if (status != null) status.asText, _console.asText].join('\n')));
    if (mounted) _snack(tr('The log is copied. Paste it in a message.'));
  }

  // ----- Commands -----

  void _snack(String t, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ));
  }

  Future<void> _command(String text) async {
    final line = text.trim();
    if (line.isEmpty) return;
    try {
      final err = await _console.command(line);
      if (!mounted) return;
      if (err == null) {
        if (_input.text.trim() == line) _input.clear();
        _follow = true;
        _toEnd();
        return;
      }
      _snack(
          switch (err) {
            'not_allowed' => tr('The board does not allow "{line}" over Bluetooth.', {'line': line}),
            'unknown' => tr('The board does not know "{line}". Try "help".', {'line': line}),
            'too_long' => tr('This command is too long.'),
            'busy' => tr('The board is busy. Try again in a moment.'),
            _ => tr('The board refused the command ({err}).', {'err': err}),
          },
          error: true);
    } on BoardBleException catch (e) {
      if (mounted) _snack(e.message, error: true);
    }
  }

  void _pickMore(String c) {
    if (!c.endsWith(' ')) {
      _command(c);
      return;
    }
    // "order" and "lock" need a lamp number and a value: the person types them.
    _input.value =
        TextEditingValue(text: c, selection: TextSelection.collapsed(offset: c.length));
    _inputFocus.requestFocus();
  }

  // ----- UI -----

  @override
  Widget build(BuildContext context) {
    final open = _info != null;
    // Older firmware has no status: only the log can be shown.
    final canStatus = _console.statusSupported;
    final details = open && (_detailsOpen || !canStatus);
    return PopScope(
      canPop: !details || !canStatus,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _detailsOpen = false);
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(open ? _label(_board!) : tr('Console'), overflow: TextOverflow.ellipsis),
        actions: [
          if (details) ...[
            IconButton(
              tooltip: tr('Clear the screen'),
              onPressed: _console.lines.isEmpty ? null : _console.clear,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
            TextButton.icon(
              onPressed: _console.lines.isEmpty ? null : _copyAll,
              icon: const Icon(Icons.copy_all_rounded),
              label: Text(tr('Copy all')),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: !open
            ? _searchView()
            : details
                ? _consoleView()
                : _statusView(),
      ),
      ),
    );
  }

  Widget _searchView() {
    final scheme = Theme.of(context).colorScheme;
    if (_connecting) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(tr('Connecting to {a}...', {'a': _label(_board!)})),
        ]),
      );
    }
    return ListView(padding: const EdgeInsets.all(20), children: [
      Card(
        color: scheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.bluetooth_rounded, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(openBluetoothHelp,
                  style: TextStyle(color: scheme.onSecondaryContainer)),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: Text(tr('Boards nearby'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (_scanning)
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        else
          TextButton.icon(
            onPressed: _search,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(tr('Search again')),
          ),
      ]),
      if (_problem != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_problem!, style: TextStyle(color: scheme.error)),
        ),
      if (!_scanning && _found.isEmpty && _problem == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(tr('No board found. Check that it is powered and that its Bluetooth is open, then search again.'),
              textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
      for (final b in _found)
        Card(
          child: ListTile(
            leading: const Icon(Icons.developer_board_rounded),
            title: Text(_label(b)),
            subtitle: Text([if (_label(b) != b.name) b.name, signalText(b.rssi)].join(' · ')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _scanning ? null : () => _open(b),
          ),
        ),
    ]);
  }

  Widget _status() {
    final scheme = Theme.of(context).colorScheme;
    if (_connecting) {
      return Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        Expanded(child: Text(tr('Connecting to {a}...', {'a': _label(_board!)}))),
      ]);
    }
    if (!_console.running) {
      return Row(children: [
        Icon(Icons.bluetooth_disabled_rounded, color: scheme.error),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${_problem ?? tr('The Bluetooth link to the board was lost.')}\n$openBluetoothHelp',
            style: TextStyle(color: scheme.error, fontSize: 13),
          ),
        ),
        TextButton(onPressed: () => _open(_board!), child: Text(tr('Connect'))),
      ]);
    }
    final bleLeft = _console.status?.bleLeft;
    final left = _bleLimit - DateTime.now().difference(_connectedAt!);
    final fw = _console.status?.fw ?? _info?.fw;
    return Row(children: [
      Icon(Icons.bluetooth_connected_rounded, size: 20, color: scheme.primary),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          bleLeft != null
              ? bleLeft < 0
                  ? tr('Bluetooth stays on')
                  : tr('Bluetooth closes in {t}', {
                      't': '${bleLeft ~/ 60}:${(bleLeft % 60).toString().padLeft(2, '0')}'
                    })
              : left.inMinutes < 1
                  ? tr('Bluetooth is about to close')
                  : tr('Bluetooth open, {m} min left at most', {'m': left.inMinutes}),
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      ),
      if (fw != null)
        Text(tr('fw {fw}', {'fw': fw}),
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
    ]);
  }

  /// The simple view: five chips, then what to do.
  Widget _statusView() {
    final scheme = Theme.of(context).colorScheme;
    final s = _console.status;
    Widget card(IconData icon, Color color, String text) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(child: Text(text)),
              ]),
            ),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      _status(),
      const SizedBox(height: 16),
      if (s == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
              _console.running || _connecting
                  ? tr('Reading the board...')
                  : tr('No answer from the board yet.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant)),
        )
      else
        // Grey while the link is lost: these are the last known values.
        Opacity(
          opacity: _console.running ? 1 : 0.45,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in s.chips) _StatusChipView(c),
            ]),
            if (s.updateNote != null)
              card(Icons.system_update_rounded, _StatusChipView.amber, s.updateNote!),
            for (final f in s.fixes) card(Icons.build_rounded, _StatusChipView.red, f),
            if (s.allGood)
              card(Icons.check_circle_rounded, _StatusChipView.green, tr('Everything works.')),
          ]),
        ),
      const SizedBox(height: 16),
      Card(
        child: ListTile(
          leading: const Icon(Icons.terminal_rounded),
          title: Text(tr('Details')),
          subtitle: Text(tr('Log and test commands')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () {
            setState(() {
              _detailsOpen = true;
              _follow = true;
            });
            _toEnd();
          },
        ),
      ),
    ]);
  }

  Widget _consoleView() {
    final scheme = Theme.of(context).colorScheme;
    final ready = _console.running;
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: _status()),
      if (!_console.statusSupported)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(tr('This board shows its log only. The simple view needs firmware 1.3.1.'),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
        ),
      Expanded(
        child: Stack(children: [
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFF0B1D26),
              child: _console.lines.isEmpty
                  ? Center(
                      child: Text(ready ? tr('Waiting for the log...') : tr('No lines'),
                          style: const TextStyle(color: Color(0xFF9FB4BC))),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      itemCount: _console.lines.length,
                      itemBuilder: (_, i) => _LogLine(_console.lines[i]),
                    ),
            ),
          ),
          if (!_follow && _console.lines.isNotEmpty)
            Positioned(
              right: 12,
              bottom: 12,
              child: FloatingActionButton.small(
                tooltip: tr('Go to the last line'),
                onPressed: _toEnd,
                child: const Icon(Icons.arrow_downward_rounded),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: [
            for (final c in _quick)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(label: Text(c), onPressed: ready ? () => _command(c) : null),
              ),
            PopupMenuButton<String>(
              enabled: ready,
              tooltip: tr('More commands'),
              onSelected: _pickMore,
              itemBuilder: (_) => [
                for (final c in _more)
                  PopupMenuItem(
                    value: c,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(switch (c) {
                        'order ' => 'order <lamp> <0-100>',
                        'lock ' => 'lock <lamp> <0|1>',
                        _ => c,
                      }),
                      subtitle: Text(switch (c) {
                        'help' => tr('List of commands'),
                        'sim' => tr('Presence simulator status'),
                        'trace on' => tr('More lines in the log'),
                        'trace off' => tr('Fewer lines in the log'),
                        'resync' => tr('Ask the STM32 for all lamp states again'),
                        'order ' => tr('Test a lamp: it really changes'),
                        _ => tr('Test the lock of a lamp'),
                      }),
                    ),
                  ),
              ],
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: TextField(
          controller: _input,
          focusNode: _inputFocus,
          enabled: ready,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textInputAction: TextInputAction.send,
          style: const TextStyle(fontFamily: 'monospace'),
          onEditingComplete: () {}, // keep the keyboard open
          onSubmitted: _command,
          decoration: InputDecoration(
            hintText: tr('Command'),
            suffixIcon: IconButton(
              tooltip: tr('Send'),
              onPressed: ready ? () => _command(_input.text) : null,
              icon: const Icon(Icons.send_rounded),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _StatusChipView extends StatelessWidget {
  const _StatusChipView(this.chip);
  final StatusChip chip;

  static const green = Color(0xFF2E9E4F);
  static const amber = Color(0xFFB7791F);
  static const red = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (chip.level) {
      StatusLevel.good => (green, Icons.check_circle_rounded),
      StatusLevel.busy => (amber, Icons.schedule_rounded),
      StatusLevel.problem => (red, Icons.error_rounded),
      StatusLevel.unknown => (const Color(0xFF607D8B), Icons.help_rounded),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: Colors.white, size: 22),
        const SizedBox(width: 8),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(chip.name,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(chip.text, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine(this.line);
  final ConsoleLine line;

  @override
  Widget build(BuildContext context) {
    // On the console's dark background, in both themes.
    final color = switch (line.level) {
      ConsoleLevel.error => const Color(0xFFFF8A80),
      ConsoleLevel.warning => const Color(0xFFFFC857),
      ConsoleLevel.info => const Color(0xFF8FE3B0),
      ConsoleLevel.echo => const Color(0xFF7CD4FF),
      ConsoleLevel.note => const Color(0xFF9FB4BC),
      ConsoleLevel.other => const Color(0xFFE3ECEF),
    };
    final text = Text(
      line.text,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 12,
        height: 1.35,
        color: color,
        fontWeight: line.level == ConsoleLevel.echo ? FontWeight.w700 : null,
      ),
    );
    if (line.hint == null) return text;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      text,
      Container(
        margin: const EdgeInsets.only(top: 2, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF17323E),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lightbulb_outline_rounded, size: 16, color: Color(0xFFFFC857)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(line.hint!,
                style: const TextStyle(color: Color(0xFFE3ECEF), fontSize: 13)),
          ),
        ]),
      ),
    ]);
  }
}
