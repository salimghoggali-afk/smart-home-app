import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/auth_service.dart';
import '../core/firebase_link_config.dart';
import '../core/home_repository.dart';
import '../core/i18n.dart';
import '../core/user_access.dart';
import '../core/user_admin.dart';
import '../ui/room_icons.dart';
import 'share_qr_sheet.dart';

Widget _section(BuildContext context, String t) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(t.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.primary, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
  );
}

/// One line about what a user gets, for example "Villa: whole home".
String grantSummary(AppUser u, List<Home> homes) {
  if (!u.active) return tr('No access');
  final parts = <String>[];
  for (final h in homes) {
    final g = u.grants[h.index];
    if (g == null) continue;
    if (g.all) {
      parts.add(tr('{home}: whole home', {'home': h.name}));
    } else {
      final shown = g.apply(h);
      final rooms = shown.roomCount;
      parts.add(tr('{home}: {n} floor(s), {r} room(s)',
          {'home': h.name, 'n': shown.floors.length, 'r': rooms}));
    }
  }
  return parts.isEmpty ? tr('No home given yet') : parts.join(' · ');
}

/// Settings > Users (owner only, opens with the owner's password every
/// time): add users, choose what each one gets, show their QR code.
class UsersScreen extends StatefulWidget {
  const UsersScreen({
    super.key,
    required this.admin,
    required this.repo,
    required this.ownerUid,
    required this.config,
  });

  final UserAdmin admin;
  final HomeRepository repo;
  final String ownerUid;
  final FirebaseLinkConfig config;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  late final Stream<List<AppUser>> _users = widget.admin.watchUsers(widget.ownerUid);
  late final Stream<List<Home>> _homes = widget.repo.watchHomes();

  Future<void> _add() async {
    final uid = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddUserSheet(admin: widget.admin, ownerUid: widget.ownerUid),
    );
    if (uid != null && mounted) _openUser(uid, justMade: true);
  }

  void _openUser(String uid, {bool justMade = false}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => UserDetailPage(
        admin: widget.admin,
        repo: widget.repo,
        ownerUid: widget.ownerUid,
        config: widget.config,
        uid: uid,
        justMade: justMade,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return StreamBuilder<List<Home>>(
      stream: _homes,
      builder: (context, hs) => StreamBuilder<List<AppUser>>(
        stream: _users,
        builder: (context, us) {
          final homes = hs.data ?? const <Home>[];
          final users = us.data;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text(
                tr('Only the owner can add users. Choose for each user which homes, floors and rooms they get. Then show them their QR code: they scan it with My Home and type the password you gave them.'),
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text(tr('Add a user')),
              ),
              _section(context, tr('Users')),
              if (us.hasError)
                Text(AuthService.message(us.error!), style: TextStyle(color: scheme.error))
              else if (users == null)
                const Center(child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ))
              else if (users.isEmpty)
                Text(tr('No users yet.'))
              else
                Card(
                  child: Column(children: [
                    for (var i = 0; i < users.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: users[i].active
                              ? scheme.primaryContainer
                              : scheme.surfaceContainerHighest,
                          child: Text(users[i].title.substring(0, 1).toUpperCase()),
                        ),
                        title: Text(users[i].title),
                        subtitle: Text(
                          [
                            if (users[i].name.isNotEmpty) users[i].email,
                            grantSummary(users[i], homes),
                          ].join('\n'),
                        ),
                        isThreeLine: users[i].name.isNotEmpty,
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openUser(users[i].uid),
                      ),
                    ],
                  ]),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One user: name, QR code, and what they get in each home.
class UserDetailPage extends StatefulWidget {
  const UserDetailPage({
    super.key,
    required this.admin,
    required this.repo,
    required this.ownerUid,
    required this.config,
    required this.uid,
    this.justMade = false,
  });

  final UserAdmin admin;
  final HomeRepository repo;
  final String ownerUid;
  final FirebaseLinkConfig config;
  final String uid;
  final bool justMade;

  @override
  State<UserDetailPage> createState() => _UserDetailPageState();
}

class _UserDetailPageState extends State<UserDetailPage> {
  late final Stream<List<AppUser>> _users = widget.admin.watchUsers(widget.ownerUid);
  late final Stream<List<Home>> _homes = widget.repo.watchHomes();

  Future<void> _save(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Could not save. Check the internet and the database rules.'))));
      }
    }
  }

  Future<void> _rename(AppUser u) async {
    final c = TextEditingController(text: u.name);
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Name of the user')),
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
    if (v != null) await _save(() => widget.admin.rename(u.uid, v));
  }

  Future<void> _remove(AppUser u) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.person_off_outlined),
        title: Text(tr('Remove {name}\'s access?', {'name': u.title})),
        content: Text(tr('The user will see no home any more. The account stays in Firebase: you can give access again later, or delete it in the Firebase console (Authentication).')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Remove access'))),
        ],
      ),
    );
    if (yes == true) await _save(() => widget.admin.removeAccess(u.uid));
  }

  Future<void> _reset(AppUser u) async {
    try {
      await widget.admin.sendPasswordReset(u.email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('A reset link was sent to {email}.', {'email': u.email}))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(AuthService.message(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('User'))),
      body: StreamBuilder<List<Home>>(
        stream: _homes,
        builder: (context, hs) => StreamBuilder<List<AppUser>>(
          stream: _users,
          builder: (context, us) {
            final homes = hs.data;
            AppUser? u;
            for (final x in us.data ?? const <AppUser>[]) {
              if (x.uid == widget.uid) u = x;
            }
            if (homes == null || u == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final user = u;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (widget.justMade)
                  Card(
                    color: scheme.primaryContainer,
                    child: ListTile(
                      leading: Icon(Icons.check_circle_rounded, color: scheme.onPrimaryContainer),
                      title: Text(tr('The user was added. Now choose what they get, then show them their QR code.'),
                          style: TextStyle(color: scheme.onPrimaryContainer)),
                    ),
                  ),
                Card(
                  child: Column(children: [
                    ListTile(
                      leading: const Icon(Icons.badge_outlined),
                      title: Text(tr('Name')),
                      subtitle: Text(user.name.isEmpty ? tr('Add a name') : user.name),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _rename(user),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: const Icon(Icons.mail_outline_rounded),
                      title: Text(tr('Email')),
                      subtitle: Text(user.email),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: user.active
                      ? () => showShareQr(context,
                          config: widget.config, email: user.email, name: user.name)
                      : null,
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: Text(tr('Show the QR code')),
                ),
                if (!user.active) ...[
                  _section(context, tr('Access')),
                  Text(tr('This user has no access.'),
                      style: text.bodyMedium?.copyWith(color: scheme.error)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _save(() => widget.admin.restoreAccess(user.uid)),
                    icon: const Icon(Icons.person_add_alt_rounded),
                    label: Text(tr('Give access again')),
                  ),
                ] else ...[
                  _section(context, tr('What this user gets')),
                  if (homes.isEmpty)
                    Text(tr('No home yet. Create it in Operator > Configuration.'))
                  else
                    for (final h in homes)
                      _HomeGrantCard(
                        home: h,
                        grant: user.grants[h.index],
                        onChanged: (g) => _save(() => widget.admin.setGrant(user.uid, h.index, g)),
                      ),
                  const SizedBox(height: 4),
                  Text(
                    tr('The user always has the presence simulator and the wall-switch locks, except on floors where they get only some rooms: there both stay hidden.'),
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  _section(context, tr('Account')),
                  Card(
                    child: Column(children: [
                      ListTile(
                        leading: const Icon(Icons.lock_reset_rounded),
                        title: Text(tr('Send a password reset email')),
                        subtitle: Text(tr('Works only if the email address is real.')),
                        onTap: () => _reset(user),
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Icon(Icons.person_off_outlined, color: scheme.error),
                        title: Text(tr('Remove access'), style: TextStyle(color: scheme.error)),
                        onTap: () => _remove(user),
                      ),
                    ]),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One home in a user's page: given or not, whole or only some floors and
/// rooms.
class _HomeGrantCard extends StatelessWidget {
  const _HomeGrantCard({required this.home, required this.grant, required this.onChanged});

  final Home home;
  final HomeGrant? grant;
  final ValueChanged<HomeGrant> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final g = grant;
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SwitchListTile(
          secondary: const Icon(Icons.home_rounded),
          title: Text(home.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(g == null
              ? tr('Not given')
              : (g.all ? tr('Whole home') : tr('Only some floors or rooms'))),
          value: g != null,
          onChanged: (on) => onChanged(on ? const HomeGrant.whole() : const HomeGrant()),
        ),
        if (g != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(tr('Whole home'))),
                ButtonSegment(value: false, label: Text(tr('Some parts'))),
              ],
              selected: {g.all},
              onSelectionChanged: (s) {
                if (s.first) {
                  onChanged(const HomeGrant.whole());
                } else if (home.floors.isEmpty) {
                  // Nothing to choose from yet: keep the whole home.
                } else {
                  // Start with every floor ticked; the owner unticks.
                  onChanged(HomeGrant(floors: {for (final f in home.floors) f.index}));
                }
              },
            ),
          ),
          if (!g.all)
            for (final f in home.floors) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              CheckboxListTile(
                secondary: const Icon(Icons.layers_outlined),
                title: Text(f.name, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                subtitle: Text(tr('Whole floor')),
                value: g.floors.contains(f.index),
                onChanged: (on) => onChanged(g.withFloor(f.index, on == true)),
              ),
              for (final r in f.rooms)
                CheckboxListTile(
                  contentPadding: const EdgeInsets.only(left: 40, right: 16),
                  secondary: Icon(roomIcon(r.type)),
                  title: Text(r.name),
                  subtitle: r.subRooms.isEmpty
                      ? null
                      : Text(tr('with {b}', {'b': r.subRooms.map((x) => x.name).join(', ')})),
                  value: g.hasRoom(f.index, r.index),
                  onChanged: g.floors.contains(f.index)
                      ? null
                      : (on) => onChanged(g.withRoom(f.index, r.index, on == true)),
                ),
            ],
          if (!g.all)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                tr('A whole floor includes the rooms added to it later. Untick it to choose single rooms.'),
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ]),
    );
  }
}

class _AddUserSheet extends StatefulWidget {
  const _AddUserSheet({required this.admin, required this.ownerUid});
  final UserAdmin admin;
  final String ownerUid;

  @override
  State<_AddUserSheet> createState() => _AddUserSheetState();
}

class _AddUserSheetState extends State<_AddUserSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _show = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// A password that is easy to read out: no 0/O or 1/l.
  static String makePassword([Random? rnd]) {
    const chars = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = rnd ?? Random.secure();
    return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uid = await widget.admin.createUser(
        ownerUid: widget.ownerUid,
        email: _email.text,
        password: _password.text,
        name: _name.text,
      );
      if (mounted) Navigator.of(context).pop(uid);
    } on UserExistsException {
      if (mounted) {
        setState(() => _error = tr('This email already has an account. Type that account\'s password to add it, or use another email.'));
      }
    } on UserIsOwnerException {
      if (mounted) setState(() => _error = tr('This is the owner\'s own account.'));
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Add a user'), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                    labelText: tr('Name'), prefixIcon: const Icon(Icons.badge_outlined)),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: InputDecoration(
                    labelText: tr('Email'), prefixIcon: const Icon(Icons.mail_outline_rounded)),
                validator: (v) {
                  final t = (v ?? '').trim();
                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                      ? null
                      : tr('Enter a valid email');
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: !_show,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr('First password'),
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: tr('Make a password'),
                      icon: const Icon(Icons.casino_outlined),
                      onPressed: () => setState(() {
                        _password.text = makePassword();
                        _show = true;
                      }),
                    ),
                    IconButton(
                      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _show = !_show),
                    ),
                  ]),
                ),
                validator: (v) => (v ?? '').length >= 8 ? null : tr('At least 8 characters'),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Give this password to the user. They can change it later in Settings > Profile.'),
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer)),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _create,
                child: _busy
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(tr('Add the user')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
