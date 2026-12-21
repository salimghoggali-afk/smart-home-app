import 'package:material_ui/material_ui.dart';

import '../core/auth_service.dart';
import '../core/firebase_link_config.dart';
import '../core/link_service.dart';
import '../ui/app_logo.dart';
import '../core/i18n.dart';

/// Email and password sign-in. When the home has no owner yet, it offers to
/// create the owner account instead. Once there is an owner, only the owner
/// makes accounts (Settings > Users), so nobody else can sign up here.
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.auth,
    required this.linkService,
    required this.config,
  });

  final AuthService auth;
  final LinkService linkService;
  final FirebaseLinkConfig config;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool? _hasOwner; // null while loading
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A QR shown from Settings > Users carries the user's email.
    _email.text = widget.config.signInEmail ?? '';
    _loadOwner();
  }

  Future<void> _loadOwner() async {
    try {
      final has = await widget.auth.hasOwner();
      if (!mounted) return;
      setState(() {
        _hasOwner = has;
        _register = !has;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasOwner = true;
        _error = tr('Could not reach the database. Check the internet, the database URL and the database rules.');
      });
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_register) {
        await widget.auth.register(_email.text, _password.text);
      } else {
        await widget.auth.signIn(_email.text, _password.text);
      }
      // AuthGate swaps this screen out when the user changes.
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = tr('Type your email first, then tap "Forgot password".'));
      return;
    }
    try {
      await widget.auth.resetPassword(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('A reset link was sent to {email}.', {'email': email}))));
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final firstOwner = _hasOwner == false;

    final title = _register
        ? (firstOwner ? tr('Create the owner account') : tr('Create an account'))
        : tr('Sign in');
    final subtitle = _register
        ? (firstOwner
            ? tr('You are the first person here. This account will own the home.')
            : tr('The owner must give you access before you can use the home.'))
        : (widget.config.signInEmail != null
            ? tr('Type the password the owner gave you.')
            : tr('Welcome back to {projectId}.', {'projectId': widget.config.projectId}));

    return Scaffold(
      appBar: AppBar(
      ),
      body: SafeArea(
        child: _hasOwner == null
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  children: [
                    const Center(child: AppLogo(size: 72)),
                    const SizedBox(height: 24),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: text.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(subtitle,
                        textAlign: TextAlign.center,
                        style: text.bodyLarge
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                          labelText: tr('Email'),
                          prefixIcon: Icon(Icons.mail_outline_rounded)),
                      validator: (v) => (v ?? '').trim().contains('@')
                          ? null
                          : tr('Enter a valid email'),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _password,
                      obscureText: !_showPassword,
                      autofillHints: [
                        _register ? AutofillHints.newPassword : AutofillHints.password
                      ],
                      decoration: InputDecoration(
                        labelText: tr('Password'),
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      validator: (v) => (v ?? '').length >= (_register ? 8 : 1)
                          ? null
                          : (_register ? tr('At least 8 characters') : tr('Required')),
                    ),
                    if (_register) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _confirm,
                        obscureText: !_showPassword,
                        decoration: InputDecoration(
                            labelText: tr('Confirm password'),
                            prefixIcon: Icon(Icons.lock_outline_rounded)),
                        validator: (v) => v == _password.text
                            ? null
                            : tr('The passwords do not match'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_error!,
                            style: TextStyle(color: scheme.onErrorContainer)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5))
                          : Text(_register ? tr('Create account') : tr('Sign in')),
                    ),
                    const SizedBox(height: 8),
                    if (!_register)
                      TextButton(
                          onPressed: _forgot,
                          child: Text(tr('Forgot password?'))),
                    if (!firstOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          tr('No account yet? Ask the owner of the home to make one for you and to show you its QR code.'),
                          textAlign: TextAlign.center,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
