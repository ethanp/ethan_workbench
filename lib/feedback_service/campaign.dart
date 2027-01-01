// A campaign as the feedback service serves it, read by the apps and the
// feedback MCP server. Plain Dart: the daemon and the factory import it too.

/// What a campaign's feedback item is for. Only a [change] changes code.
enum CampaignStep({
  /// The most tokens its session may use, what it rereads from cache included.
  /// Past it the session is stopped and the campaign pauses.
  required final int tokenCap,
}) {
  investigate(tokenCap: 8000000),
  change(tokenCap: 30000000),
  evaluate(tokenCap: 8000000);

  /// The step [stored] names; investigations were filed before steps had names.
  static CampaignStep? of({String? campaignId, Object? stored}) =>
      campaignId == null ? null : values.asNameMap()[stored] ?? investigate;
}

enum CampaignLevel {
  /// Investigates and lists opportunities; changes nothing.
  observe,

  /// Also files what it found as changes, which ship, and evaluates each.
  improve,

  /// Improves over several rounds, each investigated afresh, until it ends for
  /// one of the reasons in [CampaignEnding].
  campaign;

  /// Whether it files and ships changes by itself.
  bool get isShipping => this != observe;

  String get said => '${name[0].toUpperCase()}${name.substring(1)}';
}

/// What of the user's a change needs before it ships: the first row of the
/// design's "What ships without you" needs [nothing].
enum OpportunityApproval { nothing, design, question }

/// Why a [CampaignLevel.campaign] is over.
enum CampaignEnding({required final String said}) {
  met(said: 'Met'),
  notWorthMore(said: 'Not worth more'),
  limitReached(said: 'Limit reached'),

  /// Two rounds in a row improved nothing, measured or judged.
  notWorking(said: 'Not working'),
}

/// How far a [CampaignLevel.campaign] may go. Only the user changes it.
class const CampaignLimits({
  final int rounds = 3,

  /// Of its sessions' work, waiting left out.
  final int hours = 8,
}) {
  factory fromJson(Map<String, dynamic>? json) => json == null
      ? const CampaignLimits()
      : CampaignLimits(
          rounds: json['rounds'] as int,
          hours: json['hours'] as int,
        );

  Duration get time => Duration(hours: hours);

  Map<String, dynamic> toJson() => {'rounds': rounds, 'hours': hours};
}

/// What a line of a campaign's account says.
enum AccountLineKind({required final String said}) {
  met(said: 'Met'),

  /// Compared by journey runs; what no run shows is [judged].
  measured(said: 'Measured'),
  judged(said: 'Judged'),
  didNotWork(said: 'Did not work'),
  resources(said: 'Resources'),
  guide(said: 'Guide'),
  leftOut(said: 'Left out'),
  dismissed(said: 'Dismissed'),
  waitsForUser(said: 'Waits for you'),
  notStarted(said: 'Not started'),
}

/// One line of a campaign's account.
class const AccountLine({
  required final AccountLineKind kind,
  required final String text,

  /// The opportunity that holds its evidence; null where none does.
  final String? opportunityId,

  /// Not there when the campaign was last opened.
  final bool isNew = false,
}) {
  factory fromJson(Map<String, dynamic> json) => AccountLine(
    kind: AccountLineKind.values.byName(json['kind'] as String),
    text: json['text'] as String,
    opportunityId: json['opportunityId'] as String?,
    isNew: json['isNew'] == true,
  );
}

/// One journey run, as the run itself recorded it.
class const JourneyRun({
  required final String journey,
  required final String size,
  required final DateTime at,
  required final int actions,
  required final int screens,
  required final int personSeconds,
  required final bool isRight,
}) {
  factory fromJson(Map<String, dynamic> json) => JourneyRun(
    journey: json['journey'] as String,
    size: json['size'] as String,
    at: DateTime.parse(json['at'] as String).toLocal(),
    actions: json['actions'] as int,
    screens: json['screens'] as int,
    personSeconds: json['estimatedPersonSeconds'] as int,
    isRight: json['right'] == true,
  );

  /// What the service keeps of a run's record.
  static const keptFields = [
    'journey',
    'size',
    'at',
    'build',
    'how',
    'actions',
    'screens',
    'estimatedPersonSeconds',
    'right',
  ];

  String get caption =>
      '${journey.replaceAll('_', ' ')}, $size: $actions ${actions == 1 ? 'action' : 'actions'}, '
      '$screens ${screens == 1 ? 'screen' : 'screens'}, about $personSeconds s, ${isRight ? 'right' : 'wrong'}';
}

/// `viant` or `tagger` as a folder, in a project id such as
/// `viant/apps/viant_ios`, or with a part's name after it, as in `viant_core`.
final _privateApp = RegExp(
  r'(^|/)(viant|tagger)(?![a-z0-9])',
  caseSensitive: false,
);

/// Whether [app] is one of the user's private apps, which no campaign may be
/// about: no idle cycle and none the user starts, at any level. Feedback the
/// user sends about them is worked on as any other.
bool neverImprovesItself(String app) => _privateApp.hasMatch(app.trim());

/// The apps a campaign the user starts above [CampaignLevel.observe] may change:
/// only these have journeys, so only their changes can be measured and their
/// screens compared. An idle cycle may change any app but those that
/// [neverImprovesItself] names, as the user approves each of its changes.
bool canImprove({required String app, required bool isFactory}) =>
    isFactory || app.toLowerCase() == 'workbench';

/// The repo a campaign's changes may touch, by its path under the code root. An
/// idle cycle changes only the app it is about.
String campaignScopeRepo({
  required String app,
  required bool isFactory,
  required bool isIdleCycle,
}) => isIdleCycle && !isFactory ? 'Flutter/$app' : 'Flutter/workbench';

enum CampaignState { running, paused, stopped, done }

enum OpportunityKind { designQuestion, fix, notWorthDoing }

enum OpportunityLevel { low, medium, high }

class const Opportunity({
  required final String id,
  required final OpportunityKind kind,
  required final String title,

  /// What is wrong, or for [OpportunityKind.notWorthDoing] why it is left.
  required final String problem,

  /// The task it makes easier; empty only for what is not worth doing.
  final String task = '',
  final String effortNow = '',
  final String effortAfter = '',
  final String benefit = '',
  final OpportunityLevel? cost,
  final OpportunityLevel? confidence,

  /// What in the guide's **What this app is for** a design question serves.
  final String serves = '',
  final String strains = '',
  final List<String> evidence = const [],

  /// The journeys run to find it.
  final List<JourneyRun> runs = const [],
  final DateTime? dismissedAt,

  /// Why the user dismissed it, when they said.
  final String dismissedReason = '',

  final OpportunityApproval approval = OpportunityApproval.nothing,

  /// Why [approval] is needed.
  final String approvalReason = '',

  /// The feedback it was filed as, by the user or by the campaign.
  final String? filedItemId,

  /// Where its change stands, when the campaign filed it; else null.
  final OpportunityProgress? progress,

  /// What the evaluation found, once it has.
  final OpportunityOutcome? outcome,

  /// The feedback that reverts it, once the user asked for that.
  final String? revertItemId,
}) {
  factory fromJson(Map<String, dynamic> json) => Opportunity(
    id: json['id'] as String,
    kind: OpportunityKind.values.byName(json['kind'] as String),
    title: json['title'] as String,
    problem: json['problem'] as String,
    task: json['task'] as String? ?? '',
    effortNow: json['effortNow'] as String? ?? '',
    effortAfter: json['effortAfter'] as String? ?? '',
    benefit: json['benefit'] as String? ?? '',
    cost: OpportunityLevel.values.asNameMap()[json['cost']],
    confidence: OpportunityLevel.values.asNameMap()[json['confidence']],
    serves: json['serves'] as String? ?? '',
    strains: json['strains'] as String? ?? '',
    evidence: (json['evidence'] as List<dynamic>? ?? const []).cast<String>(),
    runs: [
      for (final run in json['runs'] as List<dynamic>? ?? const [])
        JourneyRun.fromJson(run as Map<String, dynamic>),
    ],
    dismissedAt: DateTime.tryParse(json['dismissedAt'] as String? ?? '')
        ?.toLocal(),
    approval:
        OpportunityApproval.values.asNameMap()[json['approval']] ??
        OpportunityApproval.nothing,
    approvalReason: json['approvalReason'] as String? ?? '',
    dismissedReason: json['dismissedReason'] as String? ?? '',
    filedItemId: json['filedItemId'] as String?,
    progress: OpportunityProgress.values.asNameMap()[json['progress']],
    outcome: switch (json['outcome']) {
      final Map<String, dynamic> outcome => OpportunityOutcome.fromJson(
        outcome,
      ),
      _ => null,
    },
    revertItemId: json['revertItemId'] as String?,
  );

  /// Whether the user can still ask for its commits to be undone.
  bool get isRevertible =>
      revertItemId == null &&
      (progress == OpportunityProgress.evaluating ||
          progress == OpportunityProgress.worked ||
          progress == OpportunityProgress.didNotWork);

  bool get isDismissible =>
      dismissedAt == null &&
      (filedItemId == null || progress == OpportunityProgress.building);
}

enum OpportunityProgress({required final String said}) {
  building(said: 'Under way'),
  evaluating(said: 'Shipped, evaluating'),
  worked(said: 'Shipped, and it worked'),
  didNotWork(said: 'Did not work'),
  dropped(said: 'Dropped'),
}

class const OpportunityOutcome({
  required final bool worked,
  required final String why,

  /// The measured or judged state before and after the change, in words.
  final String before = '',
  final String after = '',

  /// The journeys run to check it.
  final List<JourneyRun> runs = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => OpportunityOutcome(
    worked: json['worked'] == true,
    why: json['why'] as String,
    before: json['before'] as String? ?? '',
    after: json['after'] as String? ?? '',
    runs: [
      for (final run in json['runs'] as List<dynamic>? ?? const [])
        JourneyRun.fromJson(run as Map<String, dynamic>),
    ],
  );
}

class const Campaign({
  required final String id,
  required final String objective,

  /// The app it is about, by the name feedback has; [isFactory] for the
  /// factory itself, whose code is Workbench's.
  required final String app,
  required final bool isFactory,
  required final DateTime createdAt,

  final CampaignLevel level = CampaignLevel.observe,

  /// Whether the factory commissioned it while idle. It makes at most one
  /// change, which asks the user before it ships.
  final bool isIdleCycle = false,

  /// Whether it is paused only until the Mac is free again.
  final bool isHeldForMac = false,

  /// The feedback item that investigates it.
  required final String itemId,
  required final CampaignState state,

  /// The step a session is at work on now.
  required final CampaignStep? workingStep,
  required final int tokens,

  /// How many rounds of investigation it has had, the one under way included.
  required final int rounds,

  /// Why it is paused, or why no session has started on it; else null.
  required final String? holdReason,

  /// The design questions first, then fixes as ranked, then what is not worth
  /// doing.
  required final List<Opportunity> opportunities,

  /// What the latest round learned beyond its opportunities.
  required final String learned,

  /// Of [CampaignLevel.campaign] alone; null while it goes on.
  final CampaignEnding? ending,
  final CampaignLimits limits = const CampaignLimits(),
  final Duration timeWorked = Duration.zero,

  /// How many of its changes have shipped.
  final int shippedCount = 0,

  /// Whether nothing of it goes on until the user answers or decides.
  final bool isWaitingForUser = false,

  /// What the user told it, oldest first.
  final List<String> notes = const [],

  /// Of [CampaignLevel.campaign] alone.
  final List<AccountLine> account = const [],
}) {
  factory fromJson(Map<String, dynamic> json) => Campaign(
    id: json['id'] as String,
    objective: json['objective'] as String,
    app: json['app'] as String,
    isFactory: json['isFactory'] == true,
    createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
    level:
        CampaignLevel.values.asNameMap()[json['level']] ??
        CampaignLevel.observe,
    isIdleCycle: json['isIdleCycle'] == true,
    isHeldForMac: json['isHeldForMac'] == true,
    itemId: json['itemId'] as String,
    state: CampaignState.values.byName(json['state'] as String),
    workingStep: CampaignStep.values.asNameMap()[json['workingStep']],
    tokens: json['tokens'] as int? ?? 0,
    rounds: json['rounds'] as int? ?? 1,
    holdReason: json['holdReason'] as String?,
    opportunities: [
      for (final opportunity
          in json['opportunities'] as List<dynamic>? ?? const [])
        Opportunity.fromJson(opportunity as Map<String, dynamic>),
    ],
    learned: json['learned'] as String? ?? '',
    ending: CampaignEnding.values.asNameMap()[json['ending']],
    limits: CampaignLimits.fromJson(json['limits'] as Map<String, dynamic>?),
    timeWorked: Duration(minutes: json['minutesWorked'] as int? ?? 0),
    shippedCount: json['shippedCount'] as int? ?? 0,
    isWaitingForUser: json['isWaitingForUser'] == true,
    notes: [
      for (final note in json['notes'] as List<dynamic>? ?? const [])
        (note as Map<String, dynamic>)['text'] as String,
    ],
    account: [
      for (final line in json['account'] as List<dynamic>? ?? const [])
        AccountLine.fromJson(line as Map<String, dynamic>),
    ],
  );

  String get appCaption => isFactory ? 'the factory' : app;

  /// Where it stands, in the few words its row has.
  String get standing => switch (state) {
    CampaignState.running when workingStep != null => switch (workingStep!) {
      CampaignStep.investigate => 'investigating',
      CampaignStep.change => 'building',
      CampaignStep.evaluate => 'evaluating',
    },
    CampaignState.running when isWaitingForUser => 'waiting for you',
    CampaignState.running when holdReason != null => 'waiting for room',
    CampaignState.running => 'queued',
    CampaignState.paused => isHeldForMac ? 'held' : 'paused',
    CampaignState.stopped => 'stopped',
    CampaignState.done when ending != null => ending!.said.toLowerCase(),
    CampaignState.done when opportunities.isEmpty => 'nothing found',
    CampaignState.done when didNotWorkCount > 0 =>
      '$didNotWorkCount did not work',
    CampaignState.done when openOpportunities.isEmpty => 'all decided',
    CampaignState.done => '${openOpportunities.length} to decide',
  };

  int get didNotWorkCount => opportunities
      .where((each) => each.progress == OpportunityProgress.didNotWork)
      .length;

  /// Those still to be decided on.
  List<Opportunity> get openOpportunities => [
    for (final opportunity in opportunities)
      if (opportunity.kind != OpportunityKind.notWorthDoing &&
          opportunity.dismissedAt == null &&
          opportunity.filedItemId == null)
        opportunity,
  ];
}
