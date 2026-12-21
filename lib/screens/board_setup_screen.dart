import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/board_ble.dart';
import '../core/board_pop.dart';
import '../core/board_repository.dart';
import '../core/home_repository.dart';
import '../core/i18n.dart';

/// What the Bluetooth setup is for (APP_SPEC v1.1, sections 3 and 4).
enum BoardSetupMode {
  /// First installation (Operator > Boards > Add a board).
  add,

  /// Move a set-up board to another home or floor (double EN press).
  move,

  /// Change only the board's Wi-Fi (Settings > Board Wi-Fi, double EN press).
  wifi,
}

enum _Step { search, connecting, place, wifi, running, done, failed }

/// The Bluetooth setup of a master board, step by step.
class BoardSetupScreen extends StatefulWidget {
  const BoardSetupScreen({
    super.key,
    required this.mode,
    required this.boards,
    required this.homes,
    this.board,
  });

  final BoardSetupMode mode;
  final BoardRepository boards;
  final HomeRepository homes;

  /// The board to move (mode move).
  final Board? board;

  @override
  State<BoardSetupScreen> createState() => _BoardSetupScreenState();
}

class _BoardSetupScreenState extends State<BoardSetupScreen> {
  final _ble = BoardBle();
  _Step _step = _Step.search;

  // Search
  bool _scanning = false;
  List<BleBoard> _found = const [];
  String? _searchProblem;

  // Board
  BleBoard? _bleBoard;
  String? _boardId;
  String? _fw;
  bool _provisioned = false;
  Board? _before;

  // Place
  List<Home> _homeList = const [];
  int? _home;
  int? _floor;
  final _name = TextEditingController();

  // Wi-Fi
  bool _wifiLoading = false;
  List<BoardWifi> _networks = const [];
  String? _ssid;
  final _ssidText = TextEditingController();
  final _wifiPassword = TextEditingController();
  bool _otherNetwork = false;
  static const _other = '\u0000other';
  bool _showPassword = false;

  // Running
  final _lines = <(String, bool?)>[]; // text, done (null = running)
  String? _failure;
  _Step? _retryStep;
  BoardAccount? _account;
  bool _registered = false;
  bool _moved = false;
  bool _committed = false;
  bool _online = false;

  bool get _isAdd => widget.mode == BoardSetupMode.add;
  bool get _isMove => widget.mode == BoardSetupMode.move;

  /// A user made by the owner changes the Wi-Fi of the boards of their own
  /// floors only (v2.3).
  bool get _restricted =>
      widget.mode == BoardSetupMode.wifi && widget.homes.userScope != null;

  /// For [_restricted]: the ids of the boards on the user's floors.
  Set<String>? _allowed;

  bool _onMyFloors(Board? b) =>
      b != null &&
      _homeList.any((h) => h.index == b.home && h.floors.any((f) => f.index == b.floor));

  bool _listed(BleBoard b) {
    if (!_restricted) return true;
    final id = b.boardId;
    // Older names carry no id: checked after connecting.
    return id == null || (_allowed?.contains(id) ?? false);
  }

  String get _title => switch (widget.mode) {
        BoardSetupMode.add => tr('Add a board'),
        BoardSetupMode.move => tr('Move the board'),
        BoardSetupMode.wifi => tr('Board Wi-Fi'),
      };

  @override
  void initState() {
    super.initState();
    _home = widget.board?.home;
    _floor = widget.board?.floor;
    widget.homes.watchHomes().first.then((h) {
      if (!mounted) return;
      setState(() {
        _homeList = h;
        if (_isAdd && h.isNotEmpty) {
          _home ??= h.first.index;
          if (h.first.floors.isNotEmpty) _floor ??= h.first.floors.first.index;
        }
      });
    }).catchError((_) {});
    if (_restricted) {
      Future.wait([widget.homes.watchHomes().first, widget.boards.watchBoards().first]).then((r) {
        final homes = r[0] as List<Home>;
        final boards = r[1] as List<Board>;
        if (!mounted) return;
        setState(() {
          _homeList = homes;
          _allowed = {
            for (final b in boards)
              if (homes.any((h) => h.index == b.home && h.floors.any((f) => f.index == b.floor))) b.id,
          };
        });
      }).catchError((_) {
        if (mounted) setState(() => _allowed = {});
      });
    }
    _search();
  }

  @override
  void dispose() {
    // A setup left before the end: put the database back as it was.
    if (!_committed) {
      final acc = _account;
      final id = _boardId;
      if (_registered && acc != null && id != null) {
        widget.boards.undoRegister(boardId: id, accountUid: acc.uid, before: _before);
      }
      if (_moved && widget.board != null) {
        widget.boards.move(widget.board!, widget.board!.home, widget.board!.floor);
      }
    }
    _ble.disconnect();
    _name.dispose();
    _ssidText.dispose();
    _wifiPassword.dispose();
    super.dispose();
  }

  // ----- 1. Search -----

  Future<void> _search() async {
    setState(() {
      _scanning = true;
      _searchProblem = null;
    });
    try {
      final p = await _ble.permissions();
      if (p != 'granted') {
        setState(() => _searchProblem = switch (p) {
              'bluetooth_off' => tr('Bluetooth is off. Turn it on, then search again.'),
              'no_ble' => tr('This phone has no Bluetooth Low Energy.'),
              _ => tr('Allow "Nearby devices" (Bluetooth) for My Home, then search again.'),
            });
        return;
      }
      final list = await _ble.scan();
      if (mounted) setState(() => _found = list);
    } on BoardBleException catch (e) {
      if (mounted) setState(() => _searchProblem = e.message);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // ----- 2. Connect -----

  Future<void> _connect(BleBoard b, {String? typedPop}) async {
    setState(() {
      _bleBoard = b;
      _step = _Step.connecting;
    });
    final idFromName = b.boardId;
    String? pop = typedPop;
    if (pop == null && idFromName != null) pop = await BoardPop.forBoard(idFromName);
    if (pop == null) {
      pop = await _askPop(firstTry: true);
      if (pop == null) {
        if (mounted) setState(() => _step = _Step.search);
        return;
      }
    }
    try {
      await _ble.connect(b, pop);
      final info = await _ble.sendJson('dev-info', {'v': 1});
      final id = info['deviceId']?.toString();
      if (info['ok'] == false || id == null || !id.startsWith('shm-')) {
        throw BoardBleException('bad_answer');
      }
      if (idFromName != null && idFromName != id) {
        throw _Problem(tr('The board gave another id ({id}) than its name. Contact the installer.', {'id': id}));
      }
      _boardId = id;
      _fw = info['fw']?.toString();
      _provisioned = info['provisioned'] == true;
      _before = await widget.boards.readBoard(id).catchError((_) => null);
      if (!mounted) return;
      await _afterDevInfo();
    } on BoardBleException catch (e) {
      await _ble.disconnect();
      if (!mounted) return;
      if (e.code == 'session_failed') {
        final again = await _askPop(firstTry: false);
        if (again != null && mounted) return _connect(b, typedPop: again);
        if (mounted) setState(() => _step = _Step.search);
        return;
      }
      _fail(e.message, retry: _Step.search);
    } on _Problem catch (e) {
      await _ble.disconnect();
      _fail(e.text, retry: _Step.search);
    } catch (e) {
      await _ble.disconnect();
      _fail(tr('Could not read the board: {e}', {'e': e}), retry: _Step.search);
    }
  }

  Future<void> _afterDevInfo() async {
    switch (widget.mode) {
      case BoardSetupMode.add:
        if (_provisioned) {
          final go = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              icon: const Icon(Icons.info_outline_rounded),
              title: Text(tr('This board is already set up')),
              content: Text(
                  tr('Set it up again from the start? Its old home, floor and sign-in are replaced. To change only the Wi-Fi, use Settings > Board Wi-Fi.')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Set up again'))),
              ],
            ),
          );
          if (go != true) {
            await _ble.disconnect();
            if (mounted) setState(() => _step = _Step.search);
            return;
          }
        }
        if (_before != null) {
          _home = _before!.home;
          _floor = _before!.floor;
          _name.text = _before!.name;
        }
        setState(() => _step = _Step.place);
      case BoardSetupMode.move:
        if (_boardId != widget.board?.id) {
          await _ble.disconnect();
          _fail(tr('This is not the board you chose ({a}). Pick the right one in the list.', {'a': widget.board?.label}), retry: _Step.search);
          return;
        }
        if (!_provisioned) {
          await _ble.disconnect();
          _fail(tr('This board is not set up. Use Operator > Boards > Add a board.'),
              retry: _Step.search);
          return;
        }
        setState(() => _step = _Step.place);
      case BoardSetupMode.wifi:
        if (_restricted && !_onMyFloors(_before)) {
          await _ble.disconnect();
          _fail(tr('This board is not on one of your floors. You can change the Wi-Fi of your floors\' boards only.'),
              retry: _Step.search);
          return;
        }
        if (!_provisioned) {
          await _ble.disconnect();
          _fail(tr('This board is not set up yet. The installer adds it in Operator > Boards > Add a board.'), retry: _Step.search);
          return;
        }
        setState(() => _step = _Step.wifi);
        _loadWifi();
    }
  }

  Future<String?> _askPop({required bool firstTry}) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.key_rounded),
        title: Text(tr('Board code')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(firstTry
              ? tr('The app cannot work out this board\'s code. Type it (test boards use {testPop}).', {'testPop': BoardPop.testPop})
              : tr('The board refused the code. Type the board code to try again (test boards use {testPop}).', {'testPop': BoardPop.testPop})),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('Board code (PoP)')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('Connect'))),
        ],
      ),
    );
    c.dispose();
    return (r == null || r.isEmpty) ? null : r;
  }

  // ----- 3. Wi-Fi -----

  Future<void> _loadWifi() async {
    setState(() => _wifiLoading = true);
    try {
      final n = await _ble.wifiScan();
      if (mounted) setState(() => _networks = n);
    } on BoardBleException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _wifiLoading = false);
    }
  }

  // ----- 4. Run -----

  void _line(String text) => setState(() => _lines.add((text, null)));
  void _lineDone([bool ok = true]) {
    if (_lines.isEmpty) return;
    final (t, _) = _lines.removeLast();
    setState(() => _lines.add((t, ok)));
  }

  void _fail(String text, {required _Step retry}) {
    if (!mounted) return;
    if (_lines.isNotEmpty && _lines.last.$2 == null) _lineDone(false);
    setState(() {
      _failure = text;
      _retryStep = retry;
      _step = _Step.failed;
    });
  }

  Future<void> _run() async {
    setState(() {
      _lines.clear();
      _failure = null;
      _step = _Step.running;
    });
    final id = _boardId!;
    try {
      if (_isAdd) {
        if (_account == null) {
          _line(tr('Creating the board\'s own sign-in'));
          _account = await widget.boards.createBoardAccount(id);
          _lineDone();
        }
        _line(tr('Saving the board in the home'));
        await widget.boards.register(
          boardId: id,
          home: _home!,
          floor: _floor!,
          name: _name.text,
          accountUid: _account!.uid,
        );
        _registered = true;
        _lineDone();
        _line(tr('Sending the Firebase settings to the board'));
        final cloud = widget.boards.cloudSettings();
        final r = await _ble.sendJson('cloud-config', {
          'v': 1,
          'dbUrl': cloud.dbUrl,
          'apiKey': cloud.apiKey,
          'authEmail': _account!.email,
          'authPassword': _account!.password,
          'homeIdx': _home,
          'floor': _floor,
          'tz': 'CET-1',
        });
        _checkOk(r);
        _lineDone();
      } else if (_isMove) {
        _line(tr('Saving the new place'));
        await widget.boards.move(widget.board!, _home!, _floor!);
        _moved = true;
        _lineDone();
        _line(tr('Sending the new place to the board'));
        _checkOk(await _ble.sendJson('cloud-config', {'v': 1, 'homeIdx': _home, 'floor': _floor}));
        _lineDone();
      }
      if (!_isMove) {
        _line(tr('Sending the Wi-Fi to the board'));
        await _ble.wifiConfig(_otherNetwork ? _ssidText.text.trim() : _ssid!, _wifiPassword.text);
        _lineDone();
      }
      _line(tr('Waiting for the board to connect'));
      await _waitStatus();
      _lineDone();
      _line(tr('Saving on the board'));
      final c = await _ble.sendJson('prov-confirm', {'v': 1, 'commit': true});
      if (c['ok'] == false) {
        throw _Problem(c['err'] == 'not_ready'
            ? tr('The board is not ready yet. Try again.')
            : tr('The board refused to save ({a}).', {'a': c['err'] ?? 'error'}));
      }
      _committed = true;
      _lineDone();
      await _ble.disconnect();
      if (_isAdd && _before?.account != null && _before!.account != _account!.uid) {
        try {
          await widget.boards.dropAccount(_before!.account!);
        } catch (_) {}
      }
      _line(tr('Waiting for the board to come online'));
      _online = await _waitOnline(id);
      _lineDone(_online);
      if (mounted) setState(() => _step = _Step.done);
    } on _Problem catch (e) {
      _fail(e.text, retry: e.retry ?? (_isMove ? _Step.place : _Step.wifi));
    } on BoardBleException catch (e) {
      _fail(e.message, retry: _Step.search);
    } catch (e) {
      _fail(tr('Something went wrong: {e}', {'e': e}), retry: _isMove ? _Step.place : _Step.wifi);
    }
  }

  void _checkOk(Map<String, dynamic> r) {
    if (r['ok'] == true) return;
    final field = r['field'];
    throw _Problem(tr('The board refused the settings{a}: {b}.', {'a': field == null ? '' : ' ($field)', 'b': r['err'] ?? tr('error')}));
  }

  /// prov-status every second for up to 60 s (APP_SPEC 3.3 step 8).
  Future<void> _waitStatus() async {
    final end = DateTime.now().add(const Duration(seconds: 60));
    Map<String, dynamic> last = const {};
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) throw _Problem(tr('Stopped.'));
      last = await _ble.sendJson('prov-status', {'v': 1});
      final wifi = last['wifi'];
      final cloud = last['cloud'];
      final floor = last['floor'];
      if (wifi == 'connected' && cloud == 'ok' && floor == 'ok') return;
      if (wifi == 'auth_failed') {
        throw _Problem(tr('The Wi-Fi password is wrong.'), retry: _Step.wifi);
      }
      if (wifi == 'ap_not_found') {
        throw _Problem(tr('The board cannot find this Wi-Fi network. Is it close enough to the router?'), retry: _Step.wifi);
      }
      if (cloud == 'auth_failed') {
        throw _Problem(tr('Firebase refused the board\'s sign-in. Check that Email/Password sign-in is on in Firebase.'));
      }
      if (cloud == 'permission_denied') {
        throw _Problem(tr('The database refused the board. Install the v2.0 database rules (Operator > Boards shows how).'));
      }
      if (floor == 'floor_missing') {
        throw _Problem(tr('The board cannot find this floor in the database.'),
            retry: _isAdd || _isMove ? _Step.place : _Step.wifi);
      }
    }
    if (last['wifi'] != 'connected') {
      throw _Problem(tr('The board did not join the Wi-Fi in 60 seconds.'), retry: _Step.wifi);
    }
    throw _Problem(last['cloud'] == 'unreachable'
        ? tr('The board joined the Wi-Fi but cannot reach Firebase (no internet?).')
        : tr('The board did not finish connecting in 60 seconds.'));
  }

  /// Waits for a fresh lastSeen after the reboot (APP_SPEC 3.3 step 10).
  Future<bool> _waitOnline(String id) async {
    final since = await widget.boards.serverNowMs();
    try {
      await widget.boards
          .watchBoard(id)
          .firstWhere((b) => b != null && (b.lastSeen ?? 0) > since - 5000)
          .timeout(const Duration(seconds: 75));
      return true;
    } catch (_) {
      return false;
    }
  }

  // ----- UI -----

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step != _Step.running,
      child: Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: SafeArea(
          child: switch (_step) {
            _Step.search => _searchView(),
            _Step.connecting => _busyView(tr('Connecting to {a}...', {'a': _bleBoard?.name ?? tr('the board')})),
            _Step.place => _placeView(),
            _Step.wifi => _wifiView(),
            _Step.running => _runView(),
            _Step.done => _doneView(),
            _Step.failed => _failedView(),
          },
        ),
      ),
    );
  }

  Widget _busyView(String text) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(text),
        ]),
      );

  Widget _hint(String text) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline_rounded, color: scheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
              child: Text(text, style: TextStyle(color: scheme.onSecondaryContainer))),
        ]),
      ),
    );
  }

  Widget _searchView() {
    final scheme = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(20), children: [
      _hint(switch (widget.mode) {
        BoardSetupMode.add =>
          tr('A new board (or one after a factory reset) is ready at once. Stay close to it.'),
        BoardSetupMode.move || BoardSetupMode.wifi =>
          tr('On the board, press EN twice (less than 5 seconds apart). Its Bluetooth then stays on for 10 minutes. Stay close to it.'),
      }),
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
      if (_searchProblem != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_searchProblem!, style: TextStyle(color: scheme.error)),
        ),
      if (!_scanning && !_found.any(_listed) && _searchProblem == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(tr('No board found. Check that it is powered and in setup mode, then search again.'),
              textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
      if (_restricted)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(tr('Only the boards of your floors are listed.'),
              style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
      for (final b in _found.where(_listed))
        Card(
          child: ListTile(
            leading: const Icon(Icons.developer_board_rounded),
            title: Text(b.name),
            subtitle: Text(_isMove && b.boardId == widget.board?.id
                ? tr('This is the board to move · {a}', {'a': _signal(b.rssi)})
                : _signal(b.rssi)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _scanning ? null : () => _connect(b),
          ),
        ),
    ]);
  }

  static String _signal(int rssi) => rssi >= -60
      ? tr('Strong signal')
      : rssi >= -75
          ? tr('Good signal')
          : tr('Weak signal, come closer');

  Widget _placeView() {
    final home = [for (final h in _homeList) if (h.index == _home) h].firstOrNull;
    final floors = home?.floors ?? const <Floor>[];
    final floorOk = floors.any((f) => f.index == _floor);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(tr('Board {a}{b}', {'a': _boardId ?? '', 'b': _fw == null ? '' : tr(' · firmware {fw}', {'fw': _fw})}),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height: 16),
      DropdownButtonFormField<int>(
        initialValue: _homeList.any((h) => h.index == _home) ? _home : null,
        decoration: InputDecoration(labelText: tr('Home')),
        items: [
          for (final h in _homeList) DropdownMenuItem(value: h.index, child: Text(h.name)),
        ],
        onChanged: (v) => setState(() {
          _home = v;
          final fl = [for (final h in _homeList) if (h.index == v) h].firstOrNull?.floors;
          _floor = (fl == null || fl.isEmpty) ? null : fl.first.index;
        }),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        key: ValueKey('floors$_home'),
        initialValue: floorOk ? _floor : null,
        decoration: InputDecoration(labelText: tr('Floor this board controls')),
        items: [
          for (final f in floors) DropdownMenuItem(value: f.index, child: Text(f.name)),
        ],
        onChanged: (v) => setState(() => _floor = v),
      ),
      if (_isAdd) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: tr('Board name (optional)'),
            hintText: tr('Ground floor master'),
          ),
        ),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _home == null || !floorOk
            ? null
            : () {
                if (_isMove) {
                  _run();
                } else {
                  setState(() => _step = _Step.wifi);
                  if (_networks.isEmpty) _loadWifi();
                }
              },
        child: Text(_isMove ? tr('Move the board') : tr('Next: Wi-Fi')),
      ),
    ]);
  }

  Widget _wifiView() {
    final scheme = Theme.of(context).colorScheme;
    final ready = _otherNetwork ? _ssidText.text.trim().isNotEmpty : _ssid != null;
    return ListView(padding: const EdgeInsets.all(20), children: [
      Row(children: [
        Expanded(
          child: Text(tr('Wi-Fi networks the board sees'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (_wifiLoading)
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        else
          IconButton(onPressed: _loadWifi, icon: const Icon(Icons.refresh_rounded)),
      ]),
      const SizedBox(height: 8),
      RadioGroup<String>(
        groupValue: _otherNetwork ? _other : _ssid,
        onChanged: (v) => setState(() {
          _otherNetwork = v == _other;
          if (!_otherNetwork) _ssid = v;
        }),
        child: Column(children: [
          for (final n in _networks)
            RadioListTile<String>(
              value: n.ssid,
              title: Text(n.ssid),
              subtitle: Text(n.open ? tr('Open network · {a}', {'a': _signal(n.rssi)}) : _signal(n.rssi)),
              secondary: Icon(n.rssi >= -60
                  ? Icons.wifi_rounded
                  : n.rssi >= -75
                      ? Icons.wifi_2_bar_rounded
                      : Icons.wifi_1_bar_rounded),
            ),
          RadioListTile<String>(
            value: _other,
            title: Text(tr('Other network (hidden)')),
          ),
        ]),
      ),
      if (_otherNetwork)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _ssidText,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('Network name')),
          ),
        ),
      TextField(
        controller: _wifiPassword,
        obscureText: !_showPassword,
        decoration: InputDecoration(
          labelText: tr('Wi-Fi password'),
          suffixIcon: IconButton(
            onPressed: () => setState(() => _showPassword = !_showPassword),
            icon: Icon(_showPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(tr('The board works on 2.4 GHz Wi-Fi.'),
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: ready ? _run : null,
        child: Text(_isAdd ? tr('Set up the board') : tr('Send the new Wi-Fi')),
      ),
    ]);
  }

  Widget _progressList() => Column(children: [
        for (final (t, ok) in _lines)
          ListTile(
            leading: ok == null
                ? const SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(ok ? Icons.check_circle_rounded : Icons.error_rounded,
                    color: ok ? const Color(0xFF2E9E4F) : Theme.of(context).colorScheme.error),
            title: Text(t),
          ),
      ]);

  Widget _runView() => ListView(padding: const EdgeInsets.all(20), children: [
        _progressList(),
        const SizedBox(height: 16),
        Text(tr('Keep the phone close to the board.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]);

  Widget _doneView() {
    final scheme = Theme.of(context).colorScheme;
    final text = switch (widget.mode) {
      BoardSetupMode.add => _online
          ? tr('The board is set up and online.')
          : tr('The board is set up, but it is not online yet. Check it in Operator > Boards in a minute.'),
      BoardSetupMode.move => _online
          ? tr('The board now controls its new floor and is online.')
          : tr('The board was moved, but it is not online yet. Check it in a minute.'),
      BoardSetupMode.wifi => _online
          ? tr('The board uses the new Wi-Fi and is online.')
          : tr('The board saved the new Wi-Fi, but it is not online yet. Check it in a minute.'),
    };
    return ListView(padding: const EdgeInsets.all(20), children: [
      _progressList(),
      const SizedBox(height: 16),
      Icon(_online ? Icons.check_circle_rounded : Icons.schedule_rounded,
          size: 56, color: _online ? const Color(0xFF2E9E4F) : const Color(0xFFB7791F)),
      const SizedBox(height: 12),
      Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        style: FilledButton.styleFrom(backgroundColor: scheme.primary),
        child: Text(tr('Done')),
      ),
    ]);
  }

  Widget _failedView() {
    final scheme = Theme.of(context).colorScheme;
    final retry = _retryStep ?? _Step.search;
    return ListView(padding: const EdgeInsets.all(20), children: [
      if (_lines.isNotEmpty) _progressList(),
      const SizedBox(height: 16),
      Icon(Icons.error_outline_rounded, size: 56, color: scheme.error),
      const SizedBox(height: 12),
      Text(_failure ?? tr('Something went wrong.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () {
          setState(() => _step = retry);
          if (retry == _Step.search) _search();
          if (retry == _Step.wifi && _networks.isEmpty) _loadWifi();
        },
        child: Text(switch (retry) {
          _Step.wifi => tr('Change the Wi-Fi'),
          _Step.place => tr('Change the home or floor'),
          _ => tr('Search again'),
        }),
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Close'))),
    ]);
  }
}

class _Problem implements Exception {
  _Problem(this.text, {this.retry});
  final String text;
  final _Step? retry;
}
