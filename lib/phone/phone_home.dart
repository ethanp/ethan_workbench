import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/agents_screen.dart';
import '../deploy/deploy_trigger.dart';
import '../dashboard/dashboard_feed.dart';
import '../dashboard/dashboard_screen.dart';
import '../factory/factory_screen.dart';
import '../feedback/feedback_page_opener.dart';
import '../feedback/feedback_screen.dart';
import '../feedback/received_feedback_feed.dart';
import '../projects/projects_screen.dart';
import 'phone_notifications.dart';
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
  static const _feedbackTab = 2;
  static const _dashboardTab = 4;

  final PhoneNotifications _notifications = PhoneNotifications();

  late final _receivedFeedback = ReceivedFeedbackFeed(widget.feedbackService);

  late final PhoneSession _session = widget.session ?? PhoneSession();
  bool _loading = true;
  int _tabIndex = 0;
  ETabBadge? _agentsBadge;
  int _openFeedback = 0;
  final FeedbackPageOpener _feedbackPages = FeedbackPageOpener();
  int _backupProblems = 0;
  ETabBadge? _factoryBadge;

  /// Made on first build, once there is a server to ask.
  DashboardFeed? _dashboard;

  @override
  void initState() {
    super.initState();
    unawaited(_restorePhoneSession());
    unawaited(_notifications.listen(_showDashboard));
  }

  void _showDashboard() {
    if (!mounted) return;
    setState(() => _tabIndex = _dashboardTab);
    unawaited(_dashboard?.load());
  }

  DashboardFeed _newDashboardFeed(DeployTrigger trigger) {
    final dashboard = DashboardFeed(
      trigger: trigger,
      homeServer: widget.feedbackService,
    )..addListener(() => setState(() {}));
    unawaited(_registerForAlerts(dashboard));
    return dashboard;
  }

  Future<void> _registerForAlerts(DashboardFeed dashboard) async {
    final String? deviceToken = await _notifications.register();
    if (deviceToken == null || !mounted) return;
    await dashboard.registerPhone(deviceToken);
  }

  @override
  void dispose() {
    _session.close();
    _receivedFeedback.dispose();
    _dashboard?.dispose();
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
      _factoryBadge = null;
      _agentsBadge = null;
      _dashboard?.dispose();
      _dashboard = null;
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
        // IndexedStack leaves hidden tabs animating, and every one of those
        // frames redraws the whole window.
        children: [
          for (final (int tabIndex, Widget tab) in <Widget>[
            ProjectsScreen(
              trigger: trigger,
              localRunRegistry: _session.localRunRegistry,
              onBackupProblemCountChanged: (problems) =>
                  setState(() => _backupProblems = problems),
            ),
            AgentsScreen(
              trigger: trigger,
              feedbackService: widget.feedbackService,
              onTabBadgeChanged: (badge) =>
                  setState(() => _agentsBadge = badge),
              onFeedbackSelected: () =>
                  setState(() => _tabIndex = _feedbackTab),
            ),
            FeedbackScreen(
              pageOpener: _feedbackPages,
              feed: _receivedFeedback,
              trigger: trigger,
              onOpenCountChanged: (openCount) =>
                  setState(() => _openFeedback = openCount),
            ),
            FactoryScreen(
              onFeedbackSelected: _feedbackPages.openPage,
              trigger: trigger,
              feed: _receivedFeedback,
              onTabBadgeChanged: (badge) =>
                  setState(() => _factoryBadge = badge),
            ),
            DashboardScreen(
              dashboard: _dashboard ??= _newDashboardFeed(trigger),
              trigger: trigger,
              feedback: _receivedFeedback,
              onFeedbackSelected: _feedbackPages.openPage,
            ),
          ].indexed)
            TickerMode(enabled: tabIndex == _tabIndex, child: tab),
        ],
      ),
      bottomNavigationBar: ETabBar(
        selectedIndex: _tabIndex,
        onSelected: (index) => setState(() => _tabIndex = index),
        tabs: [
          ETab(
            icon: Icons.bolt_rounded,
            label: 'Actions',
            badge: ETabBadge(
              count: _backupProblems,
              meaning: ETabBadgeMeaning.needsAttention,
            ),
          ),
          ETab(
            icon: Icons.smart_toy_rounded,
            label: 'Agents',
            badge: _agentsBadge,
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
            icon: Icons.factory_rounded,
            label: 'Factory',
            badge: _factoryBadge,
          ),
          ETab(
            icon: Icons.monitor_heart_rounded,
            label: 'Dashboard',
            badge: ETabBadge(
              count: _dashboard!.redAlertCount,
              meaning: ETabBadgeMeaning.needsAttention,
            ),
          ),
        ],
      ),
    );
  }
}
