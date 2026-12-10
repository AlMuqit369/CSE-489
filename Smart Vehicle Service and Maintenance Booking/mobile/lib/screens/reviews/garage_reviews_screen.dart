import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/review.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'review_widgets.dart';

/// All of a garage's reviews, newest first, with the star breakdown. The
/// garage's owner ([canReply]) can reply to each one from here.
class GarageReviewsScreen extends StatefulWidget {
  const GarageReviewsScreen({super.key, required this.garageId, required this.garageName, this.canReply = false});

  final int garageId;
  final String garageName;
  final bool canReply;

  @override
  State<GarageReviewsScreen> createState() => _GarageReviewsScreenState();
}

class _GarageReviewsScreenState extends State<GarageReviewsScreen> {
  static const _pageSize = 20;

  ReviewSummary? _summary;
  List<Review> _reviews = const [];
  bool _hasMore = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int? _stars;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await context.read<GarageApi>().reviews(
        widget.garageId,
        offset: more ? _reviews.length : 0,
        limit: _pageSize,
        stars: _stars,
      );
      if (!mounted) return;
      setState(() {
        _summary = page.summary;
        _reviews = more ? [..._reviews, ...page.reviews] : page.reviews;
        _hasMore = page.hasMore;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _filter(int? stars) {
    setState(() => _stars = stars);
    _load();
  }

  Future<void> _reply(Review r) async {
    final text = await askReply(context, initial: r.reply);
    if (text == null || !mounted || r.bookingId == null) return;
    setState(() => _busy = true);
    try {
      await context.read<BookingsController>().replyToReview(r.bookingId!, text);
      if (!mounted) return;
      showSnack(context, 'Reply posted');
      await _load();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: Text(widget.canReply ? 'Your reviews' : 'Reviews')),
      body: summary == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : EmptyState(icon: Icons.error_outline, title: 'Could not load reviews', message: _error),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text(widget.garageName, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ReviewSummaryCard(summary: summary, selectedStars: _stars, onStarsTap: _filter),
                  const SizedBox(height: 12),
                  if (summary.count > 0)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _chip(null, 'All'),
                        for (var s = 5; s >= 1; s--) _chip(s, '$s ★'),
                      ],
                    ),
                  const SizedBox(height: 8),
                  if (summary.count == 0)
                    EmptyState(
                      icon: Icons.reviews_outlined,
                      title: 'No reviews yet',
                      message: widget.canReply
                          ? 'Customers can rate your garage once their vehicle is delivered.'
                          : 'Be the first to review this garage after your service.',
                    )
                  else if (_reviews.isEmpty && !_loading)
                    EmptyState(icon: Icons.filter_alt_off_outlined, title: 'No $_stars-star reviews'),
                  for (final r in _reviews) ...[
                    ReviewTile(
                      review: r,
                      footer: widget.canReply && r.bookingId != null
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                key: Key('review-${r.id}-reply-button'),
                                onPressed: _busy ? null : () => _reply(r),
                                icon: Icon(r.hasReply ? Icons.edit_outlined : Icons.reply, size: 18),
                                label: Text(r.hasReply ? 'Edit reply' : 'Reply'),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_hasMore)
                    Center(
                      child: _loading
                          ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                          : OutlinedButton(
                              key: const Key('reviews-more'),
                              onPressed: () => _load(more: true),
                              child: const Text('Show more reviews'),
                            ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _chip(int? stars, String label) => ChoiceChip(
    key: Key('review-filter-${stars ?? 'all'}'),
    label: Text(label),
    selected: _stars == stars,
    showCheckmark: false,
    onSelected: (_) => _filter(stars),
  );
}
