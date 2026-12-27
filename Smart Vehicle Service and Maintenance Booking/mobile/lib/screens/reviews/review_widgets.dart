import 'package:flutter/material.dart';

import '../../models/review.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

const _starColor = AppColors.accent;

/// Read-only stars, with half stars: 4.5 -> ★★★★⯨.
class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.rating, this.size = 16, this.color = _starColor});

  final double rating;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${rating.toStringAsFixed(1)} out of 5 stars',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++)
              Icon(
                rating >= i
                    ? Icons.star_rounded
                    : rating >= i - 0.5
                    ? Icons.star_half_rounded
                    : Icons.star_outline_rounded,
                size: size,
                color: color,
              ),
          ],
        ),
      ),
    );
  }
}

/// Five tappable stars for choosing a rating.
class StarPicker extends StatelessWidget {
  const StarPicker({super.key, required this.value, required this.onChanged, this.size = 40});

  final int value;
  final ValueChanged<int> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Shrinks to fit narrow dialogs instead of overflowing.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            key: Key('review-star-$i'),
            tooltip: '$i star${i == 1 ? '' : 's'}',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            iconSize: size,
            onPressed: () => onChanged(i),
            icon: Icon(i <= value ? Icons.star_rounded : Icons.star_outline_rounded, color: _starColor),
          ),
      ],
      ),
    );
  }
}

/// "★ 4.5 · 12 reviews", or "New · no reviews yet".
class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.average, required this.count, this.onDark = false});

  final double average;
  final int count;

  /// White text, for the green garage header.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final muted = onDark ? Colors.white70 : AppColors.muted;
    if (count == 0) {
      return Text('New · no reviews yet', key: const Key('rating-badge'), style: TextStyle(color: muted, fontSize: 13));
    }
    // One piece of text, so it wraps instead of overflowing in narrow cards.
    return Text.rich(
      key: const Key('rating-badge'),
      TextSpan(
        children: [
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.star_rounded, color: _starColor, size: 18),
          ),
          TextSpan(
            text: ' ${average.toStringAsFixed(1)}',
            style: TextStyle(fontWeight: FontWeight.w700, color: onDark ? Colors.white : AppColors.primaryDark),
          ),
          TextSpan(text: '  ·  $count review${count == 1 ? '' : 's'}', style: TextStyle(color: muted, fontSize: 13)),
        ],
      ),
    );
  }
}

/// Big average on the left, one bar per star count on the right.
class ReviewSummaryCard extends StatelessWidget {
  const ReviewSummaryCard({super.key, required this.summary, this.selectedStars, this.onStarsTap});

  final ReviewSummary summary;

  /// The star filter in use, highlighted.
  final int? selectedStars;

  /// Tapping a bar filters the list to that rating.
  final ValueChanged<int>? onStarsTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const Key('review-summary'),
      child: Row(
        children: [
          Column(
            children: [
              Text(
                summary.average.toStringAsFixed(1),
                key: const Key('review-average'),
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
              ),
              StarRow(rating: summary.average),
              const SizedBox(height: 4),
              Text(
                '${summary.count} review${summary.count == 1 ? '' : 's'}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              children: [
                for (var stars = 5; stars >= 1; stars--)
                  InkWell(
                    key: Key('review-bar-$stars'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: onStarsTap == null || summary.countFor(stars) == 0 ? null : () => onStarsTap!(stars),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            child: Text(
                              '$stars',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selectedStars == stars ? FontWeight.w800 : FontWeight.w500,
                              ),
                            ),
                          ),
                          const Icon(Icons.star_rounded, size: 12, color: _starColor),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: summary.count == 0 ? 0 : summary.countFor(stars) / summary.count,
                                minHeight: 8,
                                backgroundColor: AppColors.sage,
                                color: selectedStars == null || selectedStars == stars ? _starColor : AppColors.border,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 28,
                            child: Text(
                              '${summary.countFor(stars)}',
                              textAlign: TextAlign.end,
                              style: const TextStyle(color: AppColors.muted, fontSize: 12),
                            ),
                          ),
                        ],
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
}

String _day(DateTime d) => '${d.day} ${monthShort(d)} ${d.year}';

/// One review: who, stars, when, what they had done, the comment and the
/// garage's reply.
class ReviewTile extends StatelessWidget {
  const ReviewTile({super.key, required this.review, this.showAuthor = true, this.footer});

  final Review review;

  /// False on the customer's own booking ("Your review").
  final bool showAuthor;

  /// Buttons under the review (edit, reply).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final r = review;
    final about = [?r.serviceName, ?r.vehicle].join(' · ');
    return AppCard(
      key: Key('review-${r.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (showAuthor) ...[
                CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.sage,
                  child: Text(
                    r.customerName.isEmpty ? '?' : r.customerName[0].toUpperCase(),
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showAuthor) Text(r.customerName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StarRow(rating: r.rating.toDouble(), size: 16),
                        Text(ratingLabel(r.rating), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                '${_day(r.createdAt)}${r.edited ? ' · edited' : ''}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
          if (about.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(about, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ],
          if (r.comment != null && r.comment!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(r.comment!),
          ],
          if (r.hasReply) ...[
            const SizedBox(height: 10),
            Container(
              key: Key('review-${r.id}-reply'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.storefront_outlined, size: 16, color: AppColors.primary),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Reply from the garage',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppColors.primaryDark),
                        ),
                      ),
                      if (r.repliedAt != null)
                        Text(_day(r.repliedAt!), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(r.reply!),
                ],
              ),
            ),
          ],
          ?footer,
        ],
      ),
    );
  }
}

/// Customer: rate the garage (or change an earlier review).
Future<ReviewInput?> askReview(BuildContext context, {required String garageName, Review? initial, int rating = 0}) =>
    showGlassDialog<ReviewInput>(
      context: context,
      builder: (_) => _ReviewDialog(garageName: garageName, initial: initial, rating: initial?.rating ?? rating),
    );

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.garageName, required this.rating, this.initial});

  final String garageName;
  final Review? initial;
  final int rating;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late int _rating = widget.rating;
  late final _comment = TextEditingController(text: widget.initial?.comment ?? '');
  bool _missingRating = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _save() {
    if (_rating == 0) {
      setState(() => _missingRating = true);
      return;
    }
    Navigator.pop(context, ReviewInput(rating: _rating, comment: _comment.text));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return AlertDialog(
      title: Text(editing ? 'Edit your review' : 'Rate ${widget.garageName}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StarPicker(
              value: _rating,
              onChanged: (v) => setState(() {
                _rating = v;
                _missingRating = false;
              }),
            ),
            const SizedBox(height: 4),
            Text(
              _missingRating ? 'Tap a star to rate.' : (_rating == 0 ? 'How was the service?' : ratingLabel(_rating)),
              key: const Key('review-rating-label'),
              style: TextStyle(
                color: _missingRating ? AppColors.error : AppColors.primaryDark,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('review-comment'),
              controller: _comment,
              maxLines: 4,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Your review (optional)',
                hintText: 'What went well? What could be better?',
                alignLabelWithHint: true,
              ),
            ),
            const Text(
              'Your first name and initial are shown with your review.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('review-submit'),
          onPressed: _save,
          child: Text(editing ? 'Save changes' : 'Post review'),
        ),
      ],
    );
  }
}

/// Garage owner: a public reply to a review.
Future<String?> askReply(BuildContext context, {String? initial}) =>
    showGlassDialog<String>(context: context, builder: (_) => _ReplyDialog(initial: initial));

class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog({this.initial});

  final String? initial;

  @override
  State<_ReplyDialog> createState() => _ReplyDialogState();
}

class _ReplyDialogState extends State<_ReplyDialog> {
  final _form = GlobalKey<FormState>();
  late final _reply = TextEditingController(text: widget.initial ?? '');

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Reply to the review' : 'Edit your reply'),
      content: Form(
        key: _form,
        child: TextFormField(
          key: const Key('reply-field'),
          controller: _reply,
          autofocus: true,
          maxLines: 4,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Reply',
            helperText: 'Shown under the review.',
            alignLabelWithHint: true,
          ),
          validator: (v) => (v ?? '').trim().length < 2 ? 'Write a reply.' : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('reply-send'),
          onPressed: () {
            if (_form.currentState!.validate()) Navigator.pop(context, _reply.text.trim());
          },
          child: Text(widget.initial == null ? 'Post reply' : 'Save reply'),
        ),
      ],
    );
  }
}
