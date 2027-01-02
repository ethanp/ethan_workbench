/// The repos of a made-up workspace.
const sampleCampaignRepos = [
  'agent-rules', 'books', 'ethan_ui', 'finances', 'health', //
  'home', 'infra', 'weather', 'workbench', 'workouts',
];

const _otherCounts = {
  'agent-rules': 2, 'books': 5, 'ethan_ui': 8, 'finances': 10, //
  'health': 7, 'home': 7, 'infra': 4, 'weather': 0, 'workbench': 10,
};

Map<String, Object?> _win(
  String id,
  String title,
  String why, {
  bool isNew = false,
  String? filedState,
}) => {
  'id': id,
  'title': title,
  'why': why,
  if (isNew) 'isNew': true,
  if (filedState != null) ...{
    'filedItemId': 'filed-$id',
    'filedState': filedState,
  },
};

final _workoutWins = [
  _win(
    'record',
    'Let a Set decide if it is a record',
    '5 screens compare weights themselves',
  ),
  _win(
    'timer',
    'One RestTimer that owns its countdown',
    'Callers run 4 steps in order',
    isNew: true,
  ),
  _win('savers', 'Merge the three session savers', 'Same save, 3 ways to fail'),
  _win(
    'reorder',
    'Give Template its own reordering',
    'Block positions leak to 6 files',
  ),
  _win('weight', 'Hide kg and lb inside Weight', '11 places convert by hand'),
  _win(
    'trains',
    'Exercise answers what it trains',
    'A 90-line switch lives in the UI',
  ),
  _win(
    'ending',
    'One way to end a session',
    'Two paths disagree on totals',
    isNew: true,
  ),
  _win(
    'plan',
    'Plan says why a day is easy',
    '3 flags callers must combine',
    filedState: 'open',
  ),
  _win(
    'heart',
    'Read heart rate through one reader',
    'Each chart queries by itself',
    filedState: 'shipped',
  ),
];

/// Campaigns in the feedback service's JSON.
final List<Map<String, Object?>> sampleCampaigns = [
  {
    'id': 'deep',
    'name': 'Deep interfaces',
    'words':
        'Update a document that has the 10 biggest DDD-focused deep interface '
        'wins.',
    'weekdays': [1, 2, 3, 4, 5, 6, 7],
    'minuteOfDay': 360,
    'isOn': true,
    'lists': <Map<String, Object?>>[
      for (final MapEntry(key: repo, value: count) in _otherCounts.entries)
        {
          'repo': repo,
          'updatedAt': '2026-12-24T12:12:00Z',
          'wins': <Map<String, Object?>>[
            for (var number = 1; number <= count; number++)
              _win('$repo-$number', 'Change $number of $repo', 'Made up'),
          ],
        },
      {
        'repo': 'workouts',
        'updatedAt': '2026-12-24T12:40:00Z',
        'wins': _workoutWins,
      },
    ],
  },
  {
    'id': 'backlog',
    'name': 'Product backlog',
    'words':
        'Groom the product backlog, and create a design doc for each of the 10 '
        'items most worth building next.',
    'weekdays': [1, 4],
    'minuteOfDay': 390,
    'isOn': true,
    'holdReason': "Claude's 5-hour limit is 62% used, not under 50%.",
    'lists': <Map<String, Object?>>[
      for (final repo in sampleCampaignRepos)
        {
          'repo': repo,
          'update': 'waiting',
          'updateItemId': 'update-$repo',
          'wins': <Map<String, Object?>>[],
        },
    ],
  },
];
