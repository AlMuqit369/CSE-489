import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../models/app_user.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../state/auth_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_widgets.dart';
import '../../widgets/glass.dart';

/// Filter for the users list: a role, or deactivated accounts.
enum _UserFilter { all, customers, garageOwners, admins, deactivated }

/// Admin tab: find accounts and activate or deactivate them.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  static const _filters = {
    _UserFilter.all: 'All',
    _UserFilter.customers: 'Customers',
    _UserFilter.garageOwners: 'Garage owners',
    _UserFilter.admins: 'Admins',
    _UserFilter.deactivated: 'Deactivated',
  };

  final _search = TextEditingController();
  Timer? _debounce;
  _UserFilter _filter = _UserFilter.all;
  List<AdminUser> _users = const [];
  final Set<int> _busy = {};
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  late final AdminChanges _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<AdminChanges>()..addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await context.read<AdminApi>().users(
            role: switch (_filter) {
              _UserFilter.customers => UserRole.customer,
              _UserFilter.garageOwners => UserRole.garageOwner,
              _UserFilter.admins => UserRole.admin,
              _ => null,
            },
            active: _filter == _UserFilter.deactivated ? false : null,
            search: _search.text,
          );
      if (mounted && id == _requestId) setState(() => _users = list);
    } on ApiException catch (e) {
      if (mounted && id == _requestId) setState(() => _error = e.message);
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  Future<void> _setActive(AdminUser user, bool active) async {
    final note = await askForReason(
      context,
      title: active ? 'Activate ${user.fullName}?' : 'Deactivate ${user.fullName}?',
      message: active
          ? 'They will be able to sign in again.'
          : 'They will be signed out and can\'t sign in until an admin activates the account again. '
              'Their data is kept.',
      confirmLabel: active ? 'Activate' : 'Deactivate',
      reasonRequired: !active,
      destructive: !active,
    );
    if (note == null || !mounted) return;

    setState(() => _busy.add(user.id));
    try {
      final updated = await context.read<AdminApi>().setUserActive(user.id, active, note: note);
      if (!mounted) return;
      setState(() => _users = [for (final u in _users) u.id == updated.id ? updated : u]);
      showSnack(context, active ? 'Account activated' : 'Account deactivated');
      // Lets the overview update its counts (this list reloads too, which
      // also drops the user if they no longer match the filter).
      _changes.changed();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Users')),
      body: Column(
        children: [
          AdminSearchField(
            controller: _search,
            hint: 'Search name, email or phone',
            onChanged: _onSearchChanged,
            onClear: () {
              _search.clear();
              _load();
            },
          ),
          FilterChips<_UserFilter>(
            key: const Key('admin-user-filters'),
            options: _filters,
            selected: _filter,
            onSelected: (f) {
              setState(() => _filter = f);
              _load();
            },
          ),
          const SizedBox(height: 4),
          Expanded(child: RefreshIndicator(onRefresh: _load, child: _list())),
        ],
      ),
    );
  }

  Widget _list() {
    if (_loading && _users.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load users', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    }
    if (_users.isEmpty) {
      return ListView(children: const [EmptyState(icon: Icons.person_search, title: 'No users found')]);
    }
    final myId = context.read<AuthController>().user?.id;
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset(context)),
      itemCount: _users.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final u = _users[i];
        // Admin accounts (including your own) can't be switched off here.
        final locked = u.role == UserRole.admin || u.id == myId;
        return AppCard(
          key: Key('admin-user-${u.id}'),
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: u.isActive ? AppColors.sage : AppColors.error.withValues(alpha: 0.12),
                child: Text(
                  u.fullName.isEmpty ? '?' : u.fullName[0].toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: u.isActive ? AppColors.primary : AppColors.error,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      [u.email, if (u.phone != null) u.phone!].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        StatusPill(label: u.role.label, color: AppColors.primary),
                        if (!u.isActive) const StatusPill(label: 'Deactivated', color: AppColors.error),
                        if (u.id == myId) const StatusPill(label: 'You', color: AppColors.muted),
                      ],
                    ),
                  ],
                ),
              ),
              if (_busy.contains(u.id))
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                Switch(
                  key: Key('admin-user-${u.id}-switch'),
                  value: u.isActive,
                  onChanged: locked ? null : (v) => _setActive(u, v),
                ),
            ],
          ),
        );
      },
    );
  }
}
