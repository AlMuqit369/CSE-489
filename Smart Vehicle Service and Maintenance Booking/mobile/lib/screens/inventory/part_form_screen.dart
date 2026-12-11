import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../models/product.dart';
import '../../services/api_client.dart';
import '../../services/inventory_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';
import 'inventory_widgets.dart';

/// Add a part, or edit [part]'s details (the quantity changes only through
/// stock movements). Pops with the saved part.
class PartFormScreen extends StatefulWidget {
  const PartFormScreen({super.key, this.part});

  final Part? part;

  @override
  State<PartFormScreen> createState() => _PartFormScreenState();
}

String _num(double? v) => v == null ? '' : formatQty(v);

class _PartFormScreenState extends State<PartFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.part?.name);
  late final _sku = TextEditingController(text: widget.part?.sku);
  late final _unit = TextEditingController(text: widget.part?.unit ?? 'piece');
  late final _minimum = TextEditingController(text: widget.part == null ? '' : _num(widget.part!.minimum));
  late final _cost = TextEditingController(text: _num(widget.part?.unitCost));
  late final _price = TextEditingController(text: _num(widget.part?.sellingPrice));
  late final _supplier = TextEditingController(text: widget.part?.supplierName);
  late final _phone = TextEditingController(text: widget.part?.supplierPhone);
  final _opening = TextEditingController();
  late final _sale = TextEditingController(text: _num(widget.part?.salePrice));
  late final _description = TextEditingController(text: widget.part?.description);
  late bool _listed = widget.part?.listed ?? false;
  late ProductCategory? _category = widget.part?.category;

  bool _saving = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  bool get _isEdit => widget.part != null;

  @override
  void dispose() {
    for (final c in [_name, _sku, _unit, _minimum, _cost, _price, _supplier, _phone, _opening, _sale, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear(String field) {
    if (_serverErrors.containsKey(field)) setState(() => _serverErrors = Map.of(_serverErrors)..remove(field));
  }

  String? _amount(String? v, String field) {
    final t = (v ?? '').trim();
    if (t.isNotEmpty && parseQty(t) == null) return 'Enter a number.';
    return _serverErrors[field];
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    if (!_formKey.currentState!.validate()) return;
    final input = PartInput(
      name: _name.text,
      sku: _sku.text,
      unit: _unit.text.trim().isEmpty ? 'piece' : _unit.text,
      minimum: parseQty(_minimum.text) ?? 0,
      unitCost: parseQty(_cost.text),
      sellingPrice: parseQty(_price.text),
      supplierName: _supplier.text,
      supplierPhone: _phone.text,
      openingQuantity: parseQty(_opening.text) ?? 0,
      active: widget.part?.active,
      listed: _listed,
      salePrice: parseQty(_sale.text),
      category: _category,
      description: _description.text,
    );
    setState(() => _saving = true);
    try {
      final api = context.read<InventoryApi>();
      final saved = _isEdit ? await api.update(widget.part!.id, input) : await api.create(input);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, TextEditingController c, String label, String field,
      {String? hint, bool number = false, String? Function(String?)? validator, TextCapitalization caps = TextCapitalization.none}) {
    return TextFormField(
      key: Key(key),
      controller: c,
      textCapitalization: caps,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      inputFormatters: number ? qtyFormatters : null,
      decoration: InputDecoration(labelText: label, hintText: hint, errorMaxLines: 2),
      onChanged: (_) => _clear(field),
      validator: validator ?? (v) => number ? _amount(v, field) : _serverErrors[field],
    );
  }

  /// "10% off" under the sale price, as it is typed.
  String? get _saleHint {
    final off = discountPercent(parseQty(_price.text), parseQty(_sale.text));
    return off == null ? null : '$off% off the normal price';
  }

  List<Widget> _listingSection() {
    return [
      Text('Shop listing', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      AppCard(
        padding: EdgeInsets.zero,
        child: SwitchListTile(
          key: const Key('part-listed'),
          value: _listed,
          onChanged: (v) => setState(() => _listed = v),
          title: const Text('Show in the shop'),
          subtitle: const Text('Customers see the price and photos and can contact you. No admin approval needed.'),
        ),
      ),
      if (_listed) ...[
        const SizedBox(height: 12),
        const Text('Category', style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in ProductCategory.values)
              ChoiceChip(
                key: Key('part-category-${c.apiValue}'),
                avatar: Icon(c.icon, size: 16),
                label: Text(c.label),
                showCheckmark: false,
                selected: _category == c,
                onSelected: (on) => setState(() => _category = on ? c : null),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('part-sale-price'),
          controller: _sale,
          // Once it shows an error, re-check while typing so the % off hint comes back.
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: qtyFormatters,
          decoration: InputDecoration(
            labelText: 'Sale price (optional)',
            hintText: 'A discounted price',
            helperText: _saleHint ?? 'Leave empty when there is no discount.',
            errorMaxLines: 2,
          ),
          onChanged: (_) {
            _clear('sale_price');
            setState(() {});
          },
          validator: (v) {
            final t = (v ?? '').trim();
            if (t.isEmpty) return _serverErrors['sale_price'];
            final sale = parseQty(t);
            if (sale == null) return 'Enter a number.';
            final price = parseQty(_price.text);
            if (price == null) return 'Set the normal price first.';
            if (sale <= 0 || sale >= price) return 'The sale price must be below the normal price.';
            return _serverErrors['sale_price'];
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('part-description'),
          controller: _description,
          minLines: 2,
          maxLines: 5,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Description (optional)',
            hintText: 'Which cars it fits, brand, warranty…',
          ),
          onChanged: (_) => _clear('description'),
          validator: (_) => _serverErrors['description'],
        ),
        if (!_isEdit)
          const Text(
            "Add photos on the part's page after saving.",
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: Text(_isEdit ? 'Edit part' : 'Add part')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              _field('part-name', _name, 'Part name', 'name',
                  hint: 'Front brake pads',
                  caps: TextCapitalization.sentences,
                  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the part name.' : _serverErrors['name']),
              gap,
              _field('part-sku', _sku, 'Code / SKU (optional)', 'sku', hint: 'BP-FRONT', caps: TextCapitalization.characters),
              gap,
              _field('part-unit', _unit, 'Unit', 'unit'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final u in partUnits)
                    ChoiceChip(
                      key: Key('part-unit-$u'),
                      label: Text(u),
                      showCheckmark: false,
                      selected: _unit.text.trim().toLowerCase() == u,
                      onSelected: (_) => setState(() => _unit.text = u),
                    ),
                ],
              ),
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_isEdit) ...[
                    Expanded(child: _field('part-opening', _opening, 'In stock now', 'opening_quantity', number: true)),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: _field('part-minimum', _minimum, 'Alert at or below', 'minimum_quantity', number: true)),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'You get a low-stock alert when the stock falls to this level.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _field('part-cost', _cost, 'Cost each (BDT)', 'unit_cost', number: true)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _field('part-price', _price, 'Price each (BDT)', 'selling_price', number: true,
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isNotEmpty && parseQty(t) == null) return 'Enter a number.';
                          if (_listed && (parseQty(t) ?? 0) <= 0) return 'Set a price to show this part in the shop.';
                          return _serverErrors['selling_price'];
                        }),
                  ),
                ],
              ),
              gap,
              _field('part-supplier', _supplier, 'Supplier (optional)', 'supplier_name', caps: TextCapitalization.words),
              gap,
              TextFormField(
                key: const Key('part-supplier-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: "Supplier's phone (optional)", hintText: '01712345678'),
                onChanged: (_) => _clear('supplier_phone'),
                validator: (v) => _serverErrors['supplier_phone'],
              ),
              const SizedBox(height: 20),
              ..._listingSection(),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('part-save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_isEdit ? 'Save changes' : 'Add part'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
