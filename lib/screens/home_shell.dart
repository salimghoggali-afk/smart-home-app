import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/admin_lock.dart';
import '../core/auth_service.dart';
import '../core/board_repository.dart';
import '../core/firebase_link_config.dart';
import '../core/home_repository.dart';
import '../core/link_service.dart';
import '../core/visibility_settings.dart';
import '../ui/app_logo.dart';
import 'board_console_screen.dart';
import 'boards_screen.dart';
import 'configuration_screen.dart';
import 'floor_view.dart';
import 'link_start_screen.dart';
import 'settings_screen.dart';
import 'names_screen.dart';
import 'unlock_sheet.dart';
import 'users_screen.dart';
import '../core/user_admin.dart';
import '../core/i18n.dart';

enum _Page { home, configuration, boards, profile, names, display, visibility, wifi, users }

/// The signed-in app. Side menu of the owner:
///   Home, with the list of homes when there are several
///   Operator (daily operator code): Configuration, Boards, Console,
///   Unlink the home
///   Settings: Profile, Names, Display, Shown on this phone, Board Wi-Fi
///   (all but Display need the user's own password), Users (the owner's
///   password every time)
///   Sign out
/// A user made by the owner (v2.2) has no Operator and no Users, and sees
/// only what the owner gave them (see HomeRepository.userScope).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.auth,
    required this.user,
    required this.linkService,
    required this.config,
  });

  final AuthService auth;
  final User user;
  final LinkService linkService;
  final FirebaseLinkConfig config;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _repo = HomeRepository();
  final _boards = BoardMonitor(BoardRepository());
  final _lock = AdminLock();
  final _admin = UserAdmin();
  late Future<AccessLevel> _access = _loadAccess();
  _Page _page = _Page.home;
  // Users opens only right after the owner typed the password.
  bool _usersOpen = false;
  bool _drawerOpen = false;
  StreamSubscription<List<Home>>? _homesSub;
  List<Home> _homes = const [];

  @override
  void initState() {
    super.initState();
    VisibilitySettings.instance.load(widget.config.projectId);
  }

  /// Finds out who is signed in. A user sees only what the owner gave them,
  /// so the home list starts once that is known.
  Future<AccessLevel> _loadAccess() async {
    final level = await widget.auth.accessLevel();
    _repo.userScope = level == AccessLevel.member ? widget.user.uid : null;
    await _homesSub?.cancel();
    if (level != AccessLevel.none) {
      // The homes, for the home list in the menu.
      _homesSub = _repo.watchHomes().listen((h) {
        if (mounted) setState(() => _homes = h);
      }, onError: (_) {});
    }
    return level;
  }

  @override
  void dispose() {
    _homesSub?.cancel();
    _boards.dispose();
    super.dispose();
  }

  Future<void> _openHome(int index) async {
    Navigator.of(context).pop(); // close the drawer
    await VisibilitySettings.instance.selectHome(index);
    if (mounted) {
      setState(() {
        _page = _Page.home;
        _usersOpen = false;
      });
    }
  }

  Future<bool> _operator() => askOperatorCode(context, _lock);
  Future<bool> _settings() =>
      askOwnPassword(context, _lock, widget.user.email ?? '');
  Future<bool> _ownerPassword() =>
      askOwnPassword(context, _lock, widget.user.email ?? '', users: true);

  Future<void> _open(_Page p) async {
    Navigator.of(context).pop(); // close the drawer
    final ok = switch (p) {
      _Page.home => true,
      _Page.configuration || _Page.boards => await _operator(),
      _Page.profile || _Page.names || _Page.visibility || _Page.wifi =>
        await _settings(),
      _Page.display => true, // Display stays open without a password.
      _Page.users => await _ownerPassword(),
    };
    if (ok && mounted) {
      setState(() {
        _page = p;
        _usersOpen = p == _Page.users;
      });
    }
  }

  Future<void> _unlinkProtected() async {
    Navigator.of(context).pop();
    if (await _operator() && mounted) await _unlink();
  }

  /// The console opens over the menu pages, so the operator lock does not
  /// close it in the middle of a Bluetooth session.
  Future<void> _openConsole() async {
    Navigator.of(context).pop();
    if (!await _operator() || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BoardConsoleScreen(
        labelOf: (id) =>
            [for (final b in _boards.boards) if (b.id == id) b].firstOrNull?.label,
      ),
    ));
  }

  Future<void> _signOut() async {
    Navigator.of(context).pop();
    _lock.lockAll();
    await widget.auth.signOut();
  }

  Future<void> _unlink() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.link_off_rounded),
        title: Text(tr('Unlink this home?')),
        content: Text(
          tr('You will be signed out and the app will forget this Firebase project. The home data stays in Firebase.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Unlink')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.auth.signOut();
    } catch (_) {}
    await widget.linkService.reset();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => LinkStartScreen(linkService: widget.linkService),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AccessLevel>(
      future: _access,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final level = snap.data ?? AccessLevel.none;
        if (level == AccessLevel.none) {
          return _NoAccess(
            email: widget.user.email ?? '',
            onRetry: () => setState(() => _access = _loadAccess()),
            onSignOut: widget.auth.signOut,
          );
        }
        final isOwner = level == AccessLevel.owner;
        // Protected pages lock again after a few minutes.
        var page = _page;
        if ((page == _Page.configuration || page == _Page.boards) &&
            !_lock.operatorUnlocked) {
          page = _Page.home;
        }
        if ((page == _Page.profile ||
                page == _Page.names ||
                page == _Page.visibility ||
                page == _Page.wifi) &&
            !_lock.settingsUnlocked) {
          page = _Page.home;
        }
        if ((page == _Page.users && (!_usersOpen || !isOwner)) ||
            (!isOwner && (page == _Page.configuration || page == _Page.boards))) {
          page = _Page.home;
        }
        final title = switch (page) {
          _Page.home => '',
          _Page.configuration => tr('Configuration'),
          _Page.boards => tr('Boards'),
          _Page.profile => tr('Profile'),
          _Page.names => tr('Names'),
          _Page.display => tr('Display'),
          _Page.visibility => tr('Shown on this phone'),
          _Page.wifi => tr('Board Wi-Fi'),
          _Page.users => tr('Users'),
        };
        final dark = Theme.of(context).brightness == Brightness.dark;
        // The phone's back button returns to the home page from any menu
        // page; only on the home page does it leave the app. An open menu
        // is closed first.
        return PopScope(
          canPop: page == _Page.home || _drawerOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && mounted) {
              setState(() {
                _page = _Page.home;
                _usersOpen = false;
              });
            }
          },
          child: Scaffold(
          backgroundColor: page == _Page.home
              ? (dark ? const Color(0xFF0B1D26) : const Color(0xFFDCE5E3))
              : null,
          appBar: AppBar(title: Text(title)),
          onDrawerChanged: (open) => setState(() => _drawerOpen = open),
          drawer: Builder(builder: (_) => _buildDrawer(isOwner, page)),
          body: switch (page) {
            _Page.home => FloorHomeView(
              repo: _repo,
              boards: _boards,
              isOwner: isOwner,
              onConfigure: () async {
                if (await _operator() && mounted) {
                  setState(() => _page = _Page.configuration);
                }
              },
            ),
            _Page.configuration =>
              isOwner
                  ? ConfigurationScreen(repo: _repo, uid: widget.user.uid)
                  : const _OwnerOnly(),
            _Page.boards =>
              isOwner
                  ? BoardsScreen(monitor: _boards, homes: _repo)
                  : const _OwnerOnly(),
            _Page.profile => ProfileScreen(
              user: widget.user,
              lock: _lock,
              config: widget.config,
              isOwner: isOwner,
            ),
            _Page.names => NamesScreen(repo: _repo, isOwner: isOwner),
            _Page.display => const DisplayScreen(),
            _Page.visibility => VisibilityScreen(repo: _repo),
            _Page.wifi => BoardWifiScreen(boards: _boards.repo, homes: _repo),
            _Page.users => UsersScreen(
              admin: _admin,
              repo: _repo,
              ownerUid: widget.user.uid,
              config: widget.config,
            ),
          },
          ),
        );
      },
    );
  }

  Widget _buildDrawer(bool isOwner, _Page page) {
    final vis = VisibilitySettings.instance;
    final shown = vis.visible(_homes);
    final current = vis.pick(_homes);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
    );
    Widget item({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool selected = false,
      double indent = 0,
    }) => Padding(
      padding: EdgeInsets.fromLTRB(12 + indent, 2, 12, 2),
      child: ListTile(
        shape: shape,
        selected: selected,
        selectedTileColor: scheme.secondaryContainer,
        selectedColor: scheme.onSecondaryContainer,
        leading: Icon(icon),
        title: Text(label),
        onTap: onTap,
      ),
    );
    Widget lockIcon(bool open) => Icon(
      open ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
      size: 18,
      color: scheme.onSurfaceVariant,
    );
    Widget group({
      required IconData icon,
      required String label,
      required bool open,
      required bool expanded,
      required List<Widget> children,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          shape: shape,
          collapsedShape: shape,
          initiallyExpanded: expanded,
          leading: Icon(icon),
          title: Text(label),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              lockIcon(open),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more_rounded),
            ],
          ),
          children: children,
        ),
      ),
    );

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              child: Row(
                children: [
                  const AppLogo(size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'My Home',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.user.email ?? '',
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isOwner ? tr('Owner') : tr('User'),
                            style: text.labelSmall?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(indent: 24, endIndent: 24),
            const SizedBox(height: 8),
            item(
              icon: page == _Page.home
                  ? Icons.home_rounded
                  : Icons.home_outlined,
              label: tr('Home'),
              selected: page == _Page.home,
              onTap: () => _open(_Page.home),
            ),
            // Several homes in the project: open one from here.
            if (shown.length > 1)
              for (final h in shown)
                item(
                  icon: h.index == current?.index
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  label: h.name,
                  selected: page == _Page.home && h.index == current?.index,
                  indent: 16,
                  onTap: () => _openHome(h.index),
                ),
            if (isOwner)
            group(
              icon: Icons.engineering_outlined,
              label: tr('Operator'),
              open: _lock.operatorUnlocked,
              expanded: page == _Page.configuration || page == _Page.boards,
              children: [
                item(
                  icon: Icons.tune_rounded,
                  label: tr('Configuration'),
                  selected: page == _Page.configuration,
                  indent: 16,
                  onTap: () => _open(_Page.configuration),
                ),
                item(
                  icon: Icons.developer_board_rounded,
                  label: tr('Boards'),
                  selected: page == _Page.boards,
                  indent: 16,
                  onTap: () => _open(_Page.boards),
                ),
                item(
                  icon: Icons.terminal_rounded,
                  label: tr('Console'),
                  indent: 16,
                  onTap: _openConsole,
                ),
                item(
                  icon: Icons.link_off_rounded,
                  label: tr('Unlink the home'),
                  indent: 16,
                  onTap: _unlinkProtected,
                ),
              ],
            ),
            group(
              icon: Icons.settings_outlined,
              label: tr('Settings'),
              open: _lock.settingsUnlocked,
              expanded:
                  page == _Page.profile ||
                  page == _Page.names ||
                  page == _Page.display ||
                  page == _Page.visibility ||
                  page == _Page.wifi ||
                  page == _Page.users,
              children: [
                item(
                  icon: Icons.person_outline_rounded,
                  label: tr('Profile'),
                  selected: page == _Page.profile,
                  indent: 16,
                  onTap: () => _open(_Page.profile),
                ),
                item(
                  icon: Icons.drive_file_rename_outline_rounded,
                  label: tr('Names'),
                  selected: page == _Page.names,
                  indent: 16,
                  onTap: () => _open(_Page.names),
                ),
                item(
                  icon: Icons.palette_outlined,
                  label: tr('Display'),
                  selected: page == _Page.display,
                  indent: 16,
                  onTap: () => _open(_Page.display),
                ),
                item(
                  icon: Icons.visibility_outlined,
                  label: tr('Shown on this phone'),
                  selected: page == _Page.visibility,
                  indent: 16,
                  onTap: () => _open(_Page.visibility),
                ),
                item(
                  icon: Icons.wifi_rounded,
                  label: tr('Board Wi-Fi'),
                  selected: page == _Page.wifi,
                  indent: 16,
                  onTap: () => _open(_Page.wifi),
                ),
                if (isOwner)
                  item(
                    icon: Icons.manage_accounts_outlined,
                    label: tr('Users'),
                    selected: page == _Page.users,
                    indent: 16,
                    onTap: () => _open(_Page.users),
                  ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Divider(),
            ),
            item(
              icon: Icons.logout_rounded,
              label: tr('Sign out'),
              onTap: _signOut,
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerOnly extends StatelessWidget {
  const _OwnerOnly();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text(
          tr('Configuration is unlocked, but only the owner\'s account can change the home. Sign in with the owner account on this phone to configure it.'),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _NoAccess extends StatelessWidget {
  const _NoAccess({
    required this.email,
    required this.onRetry,
    required this.onSignOut,
  });
  final String email;
  final VoidCallback onRetry;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: HomeMessage(
          icon: Icons.hourglass_top_rounded,
          title: tr('Waiting for access'),
          body:
              tr('You are signed in as {email}, but the owner has not given you access to this home yet.', {'email': email}),
          action: Column(
            children: [
              FilledButton(
                onPressed: onRetry,
                child: Text(tr('Check again')),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: onSignOut, child: Text(tr('Sign out'))),
            ],
          ),
        ),
      ),
    );
  }
}
