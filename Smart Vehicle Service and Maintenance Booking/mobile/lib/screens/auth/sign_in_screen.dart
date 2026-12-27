import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import 'create_account_screen.dart';
import 'forgot_password_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();

  bool _submitting = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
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

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      await context.read<AuthController>().login(
            identifier: _identifier.text,
            password: _password.text,
          );
      // AuthGate switches to the home screen automatically.
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      title: 'Welcome back',
      subtitle: 'Sign in to continue your service journey',
      footer: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('New to Smart Vehicle Service?', style: TextStyle(color: AppColors.muted)),
              TextButton(
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const CreateAccountScreen()),
                        ),
                child: const Text('Create an account'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'By continuing, you agree to our Terms & Privacy Policy',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              TextFormField(
                key: const Key('signin-identifier'),
                controller: _identifier,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
                decoration: const InputDecoration(
                  labelText: 'Email or phone',
                  hintText: 'you@example.com or 01XXXXXXXXX',
                  prefixIcon: Icon(Icons.alternate_email),
                ),
                onChanged: (_) => _clearServerError('identifier'),
                validator: (v) => Validators.emailOrPhone(v) ?? _serverErrors['identifier'],
              ),
              const SizedBox(height: 16),
              PasswordField(
                key: const Key('signin-password'),
                controller: _password,
                label: 'Password',
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onChanged: (_) => _clearServerError('password'),
                onFieldSubmitted: (_) => _submitting ? null : _submit(),
                validator: (v) => Validators.loginPassword(v) ?? _serverErrors['password'],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('signin-forgot'),
                  onPressed: _submitting
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => ForgotPasswordScreen(identifier: _identifier.text)),
                          ),
                  child: const Text('Forgot password?'),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('signin-submit'),
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Text('Sign in'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
