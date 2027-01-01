import 'dart:math';

/// A numbered mark the user drew on a picture, as far as the note beside the
/// picture needs it.
class const PictureMark({
  /// Empty for a mark without one.
  required final String note,

  /// Where the line to the note leaves the mark: its rightmost point, in the
  /// picture's own pixels.
  required final Point<double> lineStart,
}) {
  /// [json] is one mark as the apps send it.
  factory fromJson(Map<String, dynamic> json) {
    double at(String key) => (json[key] as num).toDouble();
    return PictureMark(
      note: json['note'] as String? ?? '',
      lineStart: switch (json['kind']) {
        'box' => Point(at('x') + at('width'), at('y') + at('height') / 2),
        'arrow' =>
          at('fromX') > at('toX')
              ? Point(at('fromX'), at('fromY'))
              : Point(at('toX'), at('toY')),
        'point' => Point(at('x'), at('y')),
        final kind => throw FormatException('Unknown kind of mark: $kind'),
      },
    );
  }

  /// The marks of one picture's `markup`, in their numbered order.
  static List<PictureMark> listFromMarkup(Object? markup) => [
    if (markup case {'marks': final List<dynamic> marks})
      for (final mark in marks)
        PictureMark.fromJson(mark as Map<String, dynamic>),
  ];
}
