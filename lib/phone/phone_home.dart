import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/agents_screen.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../backups/backups_screen.dart';
import '../factory/factory_screen.dart';
import '../feedback/feedback_screen.dart';
import '../projects/projects_screen.dart';
import 'phone_session.dart';
import 'server_sign_in_screen.dart';

/// Loads saved server password and routes to sign-in or projects. Closes
/// [session] when it goes away.
class const PhoneHome({
  super.key,
  final PhoneSession? session,
  required final FeedbackService feedbackService,
}) extends StatefulWidget {
  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState() extends State<PhoneHome> {
  static const _feedbackTab = 3;

  late final PhoneSession _session = widget.session ?? PhoneSession();
  bool _loading = true;
  int _tabIndex = 0;
  ETabBadge? _deploysBadge;
  ETabBadge? _agentsBadge;
  int _openFeedback = 0;
  int _backupProblems = 0;
  int _factoryWarnings = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_restorePhoneSession());
  }

  @override
  void dispose() {
    _session.close();
    super.dispose();
  }

  Future<void> _restorePhoneSession() async {
    await _session.restore();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  void _resetTabsAfterSignIn() {
    setState(() => _tabIndex = 0);
  }

  void _resetTabsAfterSessionEnded() {
    if (!mounted) return;
    setState(() {
      _tabIndex = 0;
      _deploysBadge = null;
      _agentsBadge = null;
    });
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
          AgentsScreen(
            trigger: trigger,
            feedbackService: widget.feedbackService,
            onTabBadgeChanged: (badge) => setState(() => _agentsBadge = badge),
            onFeedbackSelected: () => setState(() => _tabIndex = _feedbackTab),
          ),
          DeploysScreen(
            trigger: trigger,
            onTabBadgeChanged: (badge) => setState(() => _deploysBadge = badge),
          ),
          FeedbackScreen(
            service: widget.feedbackService,
            trigger: trigger,
            onOpenCountChanged: (openCount) =>
                setState(() => _openFeedback = openCount),
          ),
          BackupsScreen(
            trigger: trigger,
            onProblemCountChanged: (problems) =>
                setState(() => _backupProblems = problems),
          ),
          FactoryScreen(
            trigger: trigger,
            onWarningCountChanged: (warnings) =>
                setState(() => _factoryWarnings = warnings),
          ),
        ],
      ),
      bottomNavigationBar: ETabBar(
        selectedIndex: _tabIndex,
        onSelected: (index) => setState(() => _tabIndex = index),
        tabs: [
          const ETab(icon: Icons.bolt_rounded, label: 'Actions'),
          ETab(
            icon: Icons.smart_toy_rounded,
            label: 'Agents',
            badge: _agentsBadge,
          ),
          ETab(
            icon: Icons.rocket_launch_rounded,
            label: 'Deploys',
            badge: _deploysBadge,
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
          ETab(
            icon: Icons.factory_rounded,
            label: 'Factory',
            badge: ETabBadge(
              count: _factoryWarnings,
              meaning: ETabBadgeMeaning.needsAttention,
            ),
          ),
        ],
      ),
    );
  }
}
