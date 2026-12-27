import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/geo.dart';
import '../../models/roadside.dart';
import '../../services/api_client.dart';
import '../../services/links.dart';
import '../../services/roadside_api.dart';
import '../../state/auth_controller.dart';
import '../../state/roadside_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/reason_dialog.dart';
import '../../widgets/shop_map.dart';
import '../chat/chat_screen.dart';
import '../orders/order_widgets.dart' show AmountRow, formatWhen, showSandboxPayment;
import 'request_help_screen.dart';
import '../../widgets/glass.dart';

/// One roadside request. The customer follows it (who is coming, ETA, call
/// them, pay at the end); a shop owner accepts it, updates it and finishes
/// it. It refreshes every few seconds while it is in progress.
class RoadsideRequestScreen extends StatefulWidget {
  const RoadsideRequestScreen({super.key, required this.requestId, this.initial});

  final int requestId;
  final RoadsideRequest? initial;

  @override
  State<RoadsideRequestScreen> createState() => _RoadsideRequestScreenState();
}

class _RoadsideRequestScreenState extends State<RoadsideRequestScreen> {
  late RoadsideRequest? _request = widget.initial;
  String? _error;
  bool _busy = false;

  /// Shops that could come, to call directly when nobody has accepted for a while.
  List<RoadsideHelper>? _helpers;
  bool _helpersAsked = false;
  Timer? _poll;
  final _eta = TextEditingController(text: '20');
  int? _branchId;

  bool get _isShop => context.read<AuthController>().user?.role == UserRole.garageOwner;

  @override
  void initState() {
    super.initState();
    _load();
    final every = context.read<RoadsideSettings>().requestEvery;
    if (every != null) {
      _poll = Timer.periodic(every, (_) {
        if (!_busy && (_request?.status.isActive ?? true)) _load(quiet: true);
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _eta.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final roadside = context.read<RoadsideController>();
      final r = await context.read<RoadsideApi>().get(widget.requestId);
      if (!mounted) return;
      // Keep Home's tile in step when the other side moved it on.
      if (_request != null && _request!.status != r.status) roadside.load(quiet: true);
      setState(() => _request = r);
    } on ApiException catch (e) {
      if (!mounted) return;
      // A shop no longer sees a request another shop took.
      if (e.statusCode == 404 && _request != null && _isShop && _request!.status == RoadsideStatus.open) {
        _poll?.cancel();
        setState(() => _error = 'Another shop took this request, or the customer cancelled it.');
      } else if (!quiet) {
        setState(() => _error = e.message);
      }
    }
  }

  Future<void> _run(Future<RoadsideRequest?> Function(RoadsideApi api) action, String done, {bool close = false}) async {
    setState(() => _busy = true);
    final roadside = context.read<RoadsideController>();
    try {
      final r = await action(context.read<RoadsideApi>());
      roadside.load(quiet: true);
      if (!mounted) return;
      showSnack(context, done);
      if (close || r == null) {
        Navigator.of(context).pop();
        return;
      }
      setState(() => _request = r);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.fieldErrors.values.firstOrNull ?? e.message);
      _load(quiet: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _launch(Uri uri, String what) async {
    final opened = await context.read<Links>().open(uri);
    if (!opened && mounted) showSnack(context, 'Could not open $what on this device.');
  }

  Future<void> _accept(RoadsideRequest r) async {
    final eta = int.tryParse(_eta.text.trim());
    if (eta == null || eta < 5 || eta > 240) {
      showSnack(context, 'Say how many minutes you need to get there (5 to 240).');
      return;
    }
    await _run(
      (api) => api.accept(r.id, garageId: _branchId ?? r.branches.firstOrNull?.id, etaMinutes: eta),
      'Accepted. The customer can see you are coming.',
    );
  }

  Future<void> _complete(RoadsideRequest r) async {
    final result = await showGlassDialog<(double, String, bool)>(
      context: context,
      builder: (_) => _CompleteDialog(calloutFee: r.calloutFee ?? 0),
    );
    if (result == null || !mounted) return;
    await _run(
      (api) => api.setStatus(r.id, RoadsideStatus.completed, amount: result.$1, workNote: result.$2, cashReceived: result.$3),
      'Job done.',
    );
  }

  Future<void> _release(RoadsideRequest r) async {
    final reason = await askForReason(
      context,
      title: "Can't come after all?",
      message: 'The request goes back to other shops nearby, and the customer sees your reason.',
      confirmLabel: 'Drop the job',
      reasonLabel: 'Reason for the customer',
    );
    if (reason == null || !mounted) return;
    await _run((api) async {
      await api.release(r.id, reason.trim());
      return null;
    }, 'The request is open for other shops again.');
  }

  Future<void> _cancel(RoadsideRequest r) async {
    final reason = await askForReason(
      context,
      title: 'Cancel the request?',
      message: r.shop == null ? 'Shops nearby stop seeing it.' : '${r.shop!.name} is told not to come.',
      confirmLabel: 'Cancel request',
      reasonRequired: false,
      reasonLabel: 'Reason (optional)',
    );
    if (reason == null || !mounted) return;
    await _run(
      (api) => api.setStatus(r.id, RoadsideStatus.cancelled, reason: reason.trim().isEmpty ? null : reason.trim()),
      'Request cancelled.',
    );
  }

  Future<void> _pay(RoadsideRequest r) async {
    final choice = await showSandboxPayment(context, r.finalAmount ?? 0);
    if (choice == null || !mounted) return;
    await _run((api) => api.pay(r.id, choice.$1, simulateFailure: !choice.$2), 'Paid. Thank you!');
  }

  String _nextLabel(RoadsideStatus s) => switch (s) {
    RoadsideStatus.onTheWay => "I'm on the way",
    RoadsideStatus.arrived => "I've arrived",
    RoadsideStatus.completed => 'Finish the job',
    _ => s.label,
  };

  @override
  Widget build(BuildContext context) {
    final r = _request;
    if (r == null || (_error != null && _isShop && r.status == RoadsideStatus.open)) {
      return Scaffold(
        appBar: AppBar(),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(icon: Icons.car_crash_outlined, title: 'Request not available', message: _error),
      );
    }
    final shop = _isShop;
    final pins = [
      MapPin(key: const Key('pin-car'), point: r.location, icon: Icons.car_crash, color: AppColors.error),
      if (r.shop?.location != null) MapPin(key: const Key('pin-shop'), point: r.shop!.location!, icon: Icons.storefront),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(r.code)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Row(
              children: [
                Icon(r.problem.icon, color: AppColors.error),
                const SizedBox(width: 8),
                Expanded(child: Text(r.problem.label, style: Theme.of(context).textTheme.titleLarge)),
                StatusPill(
                  key: const Key('roadside-status'),
                  label: r.statusLabel,
                  color: switch (r.status) {
                    RoadsideStatus.open => AppColors.pending,
                    RoadsideStatus.cancelled => AppColors.error,
                    RoadsideStatus.completed => AppColors.muted,
                    _ => AppColors.primary,
                  },
                ),
              ],
            ),
            Text(
              [if (shop) r.customerName, if (r.createdAt != null) 'Asked ${formatWhen(r.createdAt!)}'].join(' · '),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 190,
                child: ShopMap(
                  key: ValueKey('${r.id}-${r.shop?.id}'),
                  center: r.location,
                  zoom: 14,
                  interactive: false,
                  fitPins: true,
                  pins: pins,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _statusCard(r, shop),
            if (!shop && r.waitedLong()) ...[
              const SizedBox(height: 12),
              _callDirectlyCard(r),
            ],
            const SizedBox(height: 12),
            _detailsCard(r, shop),
            if (r.finalAmount != null) ...[
              const SizedBox(height: 12),
              _billCard(r),
            ],
            const SizedBox(height: 12),
            ..._actions(r, shop),
            if (r.history.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Updates', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final h in r.history.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Icon(Icons.circle, size: 8, color: AppColors.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(h.note ?? ''),
                            Text(
                              [if (h.at != null) formatWhen(h.at!), if (h.by != null) h.by!].join(' · '),
                              style: const TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Customer, after waiting a while with no shop: nearby shops to call directly.
  Widget _callDirectlyCard(RoadsideRequest r) {
    if (!_helpersAsked) {
      _helpersAsked = true;
      context.read<RoadsideApi>().nearby(r.location).then((h) {
        if (mounted) setState(() => _helpers = h);
      }, onError: (_) {});
    }
    final callable = (_helpers ?? const <RoadsideHelper>[]).where((h) => (h.phone ?? '').isNotEmpty).toList();
    return AppCard(
      key: const Key('roadside-call-directly'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('No shop has answered yet', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          const Text(
            'Shops may be busy. You can keep waiting, or call one directly.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          if (_helpers == null) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
          for (final h in callable)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${h.name} · ${formatDistance(h.distanceKm)}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
                  OutlinedButton.icon(
                    key: Key('roadside-call-helper-${h.id}'),
                    onPressed: () => _launch(Links.call(h.phone!), 'the phone app'),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Who is coming and when, or what the shop should do next.
  Widget _statusCard(RoadsideRequest r, bool shop) {
    final s = r.shop;
    final String text;
    if (r.status == RoadsideStatus.open) {
      text = shop
          ? 'Nearest branch: ${r.branches.isEmpty ? '-' : '${r.branches.first.name}, ${formatDistance(r.branches.first.distanceKm)} away'}'
          : 'Waiting for a shop nearby to accept. Keep your phone on.'
              '${r.expiresAt == null ? '' : ' If no shop accepts by ${formatTime(r.expiresAt!)}, the request closes.'}';
    } else if (r.expired) {
      text = 'No shop accepted in time, so the request was closed. '
          '${shop ? '' : 'You can ask again, or call a garage directly.'}';
    } else if (r.status == RoadsideStatus.cancelled) {
      text = 'Cancelled${r.cancelReason == null ? '' : ': ${r.cancelReason}'}';
    } else if (s == null) {
      text = r.status.label;
    } else if (r.status == RoadsideStatus.completed) {
      text = '${shop ? 'You' : s.name} finished the job${r.completedAt == null ? '' : ' ${formatWhen(r.completedAt!)}'}.';
    } else if (r.status == RoadsideStatus.arrived) {
      text = shop ? 'You are with the customer.' : '${s.name} has arrived.';
    } else {
      final eta = r.etaMinutes == null ? '' : ' About ${r.etaMinutes} min${r.acceptedAt == null ? '' : ' from ${formatTime(r.acceptedAt!)}'}.';
      text = shop
          ? '${s.name} is taking this job.$eta'
          : '${s.name} is ${r.status == RoadsideStatus.onTheWay ? 'on the way' : 'coming'}.$eta'
              '${s.distanceKm == null ? '' : ' (${formatDistance(s.distanceKm!)} away)'}';
    }
    return Container(
      key: const Key('roadside-status-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (r.status == RoadsideStatus.open ? AppColors.accent : AppColors.primary).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  Widget _detailsCard(RoadsideRequest r, bool shop) {
    final s = r.shop;
    return AppCard(
      key: const Key('roadside-details'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((r.locationNote ?? '').isNotEmpty) _line(Icons.place_outlined, r.locationNote!),
          if ((r.description ?? '').isNotEmpty) _line(Icons.notes, r.description!),
          if (r.vehicle != null) _line(Icons.directions_car_outlined, [r.vehicle!, if (r.vehicleReg != null) r.vehicleReg!].join(' · ')),
          if (shop)
            _line(Icons.call_outlined, r.contactPhone ?? 'Phone shown once you accept')
          else if (s != null)
            _line(Icons.storefront_outlined, [s.name, if (s.phone != null) s.phone!].join(' · ')),
          if (r.calloutFee != null) _line(Icons.payments_outlined, 'Call-out fee ${formatBdt(r.calloutFee!)} (work extra)'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (shop && r.contactPhone != null)
                OutlinedButton.icon(
                  key: const Key('roadside-call-customer'),
                  onPressed: () => _launch(Links.call(r.contactPhone!), 'the phone app'),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Call'),
                ),
              if (shop)
                OutlinedButton.icon(
                  key: const Key('roadside-directions'),
                  onPressed: () => _launch(Links.directions(r.location), 'maps'),
                  icon: const Icon(Icons.directions_outlined),
                  label: const Text('Directions'),
                ),
              if (!shop && s?.phone != null)
                OutlinedButton.icon(
                  key: const Key('roadside-call-shop'),
                  onPressed: () => _launch(Links.call(s!.phone!), 'the phone app'),
                  icon: const Icon(Icons.call_outlined),
                  label: const Text('Call'),
                ),
              if (!shop && s != null)
                OutlinedButton.icon(
                  key: const Key('roadside-message-shop'),
                  onPressed: () => openShopChat(context, garageId: s.id),
                  icon: const Icon(Icons.forum_outlined),
                  label: const Text('Message'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _billCard(RoadsideRequest r) {
    final p = r.payment;
    return AppCard(
      key: const Key('roadside-bill'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(p.paid ? Icons.receipt_long : Icons.request_quote_outlined, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(child: Text(p.paid ? 'Receipt' : 'Bill', style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(r.code, style: const TextStyle(color: AppColors.muted)),
            ],
          ),
          if ((r.workNote ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(r.workNote!),
          ],
          const Divider(height: 20),
          if (r.calloutFee != null)
            Text('Includes the call-out fee of ${formatBdt(r.calloutFee!)}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          AmountRow('Total', r.finalAmount!, bold: true),
          const Divider(height: 16),
          Row(
            children: [
              Expanded(child: Text(p.paid ? 'Payment: ${p.methodLabel}' : 'Payment')),
              StatusPill(
                key: const Key('roadside-payment-status'),
                label: p.paid ? 'Paid' : 'Not paid yet',
                color: p.paid ? AppColors.primary : AppColors.pending,
              ),
            ],
          ),
          if (p.paidAt != null)
            Text('Paid ${formatWhen(p.paidAt!)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          if (p.reference != null)
            Text('Transaction ${p.reference}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }

  List<Widget> _actions(RoadsideRequest r, bool shop) {
    final a = r.actions;
    final out = <Widget>[];
    void gap() => out.add(const SizedBox(height: 8));
    if (shop && a.canAccept) {
      if (r.branches.length > 1) {
        out.addAll([
          DropdownButtonFormField<int>(
            dropdownColor: Colors.white,
            key: const Key('roadside-branch'),
            isExpanded: true,
            initialValue: _branchId ?? r.branches.first.id,
            decoration: const InputDecoration(labelText: 'Send from'),
            items: [
              for (final b in r.branches)
                DropdownMenuItem(
                  value: b.id,
                  child: Text('${b.name} · ${formatDistance(b.distanceKm)} · ${formatBdt(b.fee)}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _branchId = v),
          ),
          const SizedBox(height: 8),
        ]);
      }
      out.add(TextField(
        key: const Key('roadside-eta'),
        controller: _eta,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'You can be there in (minutes)'),
      ));
      gap();
      out.add(FilledButton.icon(
        key: const Key('roadside-accept'),
        onPressed: _busy ? null : () => _accept(r),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.check),
        label: Text('Accept · call-out ${formatBdt((r.branches.where((b) => b.id == _branchId).firstOrNull ?? r.branches.firstOrNull)?.fee ?? 0)}'),
      ));
      if (a.canDecline) {
        out.add(TextButton(
          key: const Key('roadside-decline'),
          onPressed: _busy
              ? null
              : () => _run((api) async {
                    await api.decline(r.id);
                    return null;
                  }, 'Hidden from your list.'),
          child: const Text('Not this one'),
        ));
      }
    }
    if (shop && a.nextStatus != null) {
      final next = a.nextStatus!;
      out.add(FilledButton(
        key: const Key('roadside-next'),
        onPressed: _busy ? null : () => next == RoadsideStatus.completed ? _complete(r) : _run((api) => api.setStatus(r.id, next), 'Updated.'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: Text(_nextLabel(next)),
      ));
      gap();
    }
    if (shop && a.canMarkCash) {
      out.add(FilledButton.tonalIcon(
        key: const Key('roadside-cash'),
        onPressed: _busy ? null : () => _run((api) => api.cashReceived(r.id), 'Cash recorded.'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.payments_outlined),
        label: Text('Cash received · ${formatBdt(r.finalAmount ?? 0)}'),
      ));
      gap();
    }
    if (shop && a.canRelease) {
      out.add(TextButton(
        key: const Key('roadside-release'),
        onPressed: _busy ? null : () => _release(r),
        style: TextButton.styleFrom(foregroundColor: AppColors.error),
        child: const Text("Can't come after all"),
      ));
    }
    if (!shop && a.canPay) {
      out.add(FilledButton.icon(
        key: const Key('roadside-pay'),
        onPressed: _busy ? null : () => _pay(r),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.lock_outline),
        label: Text('Pay ${formatBdt(r.finalAmount ?? 0)} online'),
      ));
      out.add(const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text('Or pay the shop in cash; they mark it here.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
      ));
      gap();
    }
    if (!shop && r.status == RoadsideStatus.cancelled) {
      out.add(FilledButton.icon(
        key: const Key('roadside-ask-again'),
        onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => RequestHelpScreen(again: r),
        )),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: AppColors.error),
        icon: const Icon(Icons.sos),
        label: const Text('Ask for help again'),
      ));
      gap();
    }
    if (!shop && a.canCancel) {
      out.add(TextButton(
        key: const Key('roadside-cancel'),
        onPressed: _busy ? null : () => _cancel(r),
        style: TextButton.styleFrom(foregroundColor: AppColors.error),
        child: const Text('Cancel request'),
      ));
    }
    return out;
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// Shop: what was charged in total, what was done, and whether the cash was paid.
class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.calloutFee});

  final double calloutFee;

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  late final _amount = TextEditingController(
    text: widget.calloutFee == widget.calloutFee.roundToDouble() ? widget.calloutFee.toInt().toString() : '${widget.calloutFee}',
  );
  final _note = TextEditingController();
  bool _cash = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Finish the job'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('roadside-amount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Total charged (৳)',
                helperText: 'Call-out fee ${formatBdt(widget.calloutFee)} plus the work',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('roadside-work'),
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'What you did (optional)', counterText: ''),
            ),
            CheckboxListTile(
              key: const Key('roadside-cash-now'),
              contentPadding: EdgeInsets.zero,
              value: _cash,
              onChanged: (v) => setState(() => _cash = v ?? false),
              title: const Text('Customer paid in cash'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
        FilledButton(
          key: const Key('roadside-finish'),
          onPressed: () {
            final n = double.tryParse(_amount.text.trim());
            if (n == null || n < 0 || n > 1000000) {
              setState(() => _error = 'Enter the total charged.');
              return;
            }
            Navigator.pop(context, (n, _note.text.trim(), _cash));
          },
          child: const Text('Finish'),
        ),
      ],
    );
  }
}
