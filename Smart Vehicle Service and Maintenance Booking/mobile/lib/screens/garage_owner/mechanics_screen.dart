import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/mechanic.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';
import '../../widgets/reason_dialog.dart';

/// Garage owner: the garage's mechanics. Add staff accounts and remove or
/// bring back mechanics. Jobs are assigned from each booking.
class MechanicsScreen extends StatefulWidget {
  const MechanicsScreen({super.key});

  @override
  State<MechanicsScreen> createState() => _MechanicsScreenState();
}

class _MechanicsScreenState extends State<MechanicsScreen> {
  List<Mechanic>? _mechanics;
  String? _error;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await context.read<GarageApi>().mechanics();
      if (mounted) {
        setState(() {
          _mechanics = list;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _add() async {
    final added = await Navigator.of(context).push<Mechanic>(
      MaterialPageRoute(builder: (_) => const AddMechanicScreen()),
    );
    if (added != null && mounted) {
      setState(() => _mechanics = [added, ...?_mechanics]);
      showSnack(context, '${added.fullName} can now sign in with ${added.phone}');
    }
  }

  Future<void> _setActive(Mechanic m, bool active) async {
    if (!active) {
      final ok = await askForReason(
        context,
        title: 'Remove ${m.fullName}?',
        message: 'They will no longer be able to sign in or be given jobs. You can bring them back later.',
        confirmLabel: 'Remove',
        askReason: false,
      );
      if (ok == null || !mounted) return;
    }
    setState(() => _busy.add(m.id));
    try {
      final updated = await context.read<GarageApi>().updateMechanic(m.id, isActive: active);
      if (!mounted) return;
      setState(() => _mechanics = [for (final x in _mechanics!) x.id == m.id ? updated : x]);
      showSnack(context, active ? '${m.fullName} is back on the team' : '${m.fullName} removed');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(m.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _mechanics;
    Widget body;
    if (list == null && _error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (list == null) {
      body = ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load mechanics', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    } else if (list.isEmpty) {
      body = ListView(children: [
        EmptyState(
          icon: Icons.engineering_outlined,
          title: 'No mechanics yet',
          message: 'Add your mechanics so you can give them jobs and they can post repair progress.',
          actionLabel: 'Add a mechanic',
          onAction: _add,
        ),
      ]);
    } else {
      body = ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) => _tile(list[i]),
      );
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Mechanics')),
      floatingActionButton: list == null || list.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const Key('mechanic-add'),
              onPressed: _add,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add mechanic'),
            ),
      body: RefreshIndicator(onRefresh: _load, child: body),
    );
  }

  Widget _tile(Mechanic m) {
    return AppCard(
      key: Key('mechanic-${m.id}'),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: m.isActive ? AppColors.mintDeep : AppColors.border,
            child: Text(m.initials, style: const TextStyle(color: AppColors.primaryDark)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.fullName, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  [if (m.specialty != null) m.specialty!, m.phone].join(' · '),
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (!m.isActive)
                      const StatusPill(label: 'Removed', color: AppColors.error)
                    else
                      StatusPill(
                        label: m.activeJobs == 0 ? 'Free' : '${m.activeJobs} open job${m.activeJobs == 1 ? '' : 's'}',
                        color: m.activeJobs == 0 ? AppColors.primary : AppColors.accent,
                      ),
                    Text('${m.completedJobs} done', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ],
            ),
          ),
          Switch(
            key: Key('mechanic-active-${m.id}'),
            value: m.isActive,
            onChanged: _busy.contains(m.id) ? null : (v) => _setActive(m, v),
          ),
        ],
      ),
    );
  }
}

/// Form for a new mechanic account. Pops with the created [Mechanic].
class AddMechanicScreen extends StatefulWidget {
  const AddMechanicScreen({super.key});

  @override
  State<AddMechanicScreen> createState() => _AddMechanicScreenState();
}

class _AddMechanicScreenState extends State<AddMechanicScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _specialty = TextEditingController();
  Map<String, String> _serverErrors = const {};
  bool _saving = false;
  bool _showPassword = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password, _specialty]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _serverErrors = const {});
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final m = await context.read<GarageApi>().addMechanic(MechanicInput(
            fullName: _name.text,
            email: _email.text,
            phone: _phone.text,
            password: _password.text,
            specialty: _specialty.text,
          ));
      if (mounted) Navigator.of(context).pop(m);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      _form.currentState!.validate();
      if (e.fieldErrors.isEmpty) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    String field,
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboard,
    IconData? icon,
    bool obscure = false,
    Widget? suffix,
    String? helper,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: Key('mechanic-$field'),
        controller: controller,
        keyboardType: keyboard,
        obscureText: obscure,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          prefixIcon: icon == null ? null : Icon(icon),
          suffixIcon: suffix,
        ),
        onChanged: (_) {
          if (_serverErrors.containsKey(field)) setState(() => _serverErrors = Map.of(_serverErrors)..remove(field));
        },
        validator: (v) => validator?.call(v) ?? _serverErrors[field],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Add mechanic')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            const Text(
              'This creates a sign-in for your mechanic. Share the phone number and password with them; '
              'they will see the jobs you give them.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            _field('full_name', _name, 'Full name', validator: Validators.fullName, icon: Icons.person_outline),
            _field('phone', _phone, 'Mobile number',
                validator: Validators.phone, keyboard: TextInputType.phone, icon: Icons.call_outlined),
            _field('email', _email, 'Email',
                validator: Validators.email, keyboard: TextInputType.emailAddress, icon: Icons.mail_outline),
            _field(
              'password',
              _password,
              'Password',
              validator: Validators.newPassword,
              icon: Icons.lock_outline,
              obscure: !_showPassword,
              helper: 'At least 8 characters with letters and numbers',
              suffix: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
            _field('specialty', _specialty, 'Specialty (optional)',
                icon: Icons.build_outlined,
                helper: 'e.g. Brakes & suspension',
                validator: (v) => (v ?? '').trim().length > 100 ? 'Keep it under 100 characters.' : null),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('mechanic-save'),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Create account'),
            ),
          ],
        ),
      ),
    );
  }
}
