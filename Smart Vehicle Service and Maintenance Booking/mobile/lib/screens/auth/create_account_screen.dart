import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import 'verify_email_screen.dart';

class CreateAccountScreen extends StatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  State<CreateAccountScreen> createState() => _CreateAccountScreenState();
}

class _CreateAccountScreenState extends State<CreateAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  UserRole _role = UserRole.customer;
  bool _acceptedTerms = false;
  bool _showTermsError = false;
  bool _submitting = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  @override
  void dispose() {
    _fullName.dispose();
    _email.dispose();
    _phone.dispose();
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

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
      _showTermsError = !_acceptedTerms;
    });
    final valid = _formKey.currentState!.validate();
    if (!valid || !_acceptedTerms) return;

    setState(() => _submitting = true);
    try {
      await context.read<AuthController>().register(
            fullName: _fullName.text,
            email: _email.text,
            phone: _phone.text,
            password: _password.text,
            role: _role,
          );
      if (!mounted) return;
      // Signed in: close this screen so AuthGate shows the home screen, and ask
      // for the code that was just emailed.
      final verified = context.read<AuthController>().user?.emailVerified ?? true;
      final navigator = Navigator.of(context)..popUntil((route) => route.isFirst);
      if (!verified) navigator.push(MaterialPageRoute(builder: (_) => const VerifyEmailScreen()));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.message;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      showBack: true,
      title: 'Create account',
      subtitle: 'Start managing vehicle care',
      footer: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Already have an account?', style: TextStyle(color: AppColors.muted)),
              TextButton(
                onPressed: _submitting ? null : () => Navigator.of(context).pop(),
                child: const Text('Sign in'),
              ),
            ],
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.verified_user_outlined, size: 16, color: AppColors.muted),
              SizedBox(width: 6),
              Text(
                'Your information is protected',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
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
              Text('I am a', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<UserRole>(
                key: const Key('register-role'),
                segments: const [
                  ButtonSegment(
                    value: UserRole.customer,
                    label: Text('Vehicle owner'),
                    icon: Icon(Icons.directions_car_outlined),
                  ),
                  ButtonSegment(
                    value: UserRole.garageOwner,
                    label: Text('Garage owner'),
                    icon: Icon(Icons.storefront_outlined),
                  ),
                ],
                selected: {_role},
                showSelectedIcon: false,
                onSelectionChanged: _submitting
                    ? null
                    : (selection) => setState(() => _role = selection.first),
              ),
              const SizedBox(height: 20),
              TextFormField(
                key: const Key('register-name'),
                controller: _fullName,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                onChanged: (_) => _clearServerError('full_name'),
                validator: (v) => Validators.fullName(v) ?? _serverErrors['full_name'],
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('register-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                onChanged: (_) => _clearServerError('email'),
                validator: (v) => Validators.email(v) ?? _serverErrors['email'],
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('register-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: const InputDecoration(
                  labelText: 'Phone number',
                  hintText: '01XXXXXXXXX',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                onChanged: (_) => _clearServerError('phone'),
                validator: (v) => Validators.phone(v) ?? _serverErrors['phone'],
              ),
              const SizedBox(height: 16),
              PasswordField(
                key: const Key('register-password'),
                controller: _password,
                label: 'Password',
                helperText: 'At least 8 characters, with a letter and a number',
                autofillHints: const [AutofillHints.newPassword],
                onChanged: (_) => _clearServerError('password'),
                validator: (v) => Validators.newPassword(v) ?? _serverErrors['password'],
              ),
              const SizedBox(height: 16),
              PasswordField(
                key: const Key('register-confirm'),
                controller: _confirm,
                label: 'Confirm password',
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submitting ? null : _submit(),
                validator: (v) => Validators.confirmPassword(v, _password.text),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const Key('register-terms'),
                value: _acceptedTerms,
                onChanged: _submitting
                    ? null
                    : (v) => setState(() {
                          _acceptedTerms = v ?? false;
                          if (_acceptedTerms) _showTermsError = false;
                        }),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('I agree to the Terms and Privacy Policy'),
                subtitle: _showTermsError
                    ? const Text(
                        'Please accept the terms to continue.',
                        style: TextStyle(color: AppColors.error),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('register-submit'),
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Text('Create account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
