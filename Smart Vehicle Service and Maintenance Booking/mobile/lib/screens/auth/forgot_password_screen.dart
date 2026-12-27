import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';

/// Forgotten password, in two steps: ask for a code (emailed to the account's
/// address), then enter it with a new password, which also signs in.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.identifier = ''});

  /// What was typed on the sign-in screen.
  final String identifier;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _identifier = TextEditingController(text: widget.identifier.trim());
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _codeSent = false;
  bool _busy = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  @override
  void dispose() {
    _identifier.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _clearServerError(String field) {
    if (_serverErrors.containsKey(field) || _formError != null) {
      setState(() {
        _serverErrors = Map.of(_serverErrors)..remove(field);
        _formError = null;
      });
    }
  }

  Future<void> _run(Future<void> Function(AuthController auth) action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _formError = null;
      _serverErrors = const {};
    });
    try {
      await action(context.read<AuthController>());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    if (!_codeSent && !_formKey.currentState!.validate()) return;
    final again = _codeSent;
    await _run((auth) async {
      await auth.requestPasswordReset(_identifier.text);
      if (!mounted) return;
      setState(() {
        _codeSent = true;
        _code.clear();
      });
      if (again) showSnack(context, 'New code sent. The old one no longer works.');
    });
  }

  Future<void> _savePassword() async {
    setState(() => _serverErrors = const {});
    if (!_formKey.currentState!.validate()) return;
    await _run((auth) async {
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      await auth.resetPassword(identifier: _identifier.text, code: _code.text, password: _password.text);
      // Signed in: AuthGate, the first page, now shows the home screen.
      navigator.popUntil((route) => route.isFirst);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Password changed. Other devices were signed out.')));
    });
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      title: _codeSent ? 'Set a new password' : 'Forgot password?',
      subtitle: _codeSent
          ? 'If ${_identifier.text.trim()} has an account, we emailed it a 6-digit code. It works for 15 minutes.'
          : 'We will email you a code to set a new one',
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Remember your password?', style: TextStyle(color: AppColors.muted)),
          TextButton(
            key: const Key('forgot-back'),
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Sign in'),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_formError != null) FormErrorBanner(_formError!),
            ...(_codeSent ? _passwordStep() : _accountStep()),
          ],
        ),
      ),
    );
  }

  List<Widget> _accountStep() => [
    TextFormField(
      key: const Key('forgot-identifier'),
      controller: _identifier,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
      decoration: const InputDecoration(
        labelText: 'Email or phone',
        hintText: 'you@example.com or 01XXXXXXXXX',
        prefixIcon: Icon(Icons.alternate_email),
      ),
      onChanged: (_) => _clearServerError('identifier'),
      onFieldSubmitted: (_) => _busy ? null : _sendCode(),
      validator: (v) => Validators.emailOrPhone(v) ?? _serverErrors['identifier'],
    ),
    const SizedBox(height: 24),
    _submitButton(const Key('forgot-send'), 'Send code', _sendCode),
  ];

  List<Widget> _passwordStep() => [
    TextFormField(
      key: const Key('reset-code'),
      controller: _code,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      decoration: const InputDecoration(
        labelText: '6-digit code',
        prefixIcon: Icon(Icons.pin_outlined),
        errorMaxLines: 3,
      ),
      onChanged: (_) => _clearServerError('code'),
      validator: (v) => Validators.resetCode(v) ?? _serverErrors['code'],
    ),
    const SizedBox(height: 16),
    PasswordField(
      key: const Key('reset-password'),
      controller: _password,
      label: 'New password',
      helperText: 'At least 8 characters, with a letter and a number',
      autofillHints: const [AutofillHints.newPassword],
      onChanged: (_) => _clearServerError('password'),
      validator: (v) => Validators.newPassword(v) ?? _serverErrors['password'],
    ),
    const SizedBox(height: 16),
    PasswordField(
      key: const Key('reset-confirm'),
      controller: _confirm,
      label: 'Confirm password',
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _busy ? null : _savePassword(),
      validator: (v) => Validators.confirmPassword(v, _password.text),
    ),
    const SizedBox(height: 24),
    _submitButton(const Key('reset-submit'), 'Save password', _savePassword),
    const SizedBox(height: 8),
    Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton(
          key: const Key('reset-resend'),
          onPressed: _busy ? null : _sendCode,
          child: const Text('Send a new code'),
        ),
        TextButton(
          key: const Key('reset-change-account'),
          onPressed: _busy
              ? null
              : () => setState(() {
                    _codeSent = false;
                    _formError = null;
                    _serverErrors = const {};
                  }),
          child: const Text('Change email or phone'),
        ),
      ],
    ),
  ];

  Widget _submitButton(Key key, String label, VoidCallback onPressed) => FilledButton(
    key: key,
    onPressed: _busy ? null : onPressed,
    child: _busy
        ? const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
          )
        : Text(label),
  );
}
