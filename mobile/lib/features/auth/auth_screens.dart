import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(Spacing.xl),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const _Logo(),
                const SizedBox(height: Spacing.xl),
                Text('Core360', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
                const SizedBox(height: Spacing.xs),
                Text(AppConfig.tagline, style: text.titleMedium?.copyWith(color: context.mutedText), textAlign: TextAlign.center),
                const SizedBox(height: Spacing.lg),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final m in [AppModule.life, AppModule.finance, AppModule.career])
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Pill(m.label, color: context.accentOf(m), icon: m.icon)),
                ]),
                const SizedBox(height: Spacing.xxl),
                if (ref.watch(sessionProvider).expired)
                  const Padding(
                    padding: EdgeInsets.only(bottom: Spacing.lg),
                    child: AppCard(child: Text('Your session has ended. Sign in again to keep syncing – your data is still on this device.')),
                  ),
                FilledButton(onPressed: () => _localOnly(context, ref), child: const Text('Start using Core360')),
                const SizedBox(height: Spacing.sm),
                Text('No account needed. Everything is stored encrypted on this phone and works offline.', style: text.bodySmall, textAlign: TextAlign.center),
                const SizedBox(height: Spacing.xl),
                Text('Have your own Core360 server? (needed only for sync between devices)', style: text.bodySmall, textAlign: TextAlign.center),
                const SizedBox(height: Spacing.sm),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => context.push('/welcome/login'), child: const Text('Sign in'))),
                  const SizedBox(width: Spacing.md),
                  Expanded(child: OutlinedButton(onPressed: () => context.push('/welcome/register'), child: const Text('Create account'))),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _localOnly(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('What should we call you?'),
        content: TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Your name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('Continue')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await ref.read(sessionProvider.notifier).continueLocally(name);
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.xl),
            gradient: const LinearGradient(colors: [AppColors.navy, AppColors.navyLight], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: const Icon(Icons.hub_rounded, color: Colors.white, size: 44),
        ),
      );
}

/// Sign in or register. [register] toggles the extra fields.
class AuthFormScreen extends ConsumerStatefulWidget {
  const AuthFormScreen({super.key, required this.register});

  final bool register;

  @override
  ConsumerState<AuthFormScreen> createState() => _AuthFormScreenState();
}

class _AuthFormScreenState extends ConsumerState<AuthFormScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  late final _server = TextEditingController(text: ref.read(serverUrlProvider));
  bool _busy = false;
  bool _obscure = true;
  ApiException? _error;

  @override
  void dispose() {
    for (final c in [_email, _password, _name, _server]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(serverUrlProvider.notifier).set(_server.text);
      final api = ref.read(apiClientProvider);
      if (api == null) throw ApiException('Enter the server address.');
      final session = ref.read(sessionProvider.notifier);
      final owner = await session.dataOwner();
      // A new account never owns existing account data; for a sign-in this is known only after the server replied.
      var erase = false;
      if (widget.register && owner != null) {
        if (!await _confirmErase()) return;
        erase = true;
      }
      final fromLocal = !erase && ref.read(sessionProvider).mode == SessionMode.localOnly;
      final body = widget.register
          ? {'email': _email.text.trim(), 'password': _password.text, 'displayName': _name.text.trim(), 'timeZone': AppConfig.defaultTimeZone, 'deviceName': 'Android', 'seedDefaults': !fromLocal}
          : {'email': _email.text.trim(), 'password': _password.text, 'deviceName': 'Android'};
      final auth = await api.post(widget.register ? '/api/v1/auth/register' : '/api/v1/auth/login', body, auth: false) as Map;
      if (!erase && owner != null && owner != (auth['user'] as Map)['id']) {
        if (!await _confirmErase()) return;
        erase = true;
      }
      if (erase) {
        await session.eraseDevice();
        await ref.read(serverUrlProvider.notifier).set(_server.text);
      }
      await session.signIn(auth.cast<String, dynamic>());
      await ref.read(syncEngineProvider).resetCursor();
      ref.read(syncEngineProvider).schedule(Duration.zero);
    } on ApiException catch (e) {
      setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmErase() async =>
      mounted &&
      await confirmDestructive(
        context,
        title: 'Erase data of the other account?',
        message: 'This device still holds data of a different account, including changes that may not have synced. '
            'It must be erased before you can continue with this account.',
        confirm: 'Erase and continue',
      );

  @override
  Widget build(BuildContext context) {
    final fromLocal = ref.watch(sessionProvider).mode == SessionMode.localOnly;
    return Scaffold(
      appBar: AppBar(title: Text(widget.register ? 'Create account' : 'Sign in')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(Spacing.xl), children: [
          if (fromLocal)
            const Padding(
              padding: EdgeInsets.only(bottom: Spacing.lg),
              child: AppCard(child: Text('Everything you created on this device will be uploaded to this account and kept in sync.')),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.lg),
              child: Text(_error!.message, style: const TextStyle(color: AppColors.danger)),
            ),
          if (widget.register) ...[
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: 'Your name', errorText: _error?.fieldError('displayName')),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Name is required' : null,
            ),
            const SizedBox(height: Spacing.md),
          ],
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: 'Email', errorText: _error?.fieldError('email')),
            validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter a valid email',
          ),
          const SizedBox(height: Spacing.md),
          TextFormField(
            controller: _password,
            obscureText: _obscure,
            autofillHints: [widget.register ? AutofillHints.newPassword : AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: widget.register ? 'At least 8 characters with letters and numbers' : null,
              errorText: _error?.fieldError('password'),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show password' : 'Hide password',
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            validator: (v) {
              final p = v ?? '';
              if (!widget.register) return p.isEmpty ? 'Password is required' : null;
              if (p.length < 8) return 'At least 8 characters';
              if (!p.contains(RegExp(r'[A-Za-z]')) || !p.contains(RegExp(r'\d'))) return 'Use letters and numbers';
              return null;
            },
          ),
          const SizedBox(height: Spacing.md),
          if (_server.text.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Spacing.md),
              child: AppCard(
                child: Text(
                  'Accounts live on your own Core360 server – the address where the Core360 backend is running, for example https://api.yourdomain.com. '
                  'No server yet? Go back and tap "Start using Core360". Nothing is lost: you can create an account later from Settings and everything is uploaded then.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          TextFormField(
            controller: _server,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Server address', hintText: 'https://api.yourdomain.com'),
            validator: serverUrlError,
          ),
          const SizedBox(height: Spacing.xl),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(widget.register ? 'Create account' : 'Sign in'),
          ),
        ]),
      ),
    );
  }
}
