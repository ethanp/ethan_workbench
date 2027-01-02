import '../version_skew/known_names.dart';

/// What a design-first review asked the user to judge.
enum FeedbackReviewKind() {
  design,
  build,
}

/// One design of a design review.
class const ReviewedDesign({
  required final String name,

  /// How it serves the need, and what it gives up.
  required final String idea,
});

/// A picture handed over with a review, as the service kept it.
class const ReviewPicture({
  required final String label,
  required final String file,

  /// The design it shows; null on a build review.
  final String? design,
}) {
  factory fromJson(Map<String, dynamic> json) => ReviewPicture(
    label: json['label'] as String,
    file: json['file'] as String,
    design: json['option'] as String?,
  );
}

/// One time design-first feedback was handed to the user, with what they said.
class const FeedbackReview({
  required final String id,
  required final FeedbackReviewKind kind,
  required final DateTime askedAt,

  /// The need the designs serve, or what was built.
  required final String prose,

  /// In the order they are numbered; empty on a build review.
  required final List<ReviewedDesign> designs,
  required final List<ReviewPicture> pictures,

  /// Null while it waits for the user.
  final String? answer,
  final DateTime? answeredAt,
}) {
  /// The design the answer chose as it stands; null when the answer says
  /// something else.
  String? get pickedDesign => kind == FeedbackReviewKind.design
      ? designs.where((design) => design.name == answer).firstOrNull?.name
      : null;

  factory fromJson(Map<String, dynamic> json) {
    final kind = FeedbackReviewKind.values.named(json['kind']);
    return FeedbackReview(
      id: json['id'] as String,
      kind: kind,
      askedAt: DateTime.parse(json['askedAt'] as String),
      prose: json['context'] as String? ?? '',
      designs: [
        if (kind == FeedbackReviewKind.design)
          for (final option in json['options'] as List<dynamic>)
            ReviewedDesign(
              name: (option as Map<String, dynamic>)['label'] as String,
              idea: option['description'] as String? ?? '',
            ),
      ],
      pictures: [
        for (final picture in json['pictures'] as List<dynamic>)
          ReviewPicture.fromJson(picture as Map<String, dynamic>),
      ],
      answer: json['answer'] as String?,
      answeredAt: DateTime.tryParse(json['answeredAt'] as String? ?? ''),
    );
  }
}
