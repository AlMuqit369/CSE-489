import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_widgets.dart';

/// Every admin action, newest first, filterable by what was changed.
class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  static const _filters = <String?, String>{
    null: 'All',
    'garage': 'Garages',
    'user': 'Users',
    'service': 'Services',
  };

  String? _type;
  List<AuditEntry> _entries = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await context.read<AdminApi>().auditLog(targetType: _type);
      if (mounted && id == _requestId) setState(() => _entries = list);
    } on ApiException catch (e) {
      if (mounted && id == _requestId) setState(() => _error = e.message);
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading && _entries.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the activity log', message: _error),
      ]);
    } else if (_entries.isEmpty) {
      body = ListView(children: const [EmptyState(icon: Icons.history, title: 'No activity yet')]);
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [for (final e in _entries) AuditEntryTile(entry: e)]),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Activity log')),
      body: Column(
        children: [
          FilterChips<String?>(
            options: _filters,
            selected: _type,
            onSelected: (t) {
              setState(() => _type = t);
              _load();
            },
          ),
          const SizedBox(height: 4),
          Expanded(child: RefreshIndicator(onRefresh: _load, child: body)),
        ],
      ),
    );
  }
}
