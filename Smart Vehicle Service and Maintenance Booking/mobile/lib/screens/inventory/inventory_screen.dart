import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../state/inventory_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'inventory_widgets.dart';
import 'part_details_screen.dart';
import 'part_form_screen.dart';
import '../../widgets/glass.dart';

/// Garage owner's "Inventory" tab: spare parts, stock levels and alerts.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  late final _search = TextEditingController(text: context.read<InventoryController>().search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final saved = await Navigator.of(context).push<Part>(MaterialPageRoute(builder: (_) => const PartFormScreen()));
    if (saved == null || !mounted) return;
    showSnack(context, '${saved.name} added');
    await context.read<InventoryController>().refresh();
  }

  Future<void> _open(Part p) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PartDetailsScreen(partId: p.id)));
    if (mounted) await context.read<InventoryController>().refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<InventoryController>();
    final s = c.summary;

    Widget list;
    if (!c.hasLoaded && c.isLoading) {
      list = const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    } else if (!c.hasLoaded && c.error != null) {
      list = Column(
        children: [
          EmptyState(icon: Icons.inventory_2_outlined, title: 'Inventory not available', message: c.error),
          TextButton(onPressed: c.load, child: const Text('Try again')),
        ],
      );
    } else if (c.parts.isEmpty) {
      list = EmptyState(
        icon: Icons.inventory_2_outlined,
        title: switch (c.filter) {
          _ when c.search.isNotEmpty => 'No parts match "${c.search}"',
          PartFilter.low => 'Nothing needs restocking',
          PartFilter.archived => 'No archived parts',
          PartFilter.listed => 'Nothing in the shop yet',
          PartFilter.all => 'No parts yet',
        },
        message: c.search.isNotEmpty
            ? null
            : switch (c.filter) {
                PartFilter.all => 'Add the spare parts you keep, with a minimum level to get low-stock alerts.',
                PartFilter.listed => 'Open a part, tap Edit and turn on "Show in the shop" to sell it to customers.',
                _ => null,
              },
        actionLabel: c.filter == PartFilter.all && c.search.isEmpty ? 'Add part' : null,
        onAction: _add,
      );
    } else {
      list = Column(
        children: [
          for (final p in c.parts)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: PartTile(part: p, onTap: () => _open(p))),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Inventory')),
      body: RefreshIndicator(
        onRefresh: c.load,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 100 + bottomInset(context)),
          children: [
            Row(
              children: [
                _Stat(key: const Key('inv-stat-parts'), label: 'Parts', value: '${s.parts}', color: AppColors.primaryDark),
                const SizedBox(width: 10),
                _Stat(key: const Key('inv-stat-low'), label: 'Low', value: '${s.lowStock}', color: StockStatus.low.color),
                const SizedBox(width: 10),
                _Stat(key: const Key('inv-stat-out'), label: 'Out', value: '${s.outOfStock}', color: StockStatus.out.color),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Stock value ${formatBdt(s.stockValue)} at cost',
              key: const Key('inv-stock-value'),
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('inv-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search name, code or supplier',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: c.search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () {
                          _search.clear();
                          c.setSearch('');
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
              onSubmitted: c.setSearch,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final f in PartFilter.values)
                  ChoiceChip(
                    key: Key('inv-filter-${f.apiValue}'),
                    label: Text(f == PartFilter.low && s.needRestock > 0 ? '${f.label} (${s.needRestock})' : f.label),
                    selected: c.filter == f,
                    showCheckmark: false,
                    onSelected: (_) => c.setFilter(f),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            list,
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('inv-add'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add part'),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({super.key, required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: AppCard(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      child: Column(
        children: [
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color)),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    ),
  );
}
