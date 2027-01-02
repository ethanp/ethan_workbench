import 'dart:async';

import '../line_age/line_age_analysis.dart';
import '../line_age/line_age_analysis_cancelled.dart';
import '../line_age/line_age_report.dart';
import '../line_age/line_age_update.dart';
import 'deploy_http_client.dart';
import 'server_request_exception.dart';

/// Line age measured by the Mac.
class RemoteLineAge({
  required final DeployServerClient server,

  /// Which repo, or the fleet, in the service's own terms.
  required final Map<String, String> query,
  @override required final String title,
  @override required final bool comparesRepos,
}) extends LineAgeAnalysis {
  factory fleet({required DeployServerClient server}) => RemoteLineAge(
    server: server,
    query: const {'fleet': 'true'},
    title: LineAgeReport.flutterFleetName,
    comparesRepos: true,
  );

  LineAgeReported? _latest;
  void Function()? _stopFollowing;

  @override
  Map<String, String>? domainByFile(LineAgeReport report) =>
      _latest?.domainByFile;

  @override
  String? extraCaption(LineAgeReport report) => _latest?.extraCaption;

  @override
  Future<LineAgeReport> analyzeOrCached({
    void Function(LineAgeProgress progress)? onProgress,
    void Function(LineAgeReport partial)? onPartialReport,
  }) {
    final measured = Completer<LineAgeReport>();
    late final StreamSubscription<Map<String, dynamic>> updates;
    void finish(void Function() complete) {
      if (measured.isCompleted) return;
      complete();
      unawaited(updates.cancel());
    }

    updates = server
        .watchJson('/repos/line-age', query: query)
        .listen(
          (json) {
            switch (LineAgeUpdate.fromJson(json)) {
              case LineAgeMeasuring(:final progress):
                onProgress?.call(progress);
              case final LineAgeReported reported:
                _latest = reported;
                if (reported.isFinal) {
                  finish(() => measured.complete(reported.report));
                } else {
                  onPartialReport?.call(reported.report);
                }
              case LineAgeFailed(:final message):
                finish(
                  () => measured.completeError(ServerRequestException(message)),
                );
            }
          },
          onError: (Object error, StackTrace stackTrace) =>
              finish(() => measured.completeError(error, stackTrace)),
          onDone: () => finish(
            () => measured.completeError(
              const ServerRequestException(
                'Lost the Mac before it finished measuring.',
              ),
            ),
          ),
        );
    _stopFollowing = () =>
        finish(() => measured.completeError(const LineAgeAnalysisCancelled()));
    return measured.future;
  }

  /// Stops waiting. The Mac measures on, for whoever asks next.
  @override
  void cancel() => _stopFollowing?.call();
}
