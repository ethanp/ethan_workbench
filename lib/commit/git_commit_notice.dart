import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

enum GitCommitNoticeTone({required final Color foreground}) {
  info(foreground: EColors.textSecondary),
  success(foreground: EColors.success),
  danger(foreground: EColors.danger),
}

class const GitCommitNotice({
  required final String text,
  required final GitCommitNoticeTone tone,
}) {
  factory fromJson(Map<String, dynamic> json) => GitCommitNotice(
    text: json['text'] as String,
    tone: GitCommitNoticeTone.values.byName(json['tone'] as String),
  );

  Map<String, Object?> toJson() => {'text': text, 'tone': tone.name};

  factory info(String text) =>
      GitCommitNotice(text: text, tone: GitCommitNoticeTone.info);

  factory success(String text) =>
      GitCommitNotice(text: text, tone: GitCommitNoticeTone.success);

  factory danger(String text) =>
      GitCommitNotice(text: text, tone: GitCommitNoticeTone.danger);
}
