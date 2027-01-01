import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../agents/agents_screen.dart';
import '../dashboard/dashboard_feed.dart';
import '../dashboard/dashboard_screen.dart';
import '../deploy/deploy_trigger.dart';
import '../factory/factory_screen.dart';
import '../feedback/feedback_page_opener.dart';
import '../feedback/feedback_screen.dart';
import '../feedback/received_feedback_feed.dart';
import '../projects/projects_screen.dart';
import '../run/local_run_registry.dart';

/// The Mac window's tabs, once it has something to deploy with.
class const MacHomeTabs({
  super.key,
  required final FeedbackService feedbackService,
  required final DeployTrigger trigger,
  required final LocalRunRegistry localRunRegistry,
  required final Widget serverTab,
  final Future<void> Function()? onReopenSelected,
}) extends StatefulWidget {
  @override
  State<MacHomeTabs> createState() => _MacHomeTabsState();
}

class _MacHomeTabsState() extends State<MacHomeTabs> {
  static const _feedbackTab = 2;

  late final _receivedFeedback = ReceivedFeedbackFeed(widget.feedbackService);
  final FeedbackPageOpener _feedbackPages = FeedbackPageOpener();
  int _tabIndex = 0;
  ETabBadge? _agentsBadge;
  int _openFeedback = 0;
  int _backupProblems = 0;
  ETabBadge? _factoryBadge;

  late final DashboardFeed _dashboard = DashboardFeed(
    trigger: widget.trigger,
    homeServer: widget.feedbackService,
  )..addListener(() => setState(() {}));

  @override
  void dispose() {
    _receivedFeedback.dispose();
    _dashboard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EColors.background,
      body: IndexedStack(
        index: _tabIndex,
        // IndexedStack leaves hidden tabs animating, and every one of those
        // frames redraws the whole window.
        children: [
          for (final (int tabIndex, Widget tab) in <Widget>[
            ProjectsScreen(
              trigger: widget.trigger,
              localRunRegistry: widget.localRunRegistry,
              onBackupProblemCountChanged: (problems) =>
                  setState(() => _backupProblems = problems),
              staysOnListWhenStarted: true,
            ),
            AgentsScreen(
              trigger: widget.trigger,
              feedbackService: widget.feedbackService,
              onTabBadgeChanged: (badge) =>
                  setState(() => _agentsBadge = badge),
              onFeedbackSelected: () =>
                  setState(() => _tabIndex = _feedbackTab),
            ),
            FeedbackScreen(
              pageOpener: _feedbackPages,
              feed: _receivedFeedback,
              trigger: widget.trigger,
              onReopenSelected: widget.onReopenSelected,
              onOpenCountChanged: (openCount) =>
                  setState(() => _openFeedback = openCount),
            ),
            FactoryScreen(
              onFeedbackSelected: _feedbackPages.openPage,
              trigger: widget.trigger,
              feed: _receivedFeedback,
              onTabBadgeChanged: (badge) =>
                  setState(() => _factoryBadge = badge),
            ),
            DashboardScreen(
              dashboard: _dashboard,
              trigger: widget.trigger,
              feedback: _receivedFeedback,
              onFeedbackSelected: _feedbackPages.openPage,
            ),
            widget.serverTab,
          ].indexed)
            TickerMode(enabled: tabIndex == _tabIndex, child: tab),
        ],
      ),
      bottomNavigationBar: EFrostedBottomBar(
        child: ESegmentedControl(
          selectedIndex: _tabIndex,
          onSelected: (index) => setState(() => _tabIndex = index),
          segments: [
            ESegment(
              icon: Icons.bolt_rounded,
              label: 'Actions',
              badge: ETabBadge(
                count: _backupProblems,
                meaning: ETabBadgeMeaning.needsAttention,
              ),
            ),
            ESegment(
              icon: Icons.smart_toy_rounded,
              label: 'Agents',
              badge: _agentsBadge,
            ),
            ESegment(
              icon: Icons.inbox_rounded,
              label: 'Feedback',
              badge: ETabBadge(
                count: _openFeedback,
                meaning: ETabBadgeMeaning.inProgress,
              ),
            ),
            ESegment(
              icon: Icons.factory_rounded,
              label: 'Factory',
              badge: _factoryBadge,
            ),
            ESegment(
              icon: Icons.monitor_heart_rounded,
              label: 'Dashboard',
              badge: ETabBadge(
                count: _dashboard.redAlertCount,
                meaning: ETabBadgeMeaning.needsAttention,
              ),
            ),
            const ESegment(icon: Icons.dns_rounded, label: 'Server'),
          ],
        ),
      ),
    );
  }
}
