import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../deploy/deploy_history_screen.dart';
import '../deploy/deploy_queue_screen.dart';
import '../deploy/deploy_trigger.dart';
import '../projects/active_deploy_watch.dart';
import '../backups/backups_screen.dart';
import '../feedback/feedback_screen.dart';
import '../projects/projects_screen.dart';
import 'phone_session.dart';
import 'server_sign_in_screen.dart';

/// Loads saved server password and routes to sign-in or projects. Closes
/// [session] when it goes away.
class const PhoneHome({
  super.key,
  final PhoneSession? session,
  final FeedbackService? feedbackService,
}) extends StatefulWidget {
  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState() extends State<PhoneHome> {
  late final PhoneSession _session = widget.session ?? PhoneSession();
  late final FeedbackService _feedbackService =
      widget.feedbackService ??
      FeedbackService.fromEnv(app: AppIdentity.syncAppName);
  bool _loading = true;
  int _tabIndex = 0;
  int _failuresInLatestBatch = 0;
  int _openFeedback = 0;
  int _backupProblems = 0;

  /// Live deploy queue, shared by the Queue tab and its tab-bar count. Exists
  /// only while signed in.
  ActiveDeployWatch? _activeDeploy;

  @override
  void initState() {
    super.initState();
    unawaited(_restorePhoneSession());
  }

  @override
  void dispose() {
    unawaited(_activeDeploy?.dispose());
    _session.close();
    super.dispose();
  }

  Future<void> _restorePhoneSession() async {
    await _session.restore();
    if (!mounted) return;
    if (_session.isSignedIn) _startWatchingDeployQueue();
    setState(() => _loading = false);
  }

  void _startWatchingDeployQueue() {
    _activeDeploy = ActiveDeployWatch(
      trigger: _deployTrigger,
      onActiveDeployChanged: () {
        if (mounted) setState(() {});
      },
    )..start();
  }

  void _resetTabsAfterSignIn() {
    _startWatchingDeployQueue();
    setState(() => _tabIndex = 0);
  }

  void _resetTabsAfterSessionEnded() {
    unawaited(_activeDeploy?.dispose());
    _activeDeploy = null;
    if (!mounted) return;
    setState(() => _tabIndex = 0);
  }

  DeployTrigger get _deployTrigger =>
      _session.deployTrigger(onSessionEnded: _resetTabsAfterSessionEnded);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_session.isSignedIn) {
      return ServerSignInScreen(
        session: _session,
        onSignedIn: _resetTabsAfterSignIn,
      );
    }
    final trigger = _deployTrigger;
    return Scaffold(
      backgroundColor: EColors.background,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ProjectsScreen(
            trigger: trigger,
            localRunRegistry: _session.localRunRegistry,
          ),
          DeployQueueScreen(trigger: trigger, activeDeploy: _activeDeploy!),
          DeployHistoryScreen(
            trigger: trigger,
            onLatestBatchFailuresChanged: (failures) =>
                setState(() => _failuresInLatestBatch = failures),
          ),
          FeedbackScreen(
            service: _feedbackService,
            trigger: trigger,
            onOpenCountChanged: (openCount) =>
                setState(() => _openFeedback = openCount),
          ),
          BackupsScreen(
            trigger: trigger,
            onProblemCountChanged: (problems) =>
                setState(() => _backupProblems = problems),
          ),
        ],
      ),
      bottomNavigationBar: ETabBar(
        selectedIndex: _tabIndex,
        onSelected: (index) => setState(() => _tabIndex = index),
        tabs: [
          const ETab(icon: Icons.rocket_launch_rounded, label: 'Deploy'),
          ETab(
            icon: Icons.layers_rounded,
            label: 'Queue',
            badge: ETabBadge(
              count: _activeDeploy!.jobsInQueue,
              meaning: ETabBadgeMeaning.inProgress,
            ),
          ),
          ETab(
            icon: Icons.history_rounded,
            label: 'History',
            badge: ETabBadge(
              count: _failuresInLatestBatch,
              meaning: ETabBadgeMeaning.needsAttention,
            ),
          ),
          ETab(
            icon: Icons.inbox_rounded,
            label: 'Feedback',
            badge: ETabBadge(
              count: _openFeedback,
              meaning: ETabBadgeMeaning.inProgress,
            ),
          ),
          ETab(
            icon: Icons.storage_rounded,
            label: 'Backups',
            badge: ETabBadge(
              count: _backupProblems,
              meaning: ETabBadgeMeaning.needsAttention,
            ),
          ),
        ],
      ),
    );
  }
}
