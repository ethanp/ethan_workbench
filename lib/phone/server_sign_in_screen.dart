import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../server/server_endpoint.dart';
import 'deploy_http_client.dart';
import 'phone_session.dart';
import 'server_unreachable_notice.dart';

import 'package:ethan_ui/ethan_ui.dart';

class const ServerSignInScreen({
  required final PhoneSession session,
  required final VoidCallback onSignedIn,
}) extends StatefulWidget {
  @override
  State<ServerSignInScreen> createState() => _ServerSignInScreenState();
}

class _ServerSignInScreenState() extends State<ServerSignInScreen> {
  final _passwordController = TextEditingController();
  bool _busy = false;
  bool _obscurePassword = true;
  Object? _signInFailure;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final password = _passwordController.text.trim();
    if (password.isEmpty) {
      setState(
        () => _signInFailure = 'Enter the shared password from the Mac .env',
      );
      return;
    }

    setState(() {
      _busy = true;
      _signInFailure = null;
    });
    try {
      await widget.session.signIn(password);
      if (!mounted) return;
      widget.onSignedIn();
    } catch (error) {
      if (!mounted) return;
      setState(() => _signInFailure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _signInFailureMessage(Object failure) {
    if (failure is ServerUnreachableException) {
      return ServerUnreachableNotice(unreachable: failure);
    }
    return Text(
      failure.toString(),
      style: EText.body.medium.copyWith(color: EColors.danger),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in to Mac')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        children: [
          Text('Shared password', style: EText.sectionTitle),
          const SizedBox(height: 8),
          Text(
            'Enter the SERVER_PASSWORD from the Mac companion .env. '
            'Same value for every phone on your LAN.',
            style: EText.body.medium,
          ),
          const SizedBox(height: 8),
          Text(serverBaseUrl, style: EText.monoEmphasis),
          const SizedBox(height: 24),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autocorrect: false,
            enableSuggestions: false,
            style: EText.body.medium,
            decoration: InputDecoration(
              hintText: 'Password',
              filled: true,
              fillColor: EColors.surfaceInset,
              border: OutlineInputBorder(
                borderRadius: ELayout.borderRadiusSm,
                borderSide: const BorderSide(color: EColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: ELayout.borderRadiusSm,
                borderSide: const BorderSide(color: EColors.border),
              ),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                ),
              ),
            ),
            onSubmitted: (_) {
              if (!_busy) unawaited(_signIn());
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: Text(_busy ? 'Signing in…' : 'Sign in'),
          ),
          if (_signInFailure != null) ...[
            const SizedBox(height: 16),
            _signInFailureMessage(_signInFailure!),
          ],
        ],
      ),
    );
  }
}
