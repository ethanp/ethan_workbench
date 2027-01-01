import 'dart:async';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../build/build_requester.dart';
import '../agents/agents_at_work.dart';
import '../agents/agents_screen.dart';
import '../app_identity.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import '../dashboard/dashboard_feed.dart';
import '../dashboard/dashboard_screen.dart';
import '../factory/factory_screen.dart';
import '../feedback/feedback_page_opener.dart';
import '../feedback/feedback_screen.dart';
import '../feedback/received_feedback_feed.dart';
import '../projects/projects_screen.dart';
import '../projects/checkout_source_repos.dart';
import '../run/local_run_registry.dart';
import '../sync/synced_deploy_ledger.dart';

import 'package:ethan_ui/ethan_ui.dart';

import '../tooling/installed_mac_app.dart';
import '../ui/workbench_domain_appearance.dart';
import '../ui/widgets/deploy_platform_controls.dart';
import '../ui/widgets/deploy_progress_checklist.dart';
import 'deploy_server.dart';
import 'server_config.dart';
import 'server_endpoint.dart';
import 'workbench_lan_session.dart';
import 'workbench_loopback.dart';

const _log = ELogger('MacosCompanion');

class const MacosCompanionScreen({
  required final FeedbackService feedbackService,
}) extends StatefulWidget {
  @override
  State<MacosCompanionScreen> createState() => _MacosCompanionScreenState();
}

class _MacosCompanionScreenState() extends State<MacosCompanionScreen> {
  DeployServer? _inProcessServer;
  SyncedDeployLedger? _syncedDeployLedger;
  WorkbenchLanSession? _daemonSession;
  String? _lanAddress;
  String? _statusMessage;
  DeployJob? _activeJob;
  StreamSubscription<DeployJob>? _jobSubscription;
  bool _busy = false;
  int _tabIndex = 0;
  ETabBadge? _agentsBadge;
  int _openFeedback = 0;
  final FeedbackPageOpener _feedbackPages = FeedbackPageOpener();
  int _backupProblems = 0;
  ETabBadge? _factoryBadge;

  /// Made on first build, once there is a server to ask.
  DashboardFeed? _dashboard;

  static const _feedbackTab = 2;

  late final _receivedFeedback = ReceivedFeedbackFeed(widget.feedbackService);

  late final _sourceRepos = CheckoutSourceRepos(
    flutterRoots: ServerConfig().flutterRoots,
    agentsAtWork: AgentsAtWork.onThisMac(),
  );

  bool get _usingDaemon => _daemonSession != null;

  bool get _isListening =>
      _usingDaemon || (_inProcessServer?.isRunning ?? false);

  DeployTrigger get _deployTrigger {
    final daemonSession = _daemonSession;
    if (daemonSession != null) {
      return daemonSession.deployTrigger(sourceRepos: _sourceRepos);
    }
    return _inProcessServer!.localDeployTrigger;
  }

  LocalRunRegistry get _localRunRegistry {
    return _daemonSession?.localRunRegistry ??
        _inProcessServer!.localRunRegistry;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_connectToDaemonOrStartInProcess());
  }

  @override
  void dispose() {
    unawaited(_jobSubscription?.cancel());
    _daemonSession?.close();
    unawaited(_inProcessServer?.dispose());
    unawaited(_syncedDeployLedger?.dispose());
    _receivedFeedback.dispose();
    _dashboard?.dispose();
    super.dispose();
  }

  Future<void> _connectToDaemonOrStartInProcess() async {
    final lanAddress = await firstLanIpv4Address();
    if (mounted) setState(() => _lanAddress = lanAddress);

    if (await WorkbenchLoopback.isHealthy) {
      _attachDaemonSession();
      return;
    }

    final inProcessServer = DeployServer();
    _inProcessServer = inProcessServer;
    await inProcessServer.restoreLocalRun();
    if (mounted) setState(() {});
    await _startInProcessServer(announce: false);
    await _attachSyncLedger();
    await inProcessServer.restoreDeploySession();
    if (mounted) {
      setState(() => _activeJob = inProcessServer.activeJob);
    }
  }

  void _attachDaemonSession() {
    final daemonSession = WorkbenchLanSession(
      deployServerClient: DeployServerClient(
        baseUrl: loopbackServerBaseUrl,
        requestedBy: BuildRequester.workbenchApp,
      )..setBearerToken(serverPassword),
    );
    _daemonSession = daemonSession;
    daemonSession.startListening();
    unawaited(_jobSubscription?.cancel());
    _jobSubscription = daemonSession.jobUpdates.listen((job) {
      if (!mounted) return;
      setState(() => _activeJob = job);
    });
    if (mounted) setState(() {});
    unawaited(_refreshActiveJobFromDaemon());
  }

  Future<void> _refreshActiveJobFromDaemon() async {
    try {
      final job = await _daemonSession?.fetchActiveJob();
      if (!mounted) return;
      setState(() => _activeJob = job);
    } catch (error, stackTrace) {
      _log.warn('Failed to load active job from daemon', error, stackTrace);
    }
  }

  Future<void> _attachSyncLedger() async {
    final inProcessServer = _inProcessServer;
    if (inProcessServer == null) return;
    _syncedDeployLedger = await SyncedDeployLedger.attachTo(inProcessServer);
  }

  void _showServerMessage(String message) {
    if (!mounted) return;
    context.textSnackBar(message);
  }

  Future<void> _startInProcessServer({bool announce = true}) async {
    final inProcessServer = _inProcessServer;
    if (_busy || inProcessServer == null || inProcessServer.isRunning) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await inProcessServer.start(takeOverOccupiedPort: true);
      await _jobSubscription?.cancel();
      _jobSubscription = inProcessServer.jobUpdates.listen((job) {
        if (!mounted) return;
        setState(() => _activeJob = job);
      });
      if (!mounted) return;
      setState(() {
        _activeJob = inProcessServer.activeJob;
        _statusMessage = null;
      });
      if (announce) {
        _showServerMessage(
          'Server listening on port '
          '${inProcessServer.boundPort ?? ServerConfig.defaultPort}',
        );
      }
    } catch (error, stackTrace) {
      final message = 'Failed to start: $error';
      _log.error(message, error, stackTrace);
      if (mounted) setState(() => _statusMessage = message);
      _showServerMessage(message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopInProcessServer() async {
    final inProcessServer = _inProcessServer;
    if (_busy || inProcessServer == null) return;
    setState(() => _busy = true);
    try {
      await _jobSubscription?.cancel();
      _jobSubscription = null;
      await inProcessServer.stop();
      if (!mounted) return;
      setState(() => _statusMessage = 'Server stopped');
      _showServerMessage('Server stopped');
    } catch (error, stackTrace) {
      final message = 'Failed to stop: $error';
      _log.error(message, error, stackTrace);
      if (mounted) setState(() => _statusMessage = message);
      _showServerMessage(message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_daemonSession == null && _inProcessServer == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      backgroundColor: EColors.background,
      body: IndexedStack(
        index: _tabIndex,
        // IndexedStack leaves hidden tabs animating, and every one of those
        // frames redraws the whole window.
        children: [
          for (final (int tabIndex, Widget tab) in <Widget>[
            ProjectsScreen(
              trigger: _deployTrigger,
              localRunRegistry: _localRunRegistry,
              onBackupProblemCountChanged: (problems) =>
                  setState(() => _backupProblems = problems),
              staysOnListWhenStarted: true,
            ),
            AgentsScreen(
              trigger: _deployTrigger,
              feedbackService: widget.feedbackService,
              onTabBadgeChanged: (badge) =>
                  setState(() => _agentsBadge = badge),
              onFeedbackSelected: () =>
                  setState(() => _tabIndex = _feedbackTab),
            ),
            FeedbackScreen(
              pageOpener: _feedbackPages,
              feed: _receivedFeedback,
              trigger: _deployTrigger,
              onReopenSelected: InstalledMacApp.running?.reopen,
              onOpenCountChanged: (openCount) =>
                  setState(() => _openFeedback = openCount),
            ),
            FactoryScreen(
              onFeedbackSelected: _feedbackPages.openPage,
              trigger: _deployTrigger,
              feed: _receivedFeedback,
              onTabBadgeChanged: (badge) =>
                  setState(() => _factoryBadge = badge),
            ),
            DashboardScreen(
              dashboard: _dashboard ??= DashboardFeed(
                trigger: _deployTrigger,
                homeServer: widget.feedbackService,
              )..addListener(() => setState(() {})),
              trigger: _deployTrigger,
              feedback: _receivedFeedback,
              onFeedbackSelected: _feedbackPages.openPage,
            ),
            _serverTab(),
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
                count: _dashboard!.redAlertCount,
                meaning: ETabBadgeMeaning.needsAttention,
              ),
            ),
            const ESegment(icon: Icons.dns_rounded, label: 'Server'),
          ],
        ),
      ),
    );
  }

  Widget _serverTab() {
    return EScaffoldShell(
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Server',
        subtitle: _usingDaemon
            ? 'Workbench daemon on loopback'
            : 'iOS client endpoint',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          _serverPanel(),
          const SizedBox(height: 14),
          _endpointPanel(),
          const SizedBox(height: 14),
          _jobPanel(),
          const SizedBox(height: 14),
          const SizedBox(height: 280, child: EAppLogViewer(maxBodyHeight: 220)),
        ],
      ),
    );
  }

  Widget _serverPanel() {
    return EPanel(
      title: 'Server',
      subtitle: _usingDaemon
          ? 'Using workbench daemon'
          : (_inProcessServer?.isRunning ?? false)
          ? 'Ready for the iOS client'
          : 'Server offline',
      status: _isListening
          ? const EStatusDot(label: 'Listening', tone: EStatusTone.success)
          : const EStatusDot(label: 'Stopped', tone: EStatusTone.muted),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _usingDaemon
                ? loopbackServerBaseUrl
                : 'Port ${_inProcessServer?.boundPort ?? ServerConfig.defaultPort}',
            style: EText.mono,
          ),
          const SizedBox(height: 14),
          if (_usingDaemon)
            Text(
              'Stop or start the daemon with scripts/workbench daemon.',
              style: EText.body.medium,
            )
          else
            Row(
              children: [
                if (_inProcessServer?.isRunning ?? false)
                  const OutlinedButton(onPressed: null, child: Text('Start'))
                else
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_startInProcessServer()),
                    child: Text(_busy ? 'Starting…' : 'Start'),
                  ),
                const SizedBox(width: 10),
                if (_inProcessServer?.isRunning ?? false)
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_stopInProcessServer()),
                    child: const Text('Stop'),
                  )
                else
                  const OutlinedButton(onPressed: null, child: Text('Stop')),
              ],
            ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            SelectableText(_statusMessage!, style: EText.caption),
          ],
        ],
      ),
    );
  }

  Widget _endpointPanel() {
    final passwordConfigured = serverPassword.isNotEmpty;
    return EPanel(
      title: 'Endpoint',
      subtitle: 'iOS client target from .env',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(serverBaseUrl, style: EText.monoEmphasis),
          if (_lanAddress != null) ...[
            const SizedBox(height: 10),
            Text(
              'LAN IP $_lanAddress · fallback if .local fails',
              style: EText.caption,
            ),
          ],
          const SizedBox(height: 10),
          Text(
            passwordConfigured
                ? 'Auth: SERVER_PASSWORD from .env (shared with the iOS client).'
                : 'SERVER_PASSWORD is empty — set it in .env or the iOS client '
                      'cannot sign in.',
            style: EText.body.medium.copyWith(
              color: passwordConfigured ? null : EColors.warning,
            ),
          ),
          if (!_usingDaemon) ...[
            const SizedBox(height: 10),
            Text(
              'Keep this window open while deploying from the phone, '
              'or run scripts/workbench daemon start.',
              style: EText.body.medium,
            ),
          ],
        ],
      ),
    );
  }

  Widget _jobPanel() {
    final job = _activeJob;
    return EPanel(
      title: 'Active job',
      subtitle: job == null ? 'Waiting for a deploy' : job.projectName,
      status: job == null
          ? null
          : EStatusDot(
              label: job.status.pillLabel,
              tone: job.status.statusTone,
            ),
      child: job == null
          ? Text(
              'Deploys from this Mac, the CLI, or the iOS client show here.',
              style: EText.body.medium,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    DeployPlatformBadge(platform: job.platform),
                    const SizedBox(width: 10),
                    Text(
                      job.force ? 'Force rebuild' : 'Incremental deploy',
                      style: EText.caption,
                    ),
                  ],
                ),
                if (job.checklist.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DeployProgressChecklist(items: job.checklist),
                ],
                const SizedBox(height: 12),
                LogConsole(log: job.log, maxHeight: 260),
              ],
            ),
    );
  }
}
