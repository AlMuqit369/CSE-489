import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';

/// Enter the 6-digit code emailed at sign-up. Also sends a new code, and lets a
/// mistyped address be corrected. Opened after sign-up and from Home.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _email = TextEditingController();

  bool _changingEmail = false;
  bool _busy = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  @override
  void initState() {
    super.initState();
    _email.text = context.read<AuthController>().user?.email ?? '';
  }

  @override
  void dispose() {
    _code.dispose();
    _email.dispose();
    super.dispose();
  }

  void _clearErrors() {
    if (_serverErrors.isNotEmpty || _formError != null) {
      setState(() {
        _serverErrors = const {};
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

  Future<void> _verify() async {
    if (!_formKey.currentState!.validate()) return;
    await _run((auth) async {
      await auth.verifyEmail(_code.text);
      _finish();
    });
  }

  Future<void> _sendCode() async {
    if (_changingEmail && !_formKey.currentState!.validate()) return;
    await _run((auth) async {
      await auth.sendVerificationCode(email: _changingEmail ? _email.text : null);
      if (!mounted) return;
      // Already verified, e.g. on another phone.
      if (auth.user?.emailVerified ?? false) return _finish();
      setState(() {
        _changingEmail = false;
        _code.clear();
      });
      showSnack(context, 'New code sent to ${auth.user?.email}.');
    });
  }

  void _finish() {
    if (!mounted) return;
    showSnack(context, 'Email verified. Thank you!');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final email = context.watch<AuthController>().user?.email ?? '';
    return AuthShell(
      title: _changingEmail ? 'Correct your email' : 'Verify your email',
      subtitle: _changingEmail
          ? 'We will send a new code to this address.'
          : 'Enter the 6-digit code we sent to $email. It works for 15 minutes.',
      footer: Center(
        child: TextButton(
          key: const Key('verify-later'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Do this later'),
        ),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_formError != null) FormErrorBanner(_formError!),
            ...(_changingEmail ? _emailStep() : _codeStep()),
          ],
        ),
      ),
    );
  }

  List<Widget> _codeStep() => [
    TextFormField(
      key: const Key('verify-code'),
      controller: _code,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      decoration: const InputDecoration(
        labelText: '6-digit code',
        prefixIcon: Icon(Icons.pin_outlined),
        errorMaxLines: 3,
      ),
      onChanged: (_) => _clearErrors(),
      onFieldSubmitted: (_) => _busy ? null : _verify(),
      validator: (v) => Validators.resetCode(v) ?? _serverErrors['code'],
    ),
    const SizedBox(height: 24),
    _submitButton(const Key('verify-submit'), 'Verify', _verify),
    const SizedBox(height: 8),
    Wrap(
      alignment: WrapAlignment.center,
      children: [
        TextButton(
          key: const Key('verify-resend'),
          onPressed: _busy ? null : _sendCode,
          child: const Text('Send a new code'),
        ),
        TextButton(
          key: const Key('verify-change-email'),
          onPressed: _busy
              ? null
              : () => setState(() {
                    _changingEmail = true;
                    _formError = null;
                    _serverErrors = const {};
                  }),
          child: const Text('Wrong email?'),
        ),
      ],
    ),
  ];

  List<Widget> _emailStep() => [
    TextFormField(
      key: const Key('verify-email'),
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      autofillHints: const [AutofillHints.email],
      decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
      onChanged: (_) => _clearErrors(),
      onFieldSubmitted: (_) => _busy ? null : _sendCode(),
      validator: (v) => Validators.email(v) ?? _serverErrors['email'],
    ),
    const SizedBox(height: 24),
    _submitButton(const Key('verify-send-to'), 'Send code', _sendCode),
    const SizedBox(height: 8),
    TextButton(
      key: const Key('verify-keep-email'),
      onPressed: _busy
          ? null
          : () => setState(() {
                _changingEmail = false;
                _formError = null;
                _serverErrors = const {};
              }),
      child: const Text('Back to the code'),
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
