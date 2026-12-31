import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'git_commit_notice.dart';

extension GitCommitNoticeToneColor on GitCommitNoticeTone {
  Color get foreground => switch (this) {
    GitCommitNoticeTone.info => EColors.textSecondary,
    GitCommitNoticeTone.success => EColors.success,
    GitCommitNoticeTone.danger => EColors.danger,
  };
}
