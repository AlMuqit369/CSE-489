DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// A customer's rating of a garage after a delivered booking, with the
/// garage's optional reply.
class Review {
  const Review({
    required this.id,
    required this.rating,
    required this.customerName,
    required this.createdAt,
    this.comment,
    this.serviceName,
    this.vehicle,
    this.updatedAt,
    this.reply,
    this.repliedAt,
    this.bookingId,
  });

  final int id;

  /// 1 to 5 stars.
  final int rating;
  final String? comment;

  /// Shortened for privacy, e.g. "Alex M.".
  final String customerName;
  final String? serviceName;

  /// "Toyota Corolla".
  final String? vehicle;
  final DateTime createdAt;

  /// Set when the customer changed the review.
  final DateTime? updatedAt;
  final String? reply;
  final DateTime? repliedAt;

  /// Only in the garage owner's own list, so they can reply from the booking.
  final int? bookingId;

  bool get edited => updatedAt != null;
  bool get hasReply => reply != null && reply!.isNotEmpty;

  factory Review.fromJson(Map<String, dynamic> json) => Review(
    id: (json['id'] as num).toInt(),
    rating: (json['rating'] as num).toInt(),
    comment: json['comment'] as String?,
    customerName: json['customer_name'] as String? ?? 'Customer',
    serviceName: json['service_name'] as String?,
    vehicle: json['vehicle'] as String?,
    createdAt: _date(json['created_at']) ?? DateTime.now(),
    updatedAt: _date(json['updated_at']),
    reply: json['reply'] as String?,
    repliedAt: _date(json['replied_at']),
    bookingId: (json['booking_id'] as num?)?.toInt(),
  );
}

/// A garage's average, count and how many reviews gave each number of stars.
class ReviewSummary {
  const ReviewSummary({this.average = 0, this.count = 0, this.breakdown = const {}});

  final double average;
  final int count;

  /// stars (1-5) -> number of reviews.
  final Map<int, int> breakdown;

  int countFor(int stars) => breakdown[stars] ?? 0;

  factory ReviewSummary.fromJson(Map<String, dynamic> json) {
    final raw = json['breakdown'] as Map? ?? const {};
    return ReviewSummary(
      average: (json['average_rating'] as num?)?.toDouble() ?? 0,
      count: (json['review_count'] as num?)?.toInt() ?? 0,
      breakdown: {for (final e in raw.entries) int.parse(e.key.toString()): (e.value as num).toInt()},
    );
  }
}

/// One page of a garage's reviews.
class ReviewPage {
  const ReviewPage({required this.summary, required this.reviews, this.hasMore = false});

  final ReviewSummary summary;
  final List<Review> reviews;
  final bool hasMore;

  factory ReviewPage.fromJson(Map<String, dynamic> json) => ReviewPage(
    summary: ReviewSummary.fromJson(json['summary'] as Map<String, dynamic>? ?? const {}),
    reviews: (json['reviews'] as List? ?? const []).map((r) => Review.fromJson(r as Map<String, dynamic>)).toList(),
    hasMore: json['has_more'] as bool? ?? false,
  );
}

/// What the customer sends when rating a booking.
class ReviewInput {
  const ReviewInput({required this.rating, this.comment = ''});

  final int rating;
  final String comment;

  Map<String, dynamic> toJson() => {'rating': rating, 'comment': comment.trim()};
}

/// "Excellent", "Good", ... for 1-5 stars.
String ratingLabel(int stars) => switch (stars) {
  5 => 'Excellent',
  4 => 'Good',
  3 => 'Okay',
  2 => 'Poor',
  1 => 'Very poor',
  _ => '',
};
