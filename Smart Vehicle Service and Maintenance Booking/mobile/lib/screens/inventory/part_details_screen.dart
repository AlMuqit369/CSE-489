import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../models/product.dart';
import '../../services/api_client.dart';
import '../../services/inventory_api.dart';
import '../../services/photo_picker.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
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
  bool _uploading = false;

  static const _maxPhotos = 6;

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

  /// Gallery (or camera on a phone), then uploads the photo.
  Future<void> _addPhoto(Part p) async {
    final picker = context.read<PhotoPicker>();
    var camera = false;
    if (picker.hasCamera) {
      final choice = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('photo-camera'),
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(ctx, true),
              ),
              ListTile(
                key: const Key('photo-gallery'),
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(ctx, false),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      camera = choice;
    }
    try {
      final photo = await picker.pick(camera: camera);
      if (photo == null || !mounted) return;
      setState(() => _uploading = true);
      final part = await _api.addPhoto(p.id, photo);
      if (!mounted) return;
      setState(() => _part = part);
      showSnack(context, part.photos.length == 1 ? 'Photo added. It is the cover photo.' : 'Photo added');
    } on PhotoException catch (e) {
      if (mounted) showSnack(context, e.message);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _photoMenu(Part p, ProductPhoto photo) async {
    final isCover = p.photos.first.id == photo.id;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isCover)
              ListTile(
                key: const Key('photo-make-cover'),
                leading: const Icon(Icons.star_outline),
                title: const Text('Use as cover photo'),
                onTap: () => Navigator.pop(ctx, 'cover'),
              ),
            ListTile(
              key: const Key('photo-remove'),
              leading: const Icon(Icons.delete_outline, color: AppColors.error),
              title: const Text('Remove photo', style: TextStyle(color: AppColors.error)),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    try {
      final part = action == 'cover' ? await _api.makeCover(p.id, photo.id) : await _api.removePhoto(p.id, photo.id);
      if (!mounted) return;
      setState(() => _part = part);
      showSnack(context, action == 'cover' ? 'Cover photo changed' : 'Photo removed');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Widget _listingCard(Part p) {
    final photos = p.photos;
    return AppCard(
      key: const Key('part-listing'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.storefront_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('Shop listing', style: Theme.of(context).textTheme.titleMedium)),
              p.listed && p.active
                  ? const StatusPill(key: Key('part-listing-status'), label: 'In the shop', color: AppColors.primary)
                  : const StatusPill(key: Key('part-listing-status'), label: 'Not in the shop', color: AppColors.muted),
            ],
          ),
          const SizedBox(height: 8),
          if (p.listed) ...[
            if (p.sellingPrice != null) PriceTag(price: p.sellingPrice!, salePrice: p.salePrice),
            if (p.category != null) ...[
              const SizedBox(height: 4),
              Text(p.category!.label, style: const TextStyle(color: AppColors.muted)),
            ],
            if ((p.description ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(p.description!, maxLines: 3, overflow: TextOverflow.ellipsis),
            ],
          ] else
            Text(
              p.active
                  ? 'Customers cannot see this part. Turn on "Show in the shop" in Edit to sell it.'
                  : 'Archived parts are not shown in the shop.',
              style: const TextStyle(color: AppColors.muted),
            ),
          const SizedBox(height: 12),
          Text(
            'Photos (${photos.length} of $_maxPhotos)${photos.isEmpty ? '' : ' · tap one to change it'}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 84,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final (i, photo) in photos.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      key: Key('part-photo-${photo.id}'),
                      onTap: () => _photoMenu(p, photo),
                      borderRadius: BorderRadius.circular(12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 84,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ProductImage(photo: photo, category: p.category, iconSize: 28),
                              if (i == 0)
                                const Positioned(
                                  left: 4,
                                  bottom: 4,
                                  child: StatusPill(label: 'Cover', color: AppColors.primaryDark),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (photos.length < _maxPhotos)
                  SizedBox(
                    width: 84,
                    child: OutlinedButton(
                      key: const Key('part-add-photo'),
                      onPressed: _uploading ? null : () => _addPhoto(p),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: _uploading
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                          : const Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [Icon(Icons.add_a_photo_outlined), SizedBox(height: 4), Text('Add')],
                            ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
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
        await _api.update(p.id, PartInput.from(p, active: true));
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
            _listingCard(p),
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
