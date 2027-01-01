// A campaign as the feedback service serves it, read by the apps and the
// feedback MCP server. Plain Dart: the daemon and the factory import it too.

/// The most tokens one investigation session may use, what it rereads from
/// cache included. Past it the session is stopped and the campaign pauses.
const campaignStepTokenCap = 8000000;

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

  /// The feedback the user filed it as.
  final String? filedItemId,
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
    filedItemId: json['filedItemId'] as String?,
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

  /// The feedback item that investigates it.
  required final String itemId,
  required final CampaignState state,

  /// Whether its session is at work now.
  required final bool isInvestigating,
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
    itemId: json['itemId'] as String,
    state: CampaignState.values.byName(json['state'] as String),
    isInvestigating: json['isInvestigating'] == true,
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
    CampaignState.running when isInvestigating => 'investigating',
    CampaignState.running when holdReason != null => 'waiting for room',
    CampaignState.running => 'queued',
    CampaignState.paused => 'paused',
    CampaignState.stopped => 'stopped',
    CampaignState.done when opportunities.isEmpty => 'nothing found',
    CampaignState.done when openOpportunities.isEmpty => 'all decided',
    CampaignState.done => '${openOpportunities.length} to decide',
  };

  /// Those still to be decided on.
  List<Opportunity> get openOpportunities => [
    for (final opportunity in opportunities)
      if (opportunity.kind != OpportunityKind.notWorthDoing &&
          opportunity.dismissedAt == null &&
          opportunity.filedItemId == null)
        opportunity,
  ];
}
