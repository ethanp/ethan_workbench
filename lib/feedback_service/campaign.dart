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
  improve;

  String get said => '${name[0].toUpperCase()}${name.substring(1)}';
}

/// What of the user's a change needs before it ships: the first row of the
/// design's "What ships without you" needs [nothing].
enum OpportunityApproval { nothing, design, question }

/// The apps [CampaignLevel.improve] may change: only these have journeys, so
/// only their changes can be measured and their screens compared.
bool canImprove({required String app, required bool isFactory}) =>
    isFactory || app.toLowerCase() == 'workbench';

/// The repos a campaign's change may touch, by their paths under the code root.
const campaignScopeRepos = ['Flutter/workbench'];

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
}) {
  factory fromJson(Map<String, dynamic> json) => OpportunityOutcome(
    worked: json['worked'] == true,
    why: json['why'] as String,
    before: json['before'] as String? ?? '',
    after: json['after'] as String? ?? '',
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
  );

  String get appCaption => isFactory ? 'the factory' : app;

  /// Where it stands, in the few words its row has.
  String get standing => switch (state) {
    CampaignState.running when workingStep != null => switch (workingStep!) {
      CampaignStep.investigate => 'investigating',
      CampaignStep.change => 'building',
      CampaignStep.evaluate => 'evaluating',
    },
    CampaignState.running when holdReason != null => 'waiting for room',
    CampaignState.running => 'queued',
    CampaignState.paused => 'paused',
    CampaignState.stopped => 'stopped',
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
