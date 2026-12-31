/// One uncommitted file in a checkout under `Active/` that holds the train.
class const HeldFile({
  /// By path in its repo.
  required final String file,

  /// The session known to have written it, by name, or null when that cannot be
  /// said for certain.
  required final String? writer,

  /// Whether a session that wrote to it has not finished its turn.
  required final bool isBeingWritten,

  /// False for a file no queued item touches, listed because the writer of one
  /// that does wrote it too.
  required final bool blocksTrain,
}) {
  factory fromJson(Map<String, dynamic> json) => HeldFile(
    file: json['file'] as String,
    writer: json['writer'] as String?,
    isBeingWritten: json['isBeingWritten'] as bool,
    blocksTrain: json['blocksTrain'] as bool,
  );

  Map<String, Object?> toJson() => {
    'file': file,
    'writer': writer,
    'isBeingWritten': isBeingWritten,
    'blocksTrain': blocksTrain,
  };
}

/// A checkout whose uncommitted files the release train waits on.
class const HeldCheckout({
  /// By path under `Active/`.
  required final String repo,
  required final List<HeldFile> files,
  required final int waitingItemCount,

  /// When the longest waiting of them was queued.
  required final DateTime waitingSince,
}) {
  factory fromJson(Map<String, dynamic> json) => HeldCheckout(
    repo: json['repo'] as String,
    files: [
      for (final file in json['files'] as List<dynamic>)
        HeldFile.fromJson(file as Map<String, dynamic>),
    ],
    waitingItemCount: json['waitingItemCount'] as int,
    waitingSince: DateTime.parse(json['waitingSince'] as String),
  );

  Map<String, Object?> toJson() => {
    'repo': repo,
    'files': [for (final file in files) file.toJson()],
    'waitingItemCount': waitingItemCount,
    'waitingSince': waitingSince.toUtc().toIso8601String(),
  };

  /// Its entry among those that need the user.
  String get entryId => 'held:$repo';

  /// The repo's own name, which is its app's when it holds one.
  String get repoName => repo.split('/').last;

  bool get isBeingWritten => files.any((file) => file.isBeingWritten);

  String get title =>
      '$waitingItemCount ${waitingItemCount == 1 ? 'item waits' : 'items wait'} '
      'on uncommitted files';

  /// Who wrote the files, `unknown` standing for those no one is known to have.
  String get writersCaption =>
      {for (final file in files) file.writer ?? 'unknown writer'}.join(', ');

  /// What tells two readings of it apart.
  String get signature => toJson().toString();
}
