/// A design doc as a session reports it, for a made-up app. [subject] names the
/// class it is about.
Map<String, Object?> winDesignSample([String subject = 'RestTimer']) => {
  'benefit':
      'The next change to resting touches one file instead of four, and the '
      'sound can no longer play after you moved on.',
  'intention':
      'A screen says that you rest after a set, and nothing else. What a '
      'countdown looks like on each screen stays as it is.',
  'domain':
      'Rest is a concept of a session: it belongs to the set that was just '
      'done. $subject becomes the one object that owns the rule for how long '
      'it lasts and when it ends. Callers no longer know that there is a sound.',
  'today': {
    'summary':
        'Every screen that rests you runs four steps in order. Two of them '
        'forget the last one.',
    'snippets': [
      {
        'caption': 'lib/session/session_screen.dart:212',
        'code':
            'void _finishSet(WorkoutSet set) {\n'
            '  timer.reset();\n'
            '  timer.load(set.restSeconds);\n'
            '  timer.start();\n'
            '  sound.arm(timer.endsAt); // forgotten in two screens\n'
            '}',
        'language': 'dart',
      },
    ],
    'diagram': {
      'kind': 'class',
      'classes': [
        {'name': 'SessionScreen', 'stereotype': 'screen'},
        {'name': 'WatchScreen', 'stereotype': 'screen'},
        {
          'name': 'Countdown',
          'members': ['reset()', 'load(seconds)', 'start()', 'endsAt'],
        },
        {
          'name': 'RestSound',
          'members': ['arm(time)'],
        },
      ],
      'relations': [
        {
          'from': 'SessionScreen',
          'to': 'Countdown',
          'kind': 'dependency',
          'label': '3 steps',
        },
        {
          'from': 'SessionScreen',
          'to': 'RestSound',
          'kind': 'dependency',
          'label': 'arms',
        },
        {
          'from': 'WatchScreen',
          'to': 'Countdown',
          'kind': 'dependency',
          'label': '3 steps',
        },
      ],
    },
  },
  'proposed': {
    'summary': 'A screen names the set. $subject does the rest.',
    'snippets': [
      {
        'caption': 'What a screen says',
        'code': 'restTimer.restAfter(set);',
        'language': 'dart',
      },
      {
        'caption': 'lib/session/rest_timer.dart',
        'code':
            '/// Starts the rest that [set] asks for. A rest under way ends.\n'
            'void restAfter(WorkoutSet set) {\n'
            '  _countdown.startFrom(set.rest);\n'
            '  _sound.arm(_countdown.endsAt);\n'
            '}',
        'language': 'dart',
      },
    ],
    'diagram': {
      'kind': 'class',
      'classes': [
        {'name': 'SessionScreen', 'stereotype': 'screen'},
        {'name': 'WatchScreen', 'stereotype': 'screen'},
        {
          'name': subject,
          'stereotype': 'domain service',
          'members': ['restAfter(set)', 'remaining'],
        },
        {'name': 'Countdown'},
        {'name': 'RestSound'},
      ],
      'relations': [
        {
          'from': 'SessionScreen',
          'to': subject,
          'kind': 'dependency',
          'label': 'rests after a set',
        },
        {'from': 'WatchScreen', 'to': subject, 'kind': 'dependency'},
        {'from': subject, 'to': 'Countdown', 'kind': 'composition'},
        {'from': subject, 'to': 'RestSound', 'kind': 'composition'},
      ],
    },
  },
  'cost':
      'About 6 files, in one sitting. The Watch counts down by itself, so its '
      'end has to be compared with the phone once.',
};
