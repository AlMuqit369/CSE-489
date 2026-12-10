import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../services/api_client.dart';
import '../../services/inventory_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'inventory_widgets.dart';
import 'part_form_screen.dart';

/// One part: stock level, stock in / out / count, details and its ledger.
class PartDetailsScreen extends StatefulWidget {
  const PartDetailsScreen({super.key, required this.partId});

  final int partId;

  @override
  State<PartDetailsScreen> createState() => _PartDetailsScreenState();
}

class _PartDetailsScreenState extends State<PartDetailsScreen> {
  Part? _part;
  List<StockMovement> _movements = const [];
  String? _error;

  InventoryApi get _api => context.read<InventoryApi>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (part, movements) = await _api.part(widget.partId);
      if (!mounted) return;
      setState(() {
        _part = part;
        _movements = movements;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _move(Part p, MovementType type) async {
    final done = await askMovement(
      context,
      part: p,
      type: type,
      submit: (input) async {
        final (part, movements) = await _api.move(p.id, input);
        if (!mounted) return;
        setState(() {
          _part = part;
          _movements = movements;
        });
      },
    );
    if (done && mounted) {
      final now = _part!;
      showSnack(
        context,
        now.needsRestock && now.active ? '${now.status.label}: ${now.qty(now.onHand)} left' : 'Stock now ${now.qty(now.onHand)}',
      );
    }
  }

  Future<void> _edit(Part p) async {
    final saved = await Navigator.of(context).push<Part>(MaterialPageRoute(builder: (_) => PartFormScreen(part: p)));
    if (saved == null || !mounted) return;
    showSnack(context, 'Changes saved');
    await _load();
  }

  Future<void> _setArchived(Part p, bool archive) async {
    if (archive) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Archive ${p.name}?'),
          content: const Text('It is hidden from the list and cannot be used on jobs. Its stock history is kept.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(key: const Key('part-archive-confirm'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Archive')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    try {
      if (archive) {
        await _api.archive(p.id);
      } else {
        await _api.update(
          p.id,
          PartInput(
            name: p.name,
            sku: p.sku ?? '',
            unit: p.unit,
            minimum: p.minimum,
            unitCost: p.unitCost,
            sellingPrice: p.sellingPrice,
            supplierName: p.supplierName ?? '',
            supplierPhone: p.supplierPhone ?? '',
            active: true,
          ),
        );
      }
      if (!mounted) return;
      showSnack(context, archive ? '${p.name} archived' : '${p.name} restored');
      await _load();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  // Three buttons share a phone-width row, so keep their padding small.
  static final _compact = ButtonStyle(
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    visualDensity: VisualDensity.compact,
  );

  @override
  Widget build(BuildContext context) {
    final p = _part;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(backgroundColor: AppColors.mint),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the part', message: _error),
      );
    }
    final info = <(String, String)>[
      if (p.sku != null) ('Code', p.sku!),
      ('Alert at', p.minimum > 0 ? p.qty(p.minimum) : 'No minimum set'),
      if (p.unitCost != null) ('Cost each', formatBdt(p.unitCost!)),
      if (p.sellingPrice != null) ('Price each', formatBdt(p.sellingPrice!)),
      if (p.stockValue != null) ('Stock value', formatBdt(p.stockValue!)),
      if (p.supplierName != null) ('Supplier', [p.supplierName!, ?p.supplierPhone].join(' · ')),
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(p.name),
        actions: [
          IconButton(key: const Key('part-edit'), tooltip: 'Edit', onPressed: () => _edit(p), icon: const Icon(Icons.edit_outlined)),
          PopupMenuButton<String>(
            key: const Key('part-menu'),
            onSelected: (_) => _setArchived(p, p.active),
            itemBuilder: (_) => [PopupMenuItem(value: 'archive', child: Text(p.active ? 'Archive' : 'Restore'))],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            AppCard(
              child: Column(
                children: [
                  Text(
                    formatQty(p.onHand),
                    key: const Key('part-on-hand'),
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: p.status.color),
                  ),
                  Text('${p.unit} in stock', style: const TextStyle(color: AppColors.muted)),
                  const SizedBox(height: 8),
                  p.active ? StockPill(p.status) : const StatusPill(label: 'Archived', color: AppColors.muted),
                  if (p.active) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('part-stock-in'),
                            style: _compact,
                            onPressed: () => _move(p, MovementType.stockIn),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('In'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            key: const Key('part-stock-out'),
                            style: _compact,
                            onPressed: p.onHand > 0 ? () => _move(p, MovementType.stockOut) : null,
                            icon: const Icon(Icons.remove, size: 18),
                            label: const Text('Out'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('part-adjust'),
                            style: _compact,
                            onPressed: () => _move(p, MovementType.adjustment),
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('Count'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                children: [
                  for (final (label, value) in info)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 100, child: Text(label, style: const TextStyle(color: AppColors.muted))),
                          Expanded(child: Text(value, textAlign: TextAlign.right)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('Stock history', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            if (_movements.isEmpty)
              const Text('No stock movements yet.', style: TextStyle(color: AppColors.muted))
            else
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  children: [
                    for (final (i, m) in _movements.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      MovementTile(movement: m, unit: p.unit),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
