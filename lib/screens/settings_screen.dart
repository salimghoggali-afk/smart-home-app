import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:material_ui/material_ui.dart';

import '../core/admin_lock.dart';
import '../core/auth_service.dart';
import '../core/board_repository.dart';
import '../core/display_settings.dart';
import '../core/firebase_link_config.dart';
import '../core/home_repository.dart';
import '../core/visibility_settings.dart';
import '../ui/room_icons.dart';
import 'board_setup_screen.dart';
import 'share_qr_sheet.dart';
import '../core/i18n.dart';

const appVersion = '2.2.0';

Widget _section(BuildContext context, String t) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(t.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.primary, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
  );
}

/// Settings > Profile: the signed-in person's account.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.user,
    required this.lock,
    required this.config,
    required this.isOwner,
  });

  final User user;
  final AdminLock lock;
  final FirebaseLinkConfig config;
  final bool isOwner;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String? _name;

  DatabaseReference get _nameRef =>
      FirebaseDatabase.instance.ref('users/${widget.user.uid}/name');

  @override
  void initState() {
    super.initState();
    _nameRef.get().then((s) {
      if (mounted) setState(() => _name = (s.value as String?) ?? '');
    }).catchError((_) {
      if (mounted) setState(() => _name = '');
    });
  }

  Future<void> _editName() async {
    final c = TextEditingController(text: _name);
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Your name')),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: tr('Name')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text(tr('Save'))),
        ],
      ),
    );
    if (v == null) return;
    try {
      await _nameRef.set(v);
      if (mounted) setState(() => _name = v);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Could not save the name.'))));
      }
    }
  }

  Future<void> _changePassword() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ChangePasswordSheet(lock: widget.lock),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Your password was changed.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final name = _name;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              (name != null && name.isNotEmpty ? name : widget.user.email ?? '?')
                  .substring(0, 1)
                  .toUpperCase(),
              style: text.headlineMedium?.copyWith(color: scheme.onPrimaryContainer),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(name == null || name.isEmpty ? tr('No name yet') : name,
            textAlign: TextAlign.center,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        Text(widget.isOwner ? tr('Owner of this home') : tr('User'),
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        _section(context, tr('Account')),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: Text(tr('Name')),
              subtitle: Text(name == null ? '…' : (name.isEmpty ? tr('Add your name') : name)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: name == null ? null : _editName,
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.mail_outline_rounded),
              title: Text(tr('Email')),
              subtitle: Text(widget.user.email ?? ''),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.password_rounded),
              title: Text(tr('Change my password')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _changePassword,
            ),
          ]),
        ),
        _section(context, tr('Linked home')),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.cloud_done_outlined),
              title: Text(widget.config.projectId),
              subtitle: Text(widget.config.databaseUrl ?? tr('No database URL')),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            // Links another phone to this home with this account.
            ListTile(
              leading: const Icon(Icons.qr_code_2_rounded),
              title: Text(tr('Show my QR code')),
              subtitle: Text(tr('To use your account on another phone')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showShareQr(context,
                  config: widget.config, email: widget.user.email ?? '', name: name),
            ),
          ]),
        ),
        _section(context, tr('About')),
        Card(
          child: Column(children: [
            ListTile(
              leading: Icon(Icons.info_outline_rounded),
              title: Text('My Home'),
              subtitle: Text(tr('Version {appVersion}', {'appVersion': appVersion})),
            ),
            Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: Icon(Icons.design_services_outlined),
              title: Text(tr('Designed by')),
              subtitle: Text(tr('Mr. Karim HADDAD')),
            ),
          ]),
        ),
      ],
    );
  }
}

/// Settings > Display: theme and text size for this phone.
class DisplayScreen extends StatelessWidget {
  const DisplayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final d = DisplaySettings.instance;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          _section(context, tr('Theme')),
          SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_outlined),
                  label: Text(tr('Auto'))),
              ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text(tr('Light'))),
              ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text(tr('Dark'))),
            ],
            selected: {d.mode},
            onSelectionChanged: (s) => d.setMode(s.first),
          ),
          const SizedBox(height: 8),
          Text(tr('Auto follows the phone setting.'),
              style: Theme.of(context).textTheme.bodySmall),
          _section(context, tr('Text size')),
          Card(
            child: RadioGroup<double>(
              groupValue: d.textScale,
              onChanged: (v) {
                if (v != null) d.setTextScale(v);
              },
              child: Column(children: [
                for (final e in DisplaySettings.textScales.entries)
                  RadioListTile<double>(
                    value: e.value,
                    title: Text(tr(e.key), textScaler: TextScaler.linear(e.value / d.textScale)),
                  ),
              ]),
            ),
          ),
          _section(context, tr('Language')),
          Card(
            child: RadioGroup<String>(
              groupValue: d.languageChoice ?? 'phone',
              onChanged: (v) {
                if (v != null) d.setLanguage(v == 'phone' ? null : v);
              },
              child: Column(children: [
                RadioListTile<String>(value: 'phone', title: Text(tr('Same as the phone'))),
                // Each language is written in itself, so anyone can find theirs.
                const RadioListTile<String>(value: 'en', title: Text('English')),
                const RadioListTile<String>(value: 'fr', title: Text('Français')),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Settings > Shown on this phone: choose, for each home, whether this phone
/// shows all of it, only some rooms, or nothing. Opens only with the
/// signed-in account's password, so whoever uses the phone cannot undo it.
class VisibilityScreen extends StatefulWidget {
  const VisibilityScreen({super.key, required this.repo});
  final HomeRepository repo;

  @override
  State<VisibilityScreen> createState() => _VisibilityScreenState();
}

class _VisibilityScreenState extends State<VisibilityScreen> {
  final v = VisibilitySettings.instance;
  late int _editing = v.selectedHome;
  late final Stream<List<Home>> _homes = widget.repo.watchHomes();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: v,
      builder: (context, _) => StreamBuilder<List<Home>>(
        stream: _homes,
        builder: (context, snap) {
          final homes = snap.data ?? const <Home>[];
          Home? home;
          for (final h in homes) {
            if (h.index == _editing) home = h;
          }
          home ??= homes.isEmpty ? null : homes.first;
          final mode = home == null ? HomeShow.all : v.modeOf(home.index);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Text(
                tr('Choose what this phone shows. Use it, for example, on a child\'s phone to show only their room, or to hide a home. The choice is saved on this phone only, and only your password can change it.'),
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (home == null) ...[
                const SizedBox(height: 24),
                snap.connectionState == ConnectionState.waiting
                    ? const Center(child: CircularProgressIndicator())
                    : Text(tr('No home yet. Create it in Operator > Configuration.')),
              ] else ...[
                if (homes.length > 1) ...[
                  _section(context, tr('Home')),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final h in homes)
                      ChoiceChip(
                        avatar: Icon(
                            v.modeOf(h.index) == HomeShow.hidden
                                ? Icons.visibility_off_outlined
                                : Icons.home_outlined,
                            size: 18),
                        label: Text(h.name),
                        selected: h.index == home.index,
                        onSelected: (_) => setState(() => _editing = h.index),
                      ),
                  ]),
                ],
                const SizedBox(height: 12),
                Card(
                  child: RadioGroup<HomeShow>(
                    groupValue: mode,
                    onChanged: (x) {
                      if (x != null) v.setMode(home!.index, x);
                    },
                    child: Column(children: [
                      RadioListTile<HomeShow>(
                        value: HomeShow.all,
                        title: Text(tr('Show the whole home')),
                      ),
                      RadioListTile<HomeShow>(
                        value: HomeShow.chosen,
                        title: Text(tr('Show only the rooms I choose')),
                        subtitle: Text(tr('Rooms added later stay hidden until you tick them.')),
                      ),
                      if (homes.length > 1)
                        RadioListTile<HomeShow>(
                          value: HomeShow.hidden,
                          title: Text(tr('Hide this home on this phone')),
                          subtitle: Text(tr('It is left out of the home list.')),
                        ),
                    ]),
                  ),
                ),
                if (mode == HomeShow.chosen) ...[
                  _section(context, tr('Rooms shown on this phone')),
                  if (home.roomCount == 0)
                    Text(tr('No rooms yet. Add them in Operator > Configuration.'))
                  else
                    for (final f in home.floors)
                      if (f.rooms.isNotEmpty)
                        Card(
                          child: Column(children: [
                            ListTile(
                              title: Text(f.name,
                                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                              trailing: TextButton(
                                onPressed: () {
                                  final ids = f.rooms.map((r) => r.id).toSet();
                                  final all = ids.every(v.shownRooms.contains);
                                  v.setRooms(all
                                      ? v.shownRooms.difference(ids)
                                      : v.shownRooms.union(ids));
                                },
                                child: Text(f.rooms.every((r) => v.shownRooms.contains(r.id))
                                    ? tr('Hide all')
                                    : tr('Show all')),
                              ),
                            ),
                            for (final r in f.rooms)
                              CheckboxListTile(
                                secondary: Icon(roomIcon(r.type)),
                                title: Text(r.name),
                                subtitle: Text(r.subRooms.isEmpty
                                    ? roomTypeLabel(r.type)
                                    : tr('{a}, with {b}', {'a': roomTypeLabel(r.type), 'b': r.subRooms.map((x) => x.name).join(', ')})),
                                value: v.shownRooms.contains(r.id),
                                onChanged: (on) {
                                  final next = {...v.shownRooms};
                                  on == true ? next.add(r.id) : next.remove(r.id);
                                  v.setRooms(next);
                                },
                              ),
                          ]),
                        ),
                  const SizedBox(height: 8),
                  Text(
                    tr('A room is shown with its sub-rooms and lamps. Choosing single devices inside a room can be added later.'),
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Settings > Board Wi-Fi: changes only the Wi-Fi of a board that is
/// already set up (APP_SPEC v1.1, section 4 A), over Bluetooth.
class BoardWifiScreen extends StatelessWidget {
  const BoardWifiScreen({super.key, required this.boards, required this.homes});
  final BoardRepository boards;
  final HomeRepository homes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget step(IconData icon, String body) => ListTile(
          leading: Icon(icon, color: scheme.primary),
          title: Text(body, style: text.bodyMedium),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Icon(Icons.bluetooth_searching_rounded, size: 48, color: scheme.primary),
              const SizedBox(height: 12),
              Text(tr('Change the board\'s Wi-Fi'),
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                tr('Use this when the home\'s Wi-Fi name or password changed. Do it for each floor\'s board.'),
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ]),
          ),
        ),
        _section(context, tr('How it works')),
        Card(
          child: Column(children: [
            step(Icons.touch_app_outlined,
                tr('On the board, press EN twice (less than 5 seconds apart). Its Bluetooth stays on for 10 minutes.')),
            step(Icons.bluetooth_rounded, tr('The phone finds the board nearby over Bluetooth.')),
            step(Icons.wifi_rounded, tr('Choose the Wi-Fi network and type its password.')),
            step(Icons.check_circle_outline_rounded, tr('The board joins the network and the app confirms it.')),
          ]),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => BoardSetupScreen(
              mode: BoardSetupMode.wifi,
              boards: boards,
              homes: homes,
            ),
          )),
          icon: const Icon(Icons.bluetooth_rounded),
          label: Text(tr('Find the board')),
        ),
      ],
    );
  }
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet({required this.lock});
  final AdminLock lock;

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_a.text.length < 8) {
      setState(() => _error = tr('Use at least 8 characters.'));
      return;
    }
    if (_a.text != _b.text) {
      setState(() => _error = tr('The passwords do not match.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.lock.changeOwnPassword(_a.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Change my password'),
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextField(
            controller: _a,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('New password')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _b,
            obscureText: true,
            decoration: InputDecoration(labelText: tr('Confirm new password'), errorText: _error),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
  }
}
