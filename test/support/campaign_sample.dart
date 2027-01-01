import 'package:workbench/idle_cycle/idle_cycles_status.dart';

/// Campaigns in the feedback service's JSON: one read, one under way.
const sampleCampaigns = <Map<String, Object?>>[
  {
    'id': 'understand',
    'objective': 'Understand the factory without supervising it',
    'app': 'workbench',
    'isFactory': true,
    'createdAt': '2026-12-24T09:00:00Z',
    'itemId': 'investigation-understand',
    'state': 'running',
    'isInvestigating': true,
    'tokens': 412000,
    'rounds': 1,
    'opportunities': <Object>[],
  },
  {
    'id': 'recovery',
    'objective': 'Make diagnosing a failed deploy effortless',
    'app': 'workbench',
    'createdAt': '2026-12-23T18:00:00Z',
    'itemId': 'investigation-recovery',
    'state': 'done',
    'tokens': 2140000,
    'rounds': 1,
    'learned':
        'Replayed the failed-deploy and recovery journeys; efforts are '
        "measured there. The phone's deploy log was not looked at.",
    'opportunities': [
      {
        'id': 'first-look',
        'kind': 'designQuestion',
        'title': 'Should the Dashboard be where a failed deploy is diagnosed?',
        'problem':
            'The failure, its log and the retry are on three screens, so '
            'finding out why means knowing which to open.',
        'task': 'Find why a deploy failed',
        'effortNow': '5 actions over 3 screens',
        'effortAfter': '1 action',
        'benefit': 'attention 5-10 min a week',
        'cost': 'medium',
        'confidence': 'medium',
        'serves': 'one verdict when you return',
        'strains': 'the Factory tab as the place for deploys',
        'evidence': ['Journey failed_deploy: 5 actions', 'SCREENS.md, Deploys'],
      },
      {
        'id': 'retry-link',
        'kind': 'fix',
        'title': 'Link a failed deploy to the retry that fixed it',
        'problem': 'A failure that was later fixed still reads as failed.',
        'task': 'See whether it is fixed',
        'effortNow': '4 actions',
        'effortAfter': '1 action',
        'benefit': 'attention 2-5 min a week',
        'cost': 'low',
        'confidence': 'high',
        'evidence': ['Journey recover_deploy: 10 actions'],
      },
      {
        'id': 'filed',
        'kind': 'fix',
        'title': 'Name what a queued deploy is waiting on',
        'problem': 'It only says that it waits.',
        'task': 'Recover from a failed deploy',
        'effortNow': '3 actions',
        'effortAfter': '0 actions',
        'benefit': 'waiting 1-3 min a deploy',
        'cost': 'low',
        'confidence': 'high',
        'filedItemId': 'filed-item',
      },
      {
        'id': 'row-retry',
        'kind': 'notWorthDoing',
        'title': 'A retry button on the alert line',
        'problem': 'It saves seconds, about twice a month.',
      },
    ],
  },
];

/// An improving campaign part way through: one worked, one did not, one is
/// under way, one is queued.
const sampleImprovingCampaign = <String, Object?>{
  'id': 'improving',
  'objective': 'Make diagnosing a failed deploy effortless',
  'app': 'workbench',
  'level': 'improve',
  'createdAt': '2026-12-23T18:00:00Z',
  'itemId': 'investigation-improving',
  'state': 'running',
  'workingStep': 'change',
  'tokens': 9400000,
  'rounds': 1,
  'opportunities': [
    {
      'id': 'worked',
      'kind': 'fix',
      'title': 'Link a failed deploy to the retry that fixed it',
      'problem': 'A failure that was later fixed still reads as failed.',
      'filedItemId': 'change-worked',
      'progress': 'worked',
      'outcome': {
        'worked': true,
        'why': 'The replayed journey reaches the answer on the first screen.',
        'before': '4 actions',
        'after': '1 action',
      },
    },
    {
      'id': 'missed',
      'kind': 'fix',
      'title': 'Name what a queued deploy is waiting on',
      'problem': 'It only says that it waits.',
      'filedItemId': 'change-missed',
      'progress': 'didNotWork',
      'outcome': {
        'worked': false,
        'why': 'The longer caption wraps the row at the narrow size.',
        'before': '3 actions',
        'after': '0 actions, cramped rows',
      },
    },
    {
      'id': 'building',
      'kind': 'fix',
      'title': 'Open the log at the first error',
      'problem': 'The log opens at its end.',
      'filedItemId': 'change-building',
      'progress': 'building',
    },
    {
      'id': 'queued',
      'kind': 'fix',
      'title': 'Keep the last failure after a restart',
      'problem': 'A restart of the daemon forgets it.',
      'task': 'Find why a deploy failed',
      'effortNow': '6 actions',
      'effortAfter': '2 actions',
      'benefit': 'attention 1-3 min a week',
      'cost': 'medium',
      'confidence': 'high',
      'approval': 'question',
      'approvalReason': 'It changes what the daemon keeps on disk.',
    },
  ],
};

/// A campaign of rounds that met its objective, with a design still to pick.
const sampleEndedCampaign = <String, Object?>{
  'id': 'ended',
  'objective': 'Make diagnosing a failed deploy effortless',
  'app': 'workbench',
  'level': 'campaign',
  'createdAt': '2026-12-23T18:00:00Z',
  'itemId': 'investigation-ended',
  'state': 'done',
  'ending': 'met',
  'limits': {'rounds': 3, 'hours': 8},
  'minutesWorked': 312,
  'shippedCount': 3,
  'tokens': 41900000,
  'rounds': 2,
  'learned': 'The deploy log on the phone was not looked at.',
  'account': [
    {
      'kind': 'met',
      'text': 'failed_deploy and recover_deploy both end on the first screen.',
    },
    {
      'kind': 'measured',
      'text': 'failed deploy, phone: 9 actions → 3, right both times',
      'opportunityId': 'retry',
      'isNew': true,
    },
    {
      'kind': 'judged',
      'text':
          'Open the log at the first error: the reason was below the fold → '
          'it is the first line',
      'opportunityId': 'log',
      'isNew': true,
    },
    {
      'kind': 'didNotWork',
      'text':
          'Name what a queued deploy is waiting on: The longer caption wraps '
          'the row at the narrow size. Revert it?',
      'opportunityId': 'queued',
    },
    {
      'kind': 'resources',
      'text':
          'Within their limits before each change to the app landed. The '
          'installed app was not measured.',
    },
    {
      'kind': 'leftOut',
      'text': '1 not worth its cost',
      'opportunityId': 'row-retry',
    },
    {
      'kind': 'waitsForUser',
      'text': 'Should the Dashboard be where a failed deploy is diagnosed?',
      'opportunityId': 'first-look',
    },
  ],
  'opportunities': [
    {
      'id': 'first-look',
      'kind': 'designQuestion',
      'title': 'Should the Dashboard be where a failed deploy is diagnosed?',
      'problem': 'The failure, its log and the retry are on three screens.',
      'filedItemId': 'change-first-look',
      'progress': 'building',
    },
    {
      'id': 'retry',
      'kind': 'fix',
      'title': 'Link a failed deploy to the retry that fixed it',
      'problem': 'A failure that was later fixed still reads as failed.',
      'filedItemId': 'change-retry',
      'progress': 'worked',
      'evidence': ['DeploysScreen shows no retry'],
      'runs': [
        {
          'journey': 'failed_deploy',
          'size': 'phone',
          'at': '2026-12-23T19:00:00Z',
          'actions': 9,
          'screens': 4,
          'estimatedPersonSeconds': 41,
          'right': true,
        },
      ],
      'outcome': {
        'worked': true,
        'why': 'The answer is on the first screen.',
        'before': '9 actions',
        'after': '3 actions',
        'runs': [
          {
            'journey': 'failed_deploy',
            'size': 'phone',
            'at': '2026-12-24T06:30:00Z',
            'actions': 3,
            'screens': 1,
            'estimatedPersonSeconds': 12,
            'right': true,
          },
        ],
      },
    },
    {
      'id': 'log',
      'kind': 'fix',
      'title': 'Open the log at the first error',
      'problem': 'The log opens at its end.',
      'filedItemId': 'change-log',
      'progress': 'worked',
      'outcome': {
        'worked': true,
        'why': 'The reason is easier to find.',
        'before': 'the reason was below the fold',
        'after': 'it is the first line',
      },
    },
    {
      'id': 'queued',
      'kind': 'fix',
      'title': 'Name what a queued deploy is waiting on',
      'problem': 'It only says that it waits.',
      'filedItemId': 'change-queued',
      'progress': 'didNotWork',
      'outcome': {
        'worked': false,
        'why': 'The longer caption wraps the row at the narrow size.',
      },
    },
    {
      'id': 'row-retry',
      'kind': 'notWorthDoing',
      'title': 'A retry button on the alert line',
      'problem': 'It saves seconds, about twice a month.',
    },
  ],
};

/// A cycle done by the factory itself, with a design question left to decide.
const sampleIdleCycleCampaign = <String, Object?>{
  'id': 'idle',
  'objective': 'Idle cycle: test time a day in books',
  'app': 'books',
  'level': 'improve',
  'isIdleCycle': true,
  'createdAt': '2026-12-24T05:00:00Z',
  'itemId': 'investigation-idle',
  'state': 'running',
  'isWaitingForUser': true,
  'tokens': 6200000,
  'rounds': 1,
  'opportunities': [
    {
      'id': 'merge',
      'kind': 'fix',
      'title': 'Merge two tests that open the same shelf',
      'problem': 'Both build the whole library to check one title.',
      'task': 'a faster release train',
      'effortNow': '30 min of tests a day',
      'effortAfter': '24 min',
      'filedItemId': 'change-idle',
      'progress': 'building',
    },
  ],
};

/// On for five weeks, with two cycles that helped and three that did not.
IdleCyclesStatus sampleIdleCycles(DateTime now) => IdleCyclesStatus(
  isOn: true,
  turnedOnAt: now.subtract(const Duration(days: 35)),
  holdingBack: 'One a day at most.',
  cycles: [
    for (final (int daysAgo, double? after) in [
      (1, null),
      (9, 9),
      (12, 11),
      (15, 14),
      (20, 13),
      (24, 12.5),
    ])
      IdleCycle(
        campaignId: 'cycle-$daysAgo',
        area: ImprovementArea.testValue,
        app: 'books',
        measure: 'test time a day',
        unit: 'min',
        before: 12,
        after: after,
        startedAt: now.subtract(Duration(days: daysAgo)),
        finishedAt: now.subtract(Duration(days: daysAgo)),
        hasShipped: true,
        tokens: 6200000,
        isOutcomeReported: after != null,
      ),
  ],
);
