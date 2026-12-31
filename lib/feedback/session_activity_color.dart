import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'session_progress.dart';

/// The color time spent on each activity has in the diary and the work record.
extension SessionActivityColor on SessionActivity {
  Color get color => switch (this) {
    SessionActivity.reading => EColors.pending,
    SessionActivity.changing => EColors.accentGlow,
    SessionActivity.testing => const Color(0xFF4FD07A),
    SessionActivity.running => EColors.warning,
    SessionActivity.shipping => EColors.shipping,
    SessionActivity.waiting => const Color(0xFFEC6FB0),
  };

  String get legendLabel => this == SessionActivity.waiting
      ? 'Waiting for you'
      : name[0].toUpperCase() + name.substring(1);
}
