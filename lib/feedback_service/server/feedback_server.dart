// Receives feedback (a message, often with a screenshot) from apps and hands it
// to Claude Code through the feedback MCP server.
//
//   PUT  /feedback/<uuid>              an app, or send_feedback, sends; repeating
//                                      it is harmless. blockedOn: [{ onId,
//                                      reason }] has it wait for those items
//                                      from the start, or refuses all of it
//   POST /flaky-tests                  { itemOpening, sentAt, tests: [{ heading,
//                                      app, details }] } the release train's:
//                                      lists them in the flaky tests item no
//                                      session has started, or files one. A
//                                      heading an open item lists is left out
//   GET  /feedback?status=open&app=x   list, oldest first; open means
//                                      not resolved, so it includes started
//   GET  /feedback/<uuid>              one
//   GET  /bay-stints?since=<time>      { stints: [{ claudeSession, itemIds,
//                                      startedAt, endedAt? }] } when each
//                                      session had a bay, for the Factory's
//                                      timeline
//   GET  /feedback/<uuid>/work         { sessions: [{ startedAt, progress }] } what
//                                      earlier sessions on it planned, did and said,
//                                      oldest first
//   GET  /feedback/<uuid>/screenshot   PNG, cropped as the user cropped it
//   GET  /feedback/<uuid>/marked-screenshot
//                                      the same with the user's marks drawn on
//   GET  /next                         { feedback } the one a new session should
//                                      take now, or null
//   GET  /arrivals?after=<n>           { arrivals } a number that changes when
//                                      the user sends feedback, follows up or
//                                      answers a review. While it is still
//                                      <n>, the reply is held back, for a while
//   PUT  /feedback/<uuid>/message      { message, editedBy: user | agent }
//                                      replaces what it says and keeps what it
//                                      said; 409 once a session may have read it
//   POST /feedback/<uuid>/starting     the Mac is about to start a session on it
//   POST /feedback/<uuid>/start        { claudeSession?, isIsolated?, hasJoined?,
//                                      joinReason? } a session took it: its id
//                                      for Claude Code, whether it has a copy of
//                                      the code, whether it was already at work,
//                                      and if so why it went there
//   POST /feedback/<uuid>/route-question
//                                      { reason, candidates: [{ claudeSession,
//                                      note }] } asks the user which session takes
//                                      new feedback; listed and answered under
//                                      /questions, by the feedback's own id
//   POST /feedback/<uuid>/never-began  that session ended before it did anything
//   POST /feedback/<uuid>/hand-back    a session it was given to while at work
//                                      does not take it
//   POST /feedback/<uuid>/join         { withId, reason? } from now on worked
//                                      on as one with that item, by its session
//   POST /feedback/<uuid>/split        { byUser? } back to a session of its own
//   POST /feedback/<uuid>/block        { onId, reason, byUser? } it waits until
//                                      the item onId is resolved, and any it
//                                      was blocked on before: its session is
//                                      over, and it takes no other until then
//   POST /feedback/<uuid>/unblock      { onId? } it stops waiting for that item,
//                                      or for all of them
//   POST /feedback/<uuid>/progress     { step, hasStopped?, claudeAppSession?,
//                                      ...evidence } what the
//                                      session on it is doing, and what that
//                                      shows: see session_progress_record.dart
//   POST /feedback/<uuid>/plan         { steps: [title], done, summary? } the
//                                      plan the session wrote, how many are done,
//                                      and what the feedback is about, for lists
//   POST /feedback/<uuid>/stop         the user wants the session on it stopped. One
//                                      that has yet to read it goes on without it
//   POST /feedback/<uuid>/stopped      the Mac has stopped it
//   POST /feedback/<uuid>/interrupt    cut off what the session runs, so it reads
//                                      the user's follow-up now
//   POST /feedback/<uuid>/interrupted  the Mac has done so
//   POST /feedback/<uuid>/ship         { apps, resolution, ... } a committed
//                                      change left to the factory, under a new
//                                      shipment id; reopens resolved feedback.
//                                      screenshots?: [{ label, data }] of all
//                                      the finished screens
//   POST /feedback/<uuid>/hand-over    { app, message, apps, resolution,
//                                      changeSummary } files a new item that is
//                                      already built and committed in its copy,
//                                      so it goes straight to the factory
//   POST /feedback/<uuid>/landed       { shipmentId, outcome },
//   POST /feedback/<uuid>/stalled      { shipmentId, reason } and
//   POST /feedback/<uuid>/send-back    { shipmentId, reason, cause? } are the
//                                      factory's; 412 for any but the ship it
//                                      has, as is a resolve quoting another
//                                      shipmentId
//   POST /feedback/<uuid>/resolve      { resolution, changeSummary?,
//                                      preApprovalQuote?: the user's own words
//                                      from a follow-up or their answer to the
//                                      designs, where none was picked as drawn,
//                                      beforeScreenshotPngBase64?,
//                                      afterScreenshotPngBase64? } what was done,
//                                      in full and in one short sentence for
//                                      lists, with PNGs of the fix when it shows
//   POST /feedback/<uuid>/review       { kind: design | build, question, context?,
//                                      options: [{ label, description? }],
//                                      pictures: [{ label, option?, data }] }
//                                      asks the user about design-first feedback;
//                                      listed and answered under /questions, by
//                                      the feedback's own id
//   PUT  /feedback/<uuid>/follow-ups/<uuid>
//                                      { text, sentAt, pictures: [{ pngBase64,
//                                      markedPngBase64?, markup? }], from?:
//                                      user | agent } the user adds to it, at any
//                                      time, or has an agent do so, which answers
//                                      and approves nothing; reopens it when
//                                      resolved. Repeating it is harmless
//   DELETE /feedback/<uuid>/follow-ups/<uuid>
//                                      the user unsends one no session has
//                                      read, and what sending it did; 409 once read
//   POST /feedback/<uuid>/read         { messageIds } a session read it, and these
//   POST /feedback/<uuid>/conversation { from: user | claude, text, question? }
//                                      what was said in its session
//   GET  /feedback/<uuid>/pictures/<file>
//                                      one of its reviews, results or conversation
//
// What is served says where it stands in `status`: see feedback_standing.dart.
//
//   POST /feedback/<uuid>/changes      { changesSoFar } the diff of unresolved
//                                      feedback as it stands, or null for none
//   GET  /feedback/<uuid>/before-screenshot
//   GET  /feedback/<uuid>/after-screenshot
//   PUT  /questions/<session uuid>     a hook posts or keeps up a question;
//                                      the reply holds its answers, once given,
//                                      and the pictures it still lacks
//   PUT  /questions/<session uuid>/pictures/<n>   { data: base64 PNG or JPEG }
//   GET  /questions/<session uuid>/pictures/<n>
//   GET  /questions                    the open ones, oldest first
//   POST /questions/<session uuid>/answer   { id, answers }
//   DELETE /questions/<session uuid>   it was dealt with in the session
//                                      with ?isSessionOver=true only its session's
//                                      process ended: `isKept` says whether the
//                                      question stays open with its feedback
//   POST /feedback/<uuid>/give-bay     the Mac has a bay for the session whose
//                                      question is answered: its hook now gets
//                                      the answer; 409 when none is held
//   POST /feedback/<uuid>/resume-answered
//                                      the Mac brings the session its answer, as
//                                      it has no hook to; 409 when one did
//   GET  /mac-link                    { isConnected, isRestarting, lastSeenAt },
//                                      or as a WebSocket, the daemon's end of
//                                      the Mac link: see lib/mac_link
//   *    /mac/<path>                   the daemon's own answer to <path>, or why
//                                      there is none, as { error, reason,
//                                      lastSeenAt }: see MacRelayRefusal
//   GET  /health                      no password
//
// Everything else needs `Authorization: Bearer <FEEDBACK_PASSWORD>`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

import '../campaign.dart';
import '../random_id.dart';
import '../../dashboard/dashboard_report.dart';
import '../../feedback/design_first_step.dart';
import '../../feedback/feedback_review.dart';
import '../../feedback/feedback_status.dart';
import '../../mac_link/mac_link_frame.dart';
import '../../mac_link/mac_link_socket.dart';
import '../../mac_link/mac_relay.dart';
import '../../version_skew/known_names.dart';
import '../../version_skew/workbench_version.dart';
import '../session_contract.dart';
import 'alert_dismissals.dart';
import 'dashboard_looks.dart';
import 'apple_push.dart';
import 'arrivals.dart';
import 'campaigns.dart';
import 'feedback_bays.dart';
import 'feedback_queue.dart';
import 'feedback_refusal.dart';
import 'feedback_standing.dart';
import 'feedback_store.dart';
import 'home_server_backups.dart';
import 'phone_alerts.dart';
import 'question_board.dart';
import 'questions_of_feedback.dart';
import 'session_question.dart';
import 'session_progress_record.dart';
import 'stored_feedback.dart';
import 'stored_json.dart';

const _uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';

class FeedbackServer({
  required final FeedbackStore store,
  required final String password,
  QuestionBoard? questions,
  final DateTime Function() now = DateTime.now,
  PhoneAlerts? phoneAlerts,

  /// Null where there are no backup runs to watch.
  final HomeServerBackups? backups,
  final Duration arrivalHold = const Duration(seconds: 25),
  final MacLinkPulse macLinkPulse = const MacLinkPulse(),

  /// Where it says what arrived and what failed.
  required final void Function(String line) log,
}) {
  final QuestionBoard _questions = questions ?? QuestionBoard();
  final Arrivals _arrivals = Arrivals();
  final PhoneAlerts _phoneAlerts =
      phoneAlerts ??
      PhoneAlerts(
        folder: store.root,
        applePush: ApplePush(
          keyFolder: '${store.root}/apns',
          now: DateTime.now,
        ),
        log: log,
      );

  late final MacRelay macRelay = MacRelay(
    folder: store.root,
    log: log,
    now: now,
    pulse: macLinkPulse,
  );

  /// A Mac silent this long has stopped reporting: it reports every 5 minutes.
  static const _macSilentAfter = Duration(minutes: 15);

  // Marked-up pictures arrive twice, clean and marked, and one request can have
  // several.
  static const _maxBodyBytes = 100 * 1024 * 1024;
  static const _maxMessageLength = 10000;
  static const _maxAppNameLength = 100;
  // The flaky tests item lists many failures.
  static const _maxFlakyMessageLength = 60000;
  // Whatever could be filed, by an app or not, can be edited.
  static const _maxEditedMessageLength = _maxFlakyMessageLength;

  // What a phone's list shows whole, in two lines.
  static const _maxChangeSummaryLength = 90;
  static const _maxSummaryLength = 140;
  static const _maxShortNameLength = 24;

  // How many the user can attach to feedback, or to one follow-up.
  static const _maxAttachedPictures = 6;
  static const _maxPlanSteps = 12;
  static const _maxPlanStepLength = 120;
  static const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

  static final _feedbackPath = RegExp('^/feedback/($_uuid)(?:/([a-z-]+))?\$');
  static final _picturePath = RegExp(
    r'^/feedback/([0-9a-f-]{36})/pictures/((?:review|message)_[0-9a-f-]{36}_\d{1,2}(?:_marked)?|result_\d+_(?:before|after|screen_\d{1,2}))$',
  );
  static final _followUpPath = RegExp(
    '^/feedback/($_uuid)/follow-ups/($_uuid)\$',
  );
  static final _questionPath = RegExp(
    '^/questions/($_uuid)(?:(/answer)|/pictures/(\\d{1,2}))?\$',
  );

  late final AlertDismissals _dismissals = AlertDismissals(folder: store.root);
  late final Campaigns _campaigns = Campaigns(store: store, now: now);
  static final _campaignPath = RegExp(
    '^/campaigns/($_uuid)'
    '(?:/(run|request-run|file|lists)(?:/([A-Za-z0-9_-]+))?'
    '|/wins/($_uuid)(/take-off)?)?\$',
  );
  late final DashboardLooks _dashboardLooks = DashboardLooks(
    folder: store.root,
  );

  /// Pushes what is new of all that is raised, and returns why the phone cannot
  /// be reached, or null.
  Future<String?> deliverPhoneAlerts() async {
    final List<DashboardAlert> raised = await _raisedAlerts(
      await store.dashboardSnapshot(),
    );
    final List<AlertDismissal> dismissals = await _dismissals.all();
    return _phoneAlerts.deliver(
      raised,
      dismissed: {
        for (final alert in raised)
          if (dismissals.any((dismissal) => dismissal.hides(alert)))
            alert.cause,
      },
    );
  }

  /// Drops the dismissals whose happening is over as of [report], the Mac's
  /// newest.
  Future<void> _dropEndedDismissals(Map<String, dynamic> report) async {
    final DateTime? readAt = DateTime.tryParse(
      report['readAt'] as String? ?? '',
    );
    if (readAt == null) return;
    await _phoneAlerts.forget(
      await _dismissals.dropEnded(
        raised: await _raisedAlerts(report),
        readAt: readAt,
        unreadCauseStarts: [
          ...(report['unreadCauseStarts'] as List<dynamic>? ?? const [])
              .cast<String>(),
        ],
      ),
    );
  }

  /// `{dismiss: alert}` or `{restore: cause}`.
  Future<void> _changeDismissals(Map<String, dynamic> body) async {
    final Object? dismissed = body['dismiss'];
    final Object? restored = body['restore'];
    if (dismissed is Map<String, dynamic>) {
      await _dismissals.dismiss(DashboardAlert.fromJson(dismissed), now());
    } else if (restored is String) {
      await _dismissals.restore(restored);
    } else {
      throw const FeedbackRefusal(400, 'Say what to dismiss or restore');
    }
    await deliverPhoneAlerts();
  }

  /// What the Mac last reported, and what this server sees for itself.
  Future<List<DashboardAlert>> _raisedAlerts(Object? snapshot) async {
    final Map<String, DashboardAlert> byCause = {
      if (snapshot case {'alerts': final List<dynamic> reported})
        for (final alert in reported.readEach(DashboardAlert.fromJson))
          alert.cause: alert,
    };
    for (final alert in await backups?.alerts(now()) ?? const []) {
      byCause.putIfAbsent(alert.cause, () => alert);
    }
    return [...byCause.values];
  }

  /// The Mac's last report, with what has come up since: this server's own
  /// alerts, and that the Mac has stopped reporting.
  Future<Object?> _dashboardCopy() async {
    final Object? saved = await store.dashboardSnapshot();
    if (saved is! Map<String, dynamic>) return saved;
    final DateTime? readAt = DateTime.tryParse(
      saved['readAt'] as String? ?? '',
    );
    final bool isMacSilent =
        readAt != null && now().difference(readAt) >= _macSilentAfter;
    return {
      ...saved,
      'alerts': [
        for (final alert in await _raisedAlerts(saved)) alert.toJson(),
        if (isMacSilent)
          DashboardAlert(
            cause: 'blind:mac',
            kind: AlertKind.blind,
            title: 'The Mac',
            detail: 'It has stopped reporting, so alerts are not being raised',
            grain: DashboardGrain.mac,
            since: readAt,
          ).toJson(),
      ],
    };
  }

  /// `{muted: [kind]}` from the Dashboard's switches, or `{deviceToken}` from
  /// the iPhone.
  Future<void> _changePhoneAlerts(Map<String, dynamic> body) async {
    final Object? muted = body['muted'];
    final Object? deviceToken = body['deviceToken'];
    if (muted is List<dynamic>) {
      try {
        await _phoneAlerts.mute({
          for (final name in muted) AlertKind.values.named(name),
        });
      } on UnknownName catch (unknown) {
        throw FeedbackRefusal(400, '$unknown');
      }
    }
    if (deviceToken == null) return;
    if (deviceToken is! String || !_deviceToken.hasMatch(deviceToken)) {
      throw const FeedbackRefusal(400, 'deviceToken must be hexadecimal');
    }
    await _phoneAlerts.registerDevice(deviceToken);
  }

  static final _deviceToken = RegExp(r'^[0-9a-f]{32,200}$');

  Future<HttpServer> listen(Object address, int port) async {
    final HttpServer server = await HttpServer.bind(address, port);
    server.listen((request) => unawaited(_serve(request)));
    return server;
  }

  Future<void> _serve(HttpRequest request) async {
    try {
      await _answer(request);
    } on FeedbackRefusal catch (refusal) {
      await _refuse(request, refusal.status, refusal.message);
    } on Object catch (error, stackTrace) {
      log('$error\n$stackTrace');
      await _refuse(request, HttpStatus.internalServerError, 'Server error');
    }
  }

  Future<void> _refuse(HttpRequest request, int status, String message) async {
    // The rest of a refused body is never read, so the connection cannot be
    // reused.
    request.response.persistentConnection = false;
    try {
      await _sendJson(request, {'error': message}, status: status);
    } on IOException catch (error) {
      log('The refusal was not delivered: $error');
    }
  }

  static Future<void> _sendJson(
    HttpRequest request,
    Map<String, dynamic> body, {
    int status = HttpStatus.ok,
  }) => _sendBytes(
    request,
    utf8.encode(jsonEncode(body)),
    'application/json',
    status: status,
  );

  static Future<void> _sendBytes(
    HttpRequest request,
    List<int> bytes,
    String? contentType, {
    int status = HttpStatus.ok,
  }) {
    final HttpResponse response = request.response
      ..statusCode = status
      ..contentLength = bytes.length;
    if (contentType != null) {
      response.headers.set(HttpHeaders.contentTypeHeader, contentType);
    }
    // Not on what it relays: that is the daemon's answer, and states its own.
    WorkbenchVersion.headers.forEach(response.headers.set);
    response.add(bytes);
    return response.close();
  }

  static Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
    final BytesBuilder received = BytesBuilder(copy: false);
    await for (final chunk in request) {
      received.add(chunk);
      if (received.length > _maxBodyBytes) {
        throw const FeedbackRefusal(413, 'Feedback is too large');
      }
    }
    if (received.isEmpty) return {};
    try {
      final Object? body = jsonDecode(utf8.decode(received.takeBytes()));
      if (body is Map<String, dynamic>) return body;
    } on FormatException {
      // Refused below, with what is not an object.
    }
    throw const FeedbackRefusal(400, 'Body must be a JSON object');
  }

  void _requirePassword(HttpRequest request) {
    final List<int> given = sha256
        .convert(
          utf8.encode(
            request.headers.value(HttpHeaders.authorizationHeader) ?? '',
          ),
        )
        .bytes;
    final List<int> expected = sha256
        .convert(utf8.encode('Bearer $password'))
        .bytes;
    // Every byte compared, so that how long it takes says nothing.
    int difference = 0;
    for (int index = 0; index < expected.length; index++) {
      difference |= expected[index] ^ given[index];
    }
    if (difference != 0) throw const FeedbackRefusal(401, 'Wrong password');
  }

  static bool _isText(Object? value) =>
      value is String && value.trim().isNotEmpty;

  static bool _isTime(Object? value) =>
      value is String && DateTime.tryParse(value) != null;

  static Uint8List _bytesOfBase64(Object? data) {
    if (data is! String) return Uint8List(0);
    try {
      return base64Decode(base64.normalize(data));
    } on FormatException {
      return Uint8List(0);
    }
  }

  /// The bytes of an optional base64 PNG field, or null when it was not sent.
  static Uint8List? _decodePng(Object? data, String field) {
    if (data == null || data == '') return null;
    final Uint8List png = _bytesOfBase64(data);
    if (png.length < _pngSignature.length ||
        !const ListEquality<int>().equals(
          png.sublist(0, _pngSignature.length),
          _pngSignature,
        )) {
      throw FeedbackRefusal(400, '$field must be a PNG');
    }
    return png;
  }

  /// Null for anything but a PNG or JPEG.
  static String? _imageType(Uint8List bytes) {
    bool startsWith(List<int> signature) =>
        bytes.length >= signature.length &&
        signature.indexed.every((byte) => bytes[byte.$1] == byte.$2);
    if (startsWith(const [0x89, 0x50, 0x4e, 0x47])) return 'image/png';
    if (startsWith(const [0xff, 0xd8, 0xff])) return 'image/jpeg';
    return null;
  }

  /// The attached `pictures` of a request, as the store keeps them.
  static List<AttachedPicture> _decodePictures(Object? pictures) {
    if (pictures is! List || pictures.length > _maxAttachedPictures) {
      throw const FeedbackRefusal(
        400,
        'pictures must be a list of at most $_maxAttachedPictures',
      );
    }
    return [
      for (final picture in pictures)
        if (picture is Map<String, dynamic>)
          AttachedPicture(
            bytes:
                _decodePng(picture['pngBase64'], 'pngBase64') ??
                (throw const FeedbackRefusal(
                  400,
                  'Each picture needs its pngBase64',
                )),
            markedBytes: _decodePng(
              picture['markedPngBase64'],
              'markedPngBase64',
            ),
            markup: picture['markup'],
          )
        else
          throw const FeedbackRefusal(400, 'Each picture needs its pngBase64'),
    ];
  }

  static FixScreenshots _decodeFixScreenshots(Map<String, dynamic> body) =>
      FixScreenshots(
        before: _decodePng(
          body['beforeScreenshotPngBase64'],
          'beforeScreenshotPngBase64',
        ),
        after: _decodePng(
          body['afterScreenshotPngBase64'],
          'afterScreenshotPngBase64',
        ),
      );

  Future<Map<String, dynamic>> _receive(HttpRequest request, String id) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? app = body['app'];
    final Object? message = body['message'];
    final Object? sentAt = body['sentAt'];
    final Object? platform = body['platform'];
    final Object? screenshotMarkup = body['screenshotMarkup'];
    if (app is! String ||
        app.trim().isEmpty ||
        app.length > _maxAppNameLength) {
      throw const FeedbackRefusal(
        400,
        'app must be a name of at most $_maxAppNameLength characters',
      );
    }
    if (message is! String || message.length > _maxMessageLength) {
      throw const FeedbackRefusal(
        400,
        'message must be text of at most $_maxMessageLength characters',
      );
    }
    if (!_isTime(sentAt)) {
      throw const FeedbackRefusal(400, 'sentAt must be an ISO 8601 time');
    }
    if (platform is! String) {
      throw const FeedbackRefusal(400, 'platform is required');
    }
    final Uint8List? screenshot = _decodePng(
      body['screenshotPngBase64'],
      'screenshotPngBase64',
    );
    final Uint8List? markedScreenshot = _decodePng(
      body['markedScreenshotPngBase64'],
      'markedScreenshotPngBase64',
    );
    if (screenshotMarkup != null &&
        (screenshotMarkup is! Map || screenshotMarkup['marks'] is! List)) {
      throw const FeedbackRefusal(
        400,
        'screenshotMarkup must be an object with a marks list',
      );
    }
    if (screenshot == null &&
        (markedScreenshot != null || screenshotMarkup != null)) {
      throw const FeedbackRefusal(400, 'Markup needs the screenshot it marks');
    }
    final List<AttachedPicture> attached = _decodePictures(
      body['pictures'] ?? const [],
    );
    if (message.trim().isEmpty && screenshot == null && attached.isEmpty) {
      throw const FeedbackRefusal(400, 'Send a message, a picture, or both');
    }
    await store.save(
      {
        'id': id,
        'app': app,
        'message': message,
        'sentAt': DateTime.parse(sentAt as String).asServiceTime,
        'platform': platform,
        'hasScreenshot': screenshot != null,
        if (markedScreenshot != null) 'hasMarkedScreenshot': true,
        'screenshotMarkup': ?screenshotMarkup,
        if (body['designFirst'] == true) 'designFirst': true,
        if (body['ownSession'] == true) 'ownSession': true,
      },
      firstRound: {if (body['urgent'] == true) 'urgent': true},
      blockers: switch (body['blockedOn']) {
        null => const [],
        final List<dynamic> blockers => [
          for (final blocker in blockers) _decodeBlocker(blocker),
        ],
        _ => throw const FeedbackRefusal(400, 'blockedOn must be a list'),
      },
      screenshot: screenshot,
      markedScreenshot: markedScreenshot,
      pictures: attached,
    );
    _arrivals.note();
    log('[$app] feedback $id from $platform');
    return {'ok': true};
  }

  Future<Map<String, dynamic>> _receiveFlakyTests(HttpRequest request) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? itemOpening = body['itemOpening'];
    final Object? sentAt = body['sentAt'];
    final Object? tests = body['tests'];
    if (!_isText(itemOpening)) {
      throw const FeedbackRefusal(400, 'itemOpening is required');
    }
    if (!_isTime(sentAt)) {
      throw const FeedbackRefusal(400, 'sentAt must be an ISO 8601 time');
    }
    if (tests is! List ||
        tests.isEmpty ||
        !tests.every(
          (test) =>
              test is Map &&
              _isText(test['heading']) &&
              _isText(test['app']) &&
              _isText(test['details']),
        )) {
      throw const FeedbackRefusal(
        400,
        'tests must each have a heading, an app and details',
      );
    }
    final FlakyFiling filing = await store.addFlakyTests(
      [
        for (final test in tests.cast<Map<String, dynamic>>())
          ListedFlakyTest(
            heading: test['heading'] as String,
            app: test['app'] as String,
            details: test['details'] as String,
          ),
      ],
      itemOpening: itemOpening as String,
      sentAt: DateTime.parse(sentAt as String).asServiceTime,
      maxLength: _maxFlakyMessageLength,
    );
    if (filing.id != null) {
      _arrivals.note();
      log(
        '[release train] ${filing.added.length} flaky tests in feedback ${filing.id}',
      );
    }
    return {'id': filing.id, 'added': filing.added};
  }

  /// Saved as shipped in one write: an item that stood open for a moment would
  /// get a session to build what is built.
  Future<Map<String, dynamic>> _receiveHandedOver(
    HttpRequest request,
    String id,
  ) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? app = body['app'];
    final Object? message = body['message'];
    final Object? apps = body['apps'];
    final Object? resolution = body['resolution'];
    final Object? changeSummary = body['changeSummary'];
    if (app is! String ||
        app.trim().isEmpty ||
        app.length > _maxAppNameLength ||
        message is! String ||
        message.trim().isEmpty ||
        message.length > _maxMessageLength ||
        apps is! List ||
        !apps.every((each) => each is String && each.isNotEmpty) ||
        resolution is! String ||
        resolution.trim().isEmpty ||
        changeSummary is! String ||
        changeSummary.trim().isEmpty ||
        changeSummary.trim().length > _maxChangeSummaryLength) {
      throw const FeedbackRefusal(
        400,
        'A hand-over needs app, message, apps, resolution and a changeSummary '
        'of at most $_maxChangeSummaryLength characters',
      );
    }
    if (await store.find(id) != null) {
      throw FeedbackRefusal(409, 'There is already feedback $id');
    }
    final String at = now().asServiceTime;
    await store.save(
      {
        'id': id,
        'app': app,
        'message': message,
        'sentAt': at,
        'platform': 'MCP',
        'hasScreenshot': false,
      },
      firstRound: {
        'shipment': {
          'id': randomId(),
          'at': at,
          'apps': apps,
          'resolution': resolution.trim(),
          'changeSummary': changeSummary.trim(),
        },
      },
    );
    _arrivals.note();
    log('[$app] feedback $id handed over, already built');
    return await _servedWithId(id) ?? const {};
  }

  Future<void> _requireFeedback(String id) async {
    if (await store.find(id) == null) {
      throw FeedbackRefusal(404, 'No feedback $id');
    }
  }

  Future<Map<String, dynamic>> _edit(HttpRequest request, String id) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? message = body['message'];
    final Object? editedBy = body['editedBy'];
    if (!_isText(message) ||
        (message as String).length > _maxEditedMessageLength) {
      throw const FeedbackRefusal(
        400,
        'message must be text of at most $_maxEditedMessageLength characters',
      );
    }
    if (editedBy != 'user' && editedBy != 'agent') {
      throw const FeedbackRefusal(400, 'editedBy must be user or agent');
    }
    await _requireFeedback(id);
    await store.edit(
      id,
      message: message.trim(),
      editedBy: editedBy as String,
      now: now(),
    );
    _arrivals.note();
    return await _servedWithId(id) ?? const {};
  }

  Future<Map<String, dynamic>> _receiveFollowUp(
    HttpRequest request,
    String id,
    String messageId,
  ) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? text = body['text'];
    final Object? sentAt = body['sentAt'];
    final Object interrupt = body['interrupt'] ?? false;
    final Object from = body['from'] ?? 'user';
    if (text is! String || text.length > _maxMessageLength) {
      throw const FeedbackRefusal(
        400,
        'text must be text of at most $_maxMessageLength characters',
      );
    }
    if (!_isTime(sentAt)) {
      throw const FeedbackRefusal(400, 'sentAt must be an ISO 8601 time');
    }
    if (interrupt is! bool) {
      throw const FeedbackRefusal(400, 'interrupt must be true or false');
    }
    if (from != 'user' && from != 'agent') {
      throw const FeedbackRefusal(400, 'from must be user or agent');
    }
    final List<AttachedPicture> attached = _decodePictures(
      body['pictures'] ?? const [],
    );
    if (text.trim().isEmpty && attached.isEmpty) {
      throw const FeedbackRefusal(400, 'Send text, pictures, or both');
    }
    await _requireFeedback(id);
    await store.followUp(
      id,
      messageId,
      at: DateTime.parse(sentAt as String).asServiceTime,
      text: text.trim(),
      from: from as String,
      pictures: attached,
      interrupt: interrupt,
    );
    _arrivals.note();
    return {'ok': true};
  }

  Future<Map<String, dynamic>> _unsendFollowUp(
    String id,
    String messageId,
  ) async {
    await _requireFeedback(id);
    await store.unsendFollowUp(id, messageId);
    _arrivals.note();
    return {'ok': true};
  }

  /// Keeps an answer given here with the feedback its session is on, if it is on
  /// one.
  Future<void> _keepAnswers(
    Map<String, dynamic> question,
    Map<String, dynamic> answers,
  ) async {
    final String? idStart = RegExp(r'^Feedback ([0-9a-f]{8})$')
        .firstMatch(question.text('title') ?? '')
        ?.group(1);
    if (idStart == null) return;
    final StoredFeedback? feedback = (await store.all()).firstWhereOrNull(
      (feedback) => feedback.id.startsWith(idStart),
    );
    if (feedback == null) return;
    for (final prompt in question.objects('questions')) {
      final String? text = (answers[prompt['question']] as String?)?.trim();
      if (text != null && text.isNotEmpty) {
        await store.say(
          feedback.id,
          from: 'user',
          text: text,
          question: _asClaudeAskedIt(prompt),
        );
      }
    }
  }

  /// A question as listed under /questions, as Claude would say it.
  static String _asClaudeAskedIt(Map<String, dynamic> prompt) {
    final String question = prompt.text('question')!;
    final int requestStart = question.indexOf('\n\n');
    final Object? header = prompt['header'];
    if ((header != 'Permission' && header != 'Plan') || requestStart < 0) {
      return question;
    }
    final String opening = header == 'Plan'
        ? 'Proposed this plan:'
        : 'Asked for permission:';
    return '$opening${question.substring(requestStart)}';
  }

  Future<List<Map<String, dynamic>>> _allServed() async {
    final FeedbackBays bays = await _bays();
    final FeedbackQueue queue = FeedbackQueue(
      bays,
      updateHoldReason: await _campaigns.updateHoldReason(),
    );
    return [
      for (final feedback in bays.all)
        feedback.served(
          bays: bays,
          queueBlock: queue.blockedOn[feedback.id],
          queuePosition: queue.positions[feedback.id],
          updateTurn: queue.updateTurns[feedback.id],
        ),
    ];
  }

  Future<FeedbackBays> _bays() async => FeedbackBays(
    all: await store.all(),
    now: now(),
    promptedAt: _questions.promptedAt,
  );

  Future<Map<String, dynamic>?> _servedWithId(String id) async =>
      (await _allServed()).firstWhereOrNull((item) => item['id'] == id);

  Future<Map<String, dynamic>> _list(Map<String, String> query) async {
    final String status = query['status'] ?? 'open';
    final String? app = query['app'];
    final String resolved = FeedbackStatus.resolved.name;
    return {
      'feedback': [
        for (final item in await _allServed())
          if ((app == null || app.isEmpty || item['app'] == app) &&
              (status == 'all' ||
                  (status == resolved) == (item['status'] == resolved)))
            item,
      ],
    };
  }

  /// The id [joining] may become one work with, which [other] asks for.
  static String _checkedJoin(
    StoredFeedback joining,
    StoredFeedback? other,
    List<StoredFeedback> all,
  ) {
    Never refuse(String reason) => throw FeedbackRefusal(409, reason);
    if (other == null) refuse('No feedback to work it with');
    if (other.id == joining.id) {
      refuse('An item cannot be worked as one with itself');
    }
    if (joining.isResolved || other.isResolved) {
      refuse('Both items must be unresolved');
    }
    if (other.currentRound.blockers.isNotEmpty) {
      refuse('${other.id} is blocked, so nobody would do the work: unblock it');
    }
    final Map<String, dynamic>? otherJoint = other.currentRound.joint;
    if (otherJoint != null) {
      refuse(
        '${other.id} is itself worked with ${otherJoint['withId']}: join that one',
      );
    }
    if (all.joinedTo(joining.id).isNotEmpty) {
      refuse('Others are worked as one with it: split them first');
    }
    if (joining.currentRound.shipment != null ||
        other.currentRound.shipment != null) {
      refuse('The factory already has one of them');
    }
    if (joining.openReview != null) {
      refuse('It waits for the user to answer its review');
    }
    if (joining.isDesignFirst &&
        joining.designFirstStep != DesignFirstStep.ship) {
      refuse(
        "Its designs are the user's to pick, so it needs a session of its own",
      );
    }
    return other.id;
  }

  /// What a session shows the user, checked and kept with feedback [id].
  Future<void> _askReview(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? kind = body['kind'];
    final Object? question = body['question'];
    final Object context = body['context'] ?? '';
    final Object? options = body['options'];
    final Object? pictures = body['pictures'];
    final FeedbackReviewKind? reviewKind = FeedbackReviewKind.values
        .asNameMap()[kind];
    if (reviewKind == null || !_isText(question) || context is! String) {
      throw const FeedbackRefusal(
        400,
        'A review needs a kind (design or build) and a question',
      );
    }
    if (options is! List ||
        !options.every((option) => option is Map && _isText(option['label'])) ||
        pictures is! List ||
        !pictures.every((picture) => picture is Map)) {
      throw const FeedbackRefusal(
        400,
        'A review needs options with labels, and a pictures list',
      );
    }
    final Set<Object?> labels = {
      for (final option in options) (option as Map)['label'],
    };
    if (reviewKind == FeedbackReviewKind.design &&
        (labels.length != designCount ||
            pictures.length != designCount ||
            !pictures.every(
              (picture) => labels.remove((picture as Map)['option']),
            ))) {
      throw const FeedbackRefusal(
        400,
        'A design review needs $designCount designs with different names, and one picture of each',
      );
    }
    if (reviewKind == FeedbackReviewKind.build &&
        !labels.contains(shipItAnswer)) {
      throw const FeedbackRefusal(
        400,
        'A build review needs the option "$shipItAnswer"',
      );
    }
    final List<PictureForReview> shown = _checkedPictures(pictures);
    if (feedback.isResolved) {
      throw const FeedbackRefusal(409, 'Already resolved');
    }
    if (!feedback.isDesignFirst) {
      throw const FeedbackRefusal(
        409,
        'The user did not ask to see designs first',
      );
    }
    if (reviewKind == FeedbackReviewKind.build &&
        feedback.designReview?['answeredAt'] == null) {
      throw const FeedbackRefusal(409, 'The user has not picked a design yet');
    }
    await store.askReview(
      feedback.id,
      reviewKind.name,
      question: question as String,
      context: context,
      options: [
        for (final option in options.cast<Map<String, dynamic>>())
          {
            'label': option['label'],
            'description': option['description'] ?? '',
          },
      ],
      pictures: shown,
    );
  }

  static List<PictureForReview> _checkedPictures(List<dynamic> pictures) => [
    for (final picture in pictures.cast<Map<String, dynamic>>())
      if ((picture['label'], _bytesOfBase64(picture['data']))
          case (final String label, final Uint8List bytes)
          when _isText(label) && _imageType(bytes) != null)
        PictureForReview(
          label: label,
          bytes: bytes,
          option: picture['option'] as String?,
        )
      else
        throw const FeedbackRefusal(
          400,
          'Each picture needs a label and a PNG or JPEG',
        ),
  ];

  /// The feedback with this id whose review the user has yet to answer.
  Future<StoredFeedback?> _inReview(String id) async {
    final StoredFeedback? feedback = await store.find(id);
    return feedback?.openReview != null ? feedback : null;
  }

  Future<List<Map<String, dynamic>>> _allQuestions() async {
    final List<StoredFeedback> all = await store.all();
    final DateTime time = now();
    final List<Map<String, dynamic>> open = [
      ..._questions.open(),
      for (final feedback in all) ?feedback.openSessionQuestion,
      for (final feedback in all)
        if (feedback.openReview != null) feedback.reviewQuestion,
      for (final feedback in all)
        if (feedback.openRouting(time) != null) feedback.routingQuestion,
    ];
    mergeSort(
      open,
      compare: (a, b) => a.text('askedAt')!.compareTo(b.text('askedAt')!),
    );
    return open;
  }

  Future<Uint8List?> _questionPicture(String sessionId, int index) async {
    final StoredFeedback? feedback = await _inReview(sessionId);
    if (feedback == null) {
      return await store.questionPicture(sessionId, index) ??
          _questions.picture(sessionId, index);
    }
    final List<Map<String, dynamic>> pictures = feedback.openReview!.objects(
      'pictures',
    );
    return index < pictures.length
        ? store.picture(sessionId, pictures[index].text('file')!)
        : null;
  }

  Future<Map<String, dynamic>> _answerQuestion(
    String sessionId,
    Object? questionId,
    Map<String, dynamic> answers,
  ) async {
    final StoredFeedback? reviewed = await _inReview(sessionId);
    if (reviewed != null) {
      final String? answer =
          (answers[reviewed.openReview!['question']] as String?)?.trim();
      if (answer == null || answer.isEmpty) {
        throw const FeedbackRefusal(400, 'The answer is empty');
      }
      if (await store.answerReview(sessionId, questionId, answer)) {
        _arrivals.note();
        return {'ok': true};
      }
    }
    final StoredFeedback? unrouted = await store.find(sessionId);
    if (unrouted != null && unrouted.openRouting(now()) != null) {
      final Map<String, dynamic> asked = unrouted.routingQuestion
          .objects('questions')
          .single;
      final String question = asked.text('question')!;
      final String? answer = (answers[question] as String?)?.trim();
      if (answer == null ||
          !asked
              .objects('options')
              .any((option) => option['label'] == answer)) {
        throw const FeedbackRefusal(400, 'Choose one of the options');
      }
      if (await store.answerRouting(sessionId, questionId, answer, question)) {
        _arrivals.note();
        return {'ok': true};
      }
    }
    final Map<String, dynamic>? question = (await _allQuestions())
        .firstWhereOrNull((open) => open['sessionId'] == sessionId);
    final bool isOnItem = await store.answerQuestion(
      sessionId,
      questionId,
      answers,
    );
    if (!isOnItem && !_questions.answer(sessionId, questionId, answers)) {
      throw const FeedbackRefusal(409, 'That question is no longer open');
    }
    await _keepAnswers(question!, answers);
    if (isOnItem) _arrivals.note();
    return {'ok': true};
  }

  /// The reply to a request under /questions, or null when there is no such
  /// route.
  Future<Map<String, dynamic>?> _questionReply(HttpRequest request) async {
    final String path = request.uri.path;
    if (request.method == 'GET' && path == '/questions') {
      return {'questions': await _allQuestions()};
    }
    final RegExpMatch? match = _questionPath.firstMatch(path);
    if (match == null) return null;
    final String sessionId = match.group(1)!;
    final bool isAnswer = match.group(2) != null;
    final String? pictureIndex = match.group(3);
    if (pictureIndex != null) {
      if (request.method != 'PUT') return null;
      final Uint8List bytes = _bytesOfBase64(
        (await _readJson(request))['data'],
      );
      if (_imageType(bytes) == null) {
        throw const FeedbackRefusal(400, 'A picture must be a PNG or JPEG');
      }
      final int index = int.parse(pictureIndex);
      if (!await store.keepQuestionPicture(sessionId, index, bytes) &&
          !_questions.keepPicture(sessionId, index, bytes)) {
        throw const FeedbackRefusal(404, 'No such picture');
      }
      return {'ok': true};
    }
    if (request.method == 'PUT' && !isAnswer) {
      final Map<String, dynamic> asked = await _readJson(request);
      final Object? prompts = asked['questions'];
      if (asked['id'] is! String ||
          prompts is! List ||
          prompts.isEmpty ||
          !prompts.every((prompt) => prompt is Map)) {
        throw const FeedbackRefusal(
          400,
          'A question needs an id and a questions list',
        );
      }
      // A permission prompt is about a command, not about the feedback.
      final bool isAboutItsWork = !const [
        'Permission',
        'Plan',
      ].contains((prompts.first as Map)['header']);
      if (isAboutItsWork) {
        final String questionId = asked.text('id')!;
        final bool isNew =
            !_questions.holds(sessionId, questionId) &&
            !await store.hasKeptQuestion(sessionId, questionId);
        if (isNew) {
          await store.reopenForQuestion(
            asked.text('claudeSession') ?? sessionId,
          );
        }
        final Map<String, dynamic>? kept = await store.keepQuestion(
          sessionId,
          asked,
        );
        // Its bay is free while it asks.
        if (isNew) _arrivals.note();
        if (kept != null) return kept;
      }
      return _questions.keep(sessionId, asked);
    }
    if (request.method == 'POST' && isAnswer) {
      final Map<String, dynamic> body = await _readJson(request);
      final Object? answers = body['answers'];
      if (answers is! Map<String, dynamic> ||
          answers.values.any((text) => text is! String)) {
        throw const FeedbackRefusal(
          400,
          'answers must map each question to text',
        );
      }
      return _answerQuestion(sessionId, body['id'], answers);
    }
    if (request.method == 'DELETE' && !isAnswer) {
      _questions.withdraw(sessionId);
      if (request.uri.queryParameters['isSessionOver'] == 'true') {
        return {'ok': true, 'isKept': await store.outlastsSession(sessionId)};
      }
      await store.withdrawQuestion(sessionId);
      return {'ok': true};
    }
    return null;
  }

  /// What both shipping and resolving say was done.
  static _SaidResolution _checkedResolution(
    Map<String, dynamic> body,
    StoredFeedback feedback,
  ) {
    final Object? resolution = body['resolution'];
    final Object? changeSummary = body['changeSummary'];
    final Object? quote = body['preApprovalQuote'];
    if (resolution is! String || resolution.trim().isEmpty) {
      throw const FeedbackRefusal(400, 'resolution must say what was done');
    }
    if (changeSummary != null &&
        (changeSummary is! String ||
            changeSummary.trim().isEmpty ||
            changeSummary.trim().length > _maxChangeSummaryLength)) {
      throw const FeedbackRefusal(
        400,
        'changeSummary must be one sentence of at most $_maxChangeSummaryLength characters',
      );
    }
    if (quote != null &&
        (quote is! String || !feedback.isInWordsOfUser(quote))) {
      throw const FeedbackRefusal(
        409,
        'preApprovalQuote must be words from the user\'s answer to the designs, or from a follow-up they sent since it was last resolved',
      );
    }
    return _SaidResolution(
      resolution: resolution.trim(),
      changeSummary: (changeSummary as String?)?.trim(),
      preApprovalQuote: (quote as String?)?.trim(),
    );
  }

  static void _checkApproved(StoredFeedback feedback, _SaidResolution said) {
    // What was resolved before, also when a question reopened it, was approved
    // or needed no approval.
    if (feedback.isResolved || feedback.currentRound.earlierResult != null) {
      return;
    }
    final String? reason = feedback.reasonNotApproved(
      isQuotingUser: said.preApprovalQuote != null,
    );
    if (reason != null) throw FeedbackRefusal(409, reason);
  }

  static bool _isChanges(Object? changes) {
    if (changes is! Map) return false;
    final Object? commits = changes['commits'];
    final Object? repos = changes['repos'];
    return commits is List &&
        commits.every(
          (run) =>
              run is Map &&
              [run['repo'], run['base'], run['head']].every((v) => v is String),
        ) &&
        changes['commitCount'] is int &&
        repos is List &&
        repos.every(
          (one) => one is Map && one['repo'] is String && one['diff'] is String,
        );
  }

  Future<void> _answer(HttpRequest request) async {
    final String path = request.uri.path;
    final String method = request.method;
    if (method == 'GET' && path == '/health') {
      return _sendJson(request, {'ok': true});
    }
    _requirePassword(request);
    if (path.startsWith(MacLinkHttp.relayedPathStart)) {
      return macRelay.relay(request);
    }
    if (method == 'GET' && path == MacLinkHttp.linkPath) {
      return WebSocketTransformer.isUpgradeRequest(request)
          ? macRelay.connect(request)
          : _sendJson(request, macRelay.status);
    }
    final Map<String, String> query = request.uri.queryParameters;
    if (method == 'GET' && path == '/feedback') {
      return _sendJson(request, await _list(query));
    }
    if (method == 'GET' && path == '/next') {
      final FeedbackBays bays = await _bays();
      final StoredFeedback? next = FeedbackQueue(
        bays,
        updateHoldReason: await _campaigns.updateHoldReason(),
      ).next;
      return _sendJson(request, {'feedback': next?.served(bays: bays)});
    }
    if (method == 'GET' && path == '/bay-stints') {
      final DateTime? since = DateTime.tryParse(query['since'] ?? '');
      if (since == null) {
        throw const FeedbackRefusal(400, 'since must be a time');
      }
      return _sendJson(request, {
        'stints': [
          for (final stint in (await _bays()).stintsSince(since))
            stint.toJson(),
        ],
      });
    }
    if (method == 'GET' && path == '/arrivals') {
      return _sendJson(request, {
        'arrivals': await _arrivals.since(query['after'], arrivalHold),
      });
    }

    if (path == '/campaigns' && method == 'GET') {
      return _sendJson(request, await _campaigns.served());
    }
    if (path == '/campaigns/repos' && method == 'PUT') {
      await _campaigns.noteRepos((await _readJson(request))['repos']);
      return _sendJson(request, {'ok': true});
    }
    if (path == '/campaigns/clearance' && method == 'PUT') {
      final Object? reason = (await _readJson(request))['reason'];
      if (reason != null && reason is! String) {
        throw const FeedbackRefusal(400, 'reason must be text');
      }
      await _campaigns.clear(reason as String?);
      return _sendJson(request, {'ok': true});
    }
    if (_campaignPath.firstMatch(path) case final campaignPath?) {
      return _sendJson(request, await _answerCampaign(request, campaignPath));
    }

    if (path == '/dashboard-snapshot') {
      if (method == 'PUT') {
        final Map<String, dynamic> report = await _readJson(request);
        await store.saveDashboardSnapshot(report);
        await _dropEndedDismissals(report);
        return _sendJson(request, {
          'phoneAlertsProblem': await deliverPhoneAlerts(),
        });
      }
      if (method == 'GET') {
        return _sendJson(request, {'report': await _dashboardCopy()});
      }
    }
    if (path == '/dashboard-look' && (method == 'GET' || method == 'PUT')) {
      final DateTime? mark = method == 'PUT'
          ? await _dashboardLooks.look(now())
          : await _dashboardLooks.markAt(now());
      return _sendJson(request, {'mark': mark?.toUtc().toIso8601String()});
    }
    if (path == '/dashboard-dismissals') {
      if (method == 'PUT') await _changeDismissals(await _readJson(request));
      return _sendJson(request, {
        'dismissals': [
          for (final dismissal in await _dismissals.all()) dismissal.toJson(),
        ],
      });
    }
    if (path == '/phone-alerts') {
      if (method == 'PUT') await _changePhoneAlerts(await _readJson(request));
      return _sendJson(request, {
        'muted': [
          for (final kind in await _phoneAlerts.mutedKinds()) kind.name,
        ],
      });
    }

    final RegExpMatch? questionPicture = _questionPath.firstMatch(path);
    if (method == 'GET' && questionPicture?.group(3) != null) {
      final Uint8List? bytes = await _questionPicture(
        questionPicture!.group(1)!,
        int.parse(questionPicture.group(3)!),
      );
      if (bytes == null) throw const FeedbackRefusal(404, 'No such picture');
      return _sendBytes(request, bytes, _imageType(bytes));
    }

    final Map<String, dynamic>? reply = await _questionReply(request);
    if (reply != null) return _sendJson(request, reply);

    if (method == 'POST' && path == '/flaky-tests') {
      return _sendJson(request, await _receiveFlakyTests(request));
    }

    if (_followUpPath.firstMatch(path) case final followUp?) {
      final String id = followUp.group(1)!;
      final String messageId = followUp.group(2)!;
      if (method == 'PUT') {
        return _sendJson(
          request,
          await _receiveFollowUp(request, id, messageId),
        );
      }
      if (method == 'DELETE') {
        return _sendJson(request, await _unsendFollowUp(id, messageId));
      }
    }

    if (_picturePath.firstMatch(path) case final picture?
        when method == 'GET') {
      final Uint8List? bytes = await store.picture(
        picture.group(1)!,
        picture.group(2)!,
      );
      if (bytes == null) throw const FeedbackRefusal(404, 'No such picture');
      return _sendBytes(request, bytes, _imageType(bytes));
    }

    final RegExpMatch? match = _feedbackPath.firstMatch(path);
    if (match == null) throw const FeedbackRefusal(404, 'Not found');
    final String id = match.group(1)!;
    final String part = match.group(2) ?? '';
    if (method == 'PUT' && part.isEmpty) {
      return _sendJson(request, await _receive(request, id));
    }
    if (method == 'PUT' && part == 'message') {
      return _sendJson(request, await _edit(request, id));
    }
    if (method == 'GET') return _answerReading(request, id, part);
    if (method != 'POST') throw const FeedbackRefusal(404, 'Not found');
    if (part == 'hand-over') {
      return _sendJson(request, await _receiveHandedOver(request, id));
    }
    await _act(request, id, part);
    return _sendJson(request, await _servedWithId(id) ?? const {});
  }

  /// Reads or changes the campaign the path names. A change answers with all of
  /// them, as they then stand.
  Future<Map<String, dynamic>> _answerCampaign(
    HttpRequest request,
    RegExpMatch path,
  ) async {
    final String id = path.group(1)!;
    final String? part = path.group(2);
    final String? repo = path.group(3);
    final String? winId = path.group(4);
    final bool isTakingOff = path.group(5) != null;
    if (request.method == 'GET') {
      if (winId != null && !isTakingOff) return _campaigns.servedWin(id, winId);
      if (repo != null && part == 'lists') {
        return _campaigns.servedList(id, repo);
      }
      throw const FeedbackRefusal(404, 'Not found');
    }
    if (winId != null) {
      if (request.method != 'POST' || !isTakingOff) {
        throw const FeedbackRefusal(404, 'Not found');
      }
      final Object? reason = (await _readJson(request))['reason'];
      await _campaigns.takeOff(
        id,
        winId,
        reason: reason is String && reason.trim().isNotEmpty
            ? reason.trim()
            : null,
      );
      return _campaigns.served();
    }
    switch ((request.method, part, repo)) {
      case ('PUT', null, null):
        await _campaigns.save(id, await _readJson(request));
      case ('DELETE', null, null):
        await _campaigns.delete(id);
      case ('POST', 'request-run', null):
        await _campaigns.requestRun(id);
      case ('POST', 'run', null):
        await _campaigns.run(id, await _readJson(request));
      case ('POST', 'file', null):
        await _campaigns.file(id, await _readJson(request));
      default:
        throw const FeedbackRefusal(404, 'Not found');
    }
    // The Mac acts on every one of these.
    _arrivals.note();
    return _campaigns.served();
  }

  Future<void> _answerReading(
    HttpRequest request,
    String id,
    String part,
  ) async {
    if (part == 'before-screenshot' || part == 'after-screenshot') {
      final String moment = part.split('-').first;
      final Uint8List? screenshot = await store.fixScreenshotOf(id, moment);
      if (screenshot == null) {
        throw FeedbackRefusal(404, 'No $moment screenshot for $id');
      }
      return _sendBytes(request, screenshot, 'image/png');
    }
    if (part == 'screenshot' || part == 'marked-screenshot') {
      final Uint8List? screenshot = part == 'screenshot'
          ? await store.screenshotOf(id)
          : await store.markedScreenshotOf(id);
      if (screenshot == null) {
        throw FeedbackRefusal(404, 'No screenshot for $id');
      }
      return _sendBytes(request, screenshot, 'image/png');
    }
    if (!const ['', 'work', 'changes'].contains(part)) {
      throw const FeedbackRefusal(404, 'Not found');
    }
    final StoredFeedback? feedback = await store.find(id);
    if (feedback == null) throw FeedbackRefusal(404, 'No feedback $id');
    // Asked for one item at a time: the diaries of everything ever resolved
    // would swell the list the apps poll.
    if (part == 'work') {
      return _sendJson(request, {
        'sessions': [
          for (final session in feedback.pastSessions(feedback.statusAt(now())))
            {
              'startedAt': session.startedAt,
              'progress': ?(session.progress == null
                  ? null
                  : SessionProgressRecord(session.progress!).served()),
            },
        ],
      });
    }
    if (part == 'changes') {
      final Uint8List? changes = await store.changesOf(id);
      if (changes == null) {
        throw FeedbackRefusal(404, 'No changes kept for $id');
      }
      return _sendBytes(request, changes, 'application/json');
    }
    return _sendJson(request, await _servedWithId(id) ?? const {});
  }

  /// Does what `POST /feedback/<id>/<action>` asks.
  Future<void> _act(HttpRequest request, String id, String action) async {
    if (!const [
      'starting',
      'start',
      'route-question',
      'never-began',
      'hand-back',
      'progress',
      'said-summary',
      'plan',
      'stop',
      'stopped',
      'interrupt',
      'interrupted',
      'ship',
      'landed',
      'stalled',
      'send-back',
      'resolve',
      'review',
      'read',
      'conversation',
      'changes',
      'join',
      'split',
      'block',
      'unblock',
      'urgent',
      'bump',
      'resume-bumped',
      'give-bay',
      'resume-answered',
      'wins',
    ].contains(action)) {
      throw const FeedbackRefusal(404, 'Not found');
    }
    final StoredFeedback? feedback = await store.find(id);
    if (feedback == null) throw FeedbackRefusal(404, 'No feedback $id');
    final List<String> openBlockerIds = feedback.currentRound.openBlockerIds;
    if (openBlockerIds.isNotEmpty &&
        const [
          'starting',
          'start',
          'join',
          'review',
          'ship',
        ].contains(action)) {
      throw FeedbackRefusal(
        409,
        'It is blocked on ${openBlockerIds.join(', ')}: unblock it first',
      );
    }
    switch (action) {
      case 'starting':
        await store.noteStarting(id);
      case 'start':
        await _start(request, feedback);
      case 'route-question':
        await _routeQuestion(request, feedback);
      case 'never-began':
        await store.neverBegan(id);
      case 'hand-back':
        if (feedback.openSession?.hasJoined != true) {
          throw const FeedbackRefusal(
            409,
            'Only feedback given to a session already at work can be handed back',
          );
        }
        await store.handBack(id);
        _arrivals.note();
      case 'join':
        await _join(request, feedback);
      case 'split':
        await _split(request, feedback);
      case 'block':
        await _block(request, feedback);
      case 'unblock':
        final Object? onId = (await _readJson(request))['onId'];
        if (openBlockerIds.isEmpty) {
          throw const FeedbackRefusal(409, 'It is not blocked');
        }
        if (onId != null && !openBlockerIds.contains(onId)) {
          throw FeedbackRefusal(409, 'It is not blocked on $onId');
        }
        await store.unblock(id, onId: onId as String?);
        _arrivals.note();
      case 'urgent':
        final Object? isUrgent = (await _readJson(request))['urgent'];
        if (isUrgent is! bool) {
          throw const FeedbackRefusal(400, 'urgent must be true or false');
        }
        if (feedback.isResolved) {
          throw const FeedbackRefusal(409, 'Already resolved');
        }
        await store.setUrgent(id, isUrgent: isUrgent);
        _arrivals.note();
      case 'bump':
        final Object? forId = (await _readJson(request))['forId'];
        if (!_isText(forId)) {
          throw const FeedbackRefusal(400, 'forId is required');
        }
        if (feedback.openSession?.claudeSession == null) {
          throw const FeedbackRefusal(409, 'No session on it can be stopped');
        }
        await store.bump(id, forId: forId as String);
      case 'resume-bumped':
        if (feedback.bumpedSession == null) {
          throw const FeedbackRefusal(409, 'No session was stopped on it');
        }
        await store.resumeBumped(id);
      case 'give-bay':
        if (!await store.giveBay(id)) {
          throw const FeedbackRefusal(409, 'No answer on it waits for a bay');
        }
        // Until then a hook may still bring it.
        Timer(SessionQuestion.hookTakesWithin, _arrivals.note);
      case 'resume-answered':
        if (!await store.resumeAnswered(id, now())) {
          throw const FeedbackRefusal(409, 'No answer waits to be brought');
        }
      case 'progress':
        await store.progress(id, _checkedProgress(await _readJson(request)));
        await _followCampaignUpdate(id);
      case 'said-summary':
        final Map<String, dynamic> body = await _readJson(request);
        final Object? at = body['at'];
        final Object? summary = body['summary'];
        if (at is! String || summary is! String) {
          throw const FeedbackRefusal(400, 'at and summary are required');
        }
        await store.summarizeSaid(id, at: at, summary: summary);
      case 'changes':
        final Map<String, dynamic> body = await _readJson(request);
        final Object? changes = body['changesSoFar'];
        if (!body.containsKey('changesSoFar') ||
            (changes != null && !_isChanges(changes))) {
          throw const FeedbackRefusal(
            400,
            'changesSoFar must be null, or commits, a commitCount, and repos of repo and diff',
          );
        }
        await store.keepChangesSoFar(id, changes as Map<String, dynamic>?);
      case 'plan':
        await _plan(request, feedback);
      case 'stop':
        if ((await _servedWithId(id))?['canStop'] != true) {
          throw const FeedbackRefusal(409, 'No session on it can be stopped');
        }
        await store.requestStop(id);
        _arrivals.note();
      case 'stopped':
        await store.stopped(id);
        await _campaigns.dropIfUnfinished(
          feedback,
          problem: feedback.passedUpdateTokenCap
              ? 'Stopped past ${Campaign.updateTokenCap ~/ 1000000}M tokens'
              : 'Its update was stopped',
        );
      case 'interrupt':
        if ((await _servedWithId(id))?['canInterrupt'] != true ||
            unreadFollowUpsIn(feedback.json).isEmpty) {
          throw const FeedbackRefusal(409, 'There is nothing to interrupt for');
        }
        await store.requestInterrupt(id);
        _arrivals.note();
      case 'interrupted':
        await store.interrupted(id);
      case 'read':
        final Object? messageIds = (await _readJson(request))['messageIds'];
        if (messageIds is! List) {
          throw const FeedbackRefusal(400, 'messageIds must be a list');
        }
        await store.read(id, messageIds);
      case 'conversation':
        await _keepSaid(request, id);
      case 'review':
        await _askReview(request, feedback);
      case 'wins':
        await _campaigns.report(feedback, await _readJson(request));
      case 'ship':
        await _ship(request, feedback);
      case 'landed':
        final Map<String, dynamic> body = await _readJson(request);
        final Object? outcome = body['outcome'];
        if (outcome is! Map<String, dynamic> || outcome['message'] is! String) {
          throw const FeedbackRefusal(
            400,
            'outcome must be what the release train said',
          );
        }
        await store.noteLanded(id, body['shipmentId'] as String?, outcome);
      case 'stalled':
        final Map<String, dynamic> body = await _readJson(request);
        await store.noteStall(
          id,
          body['shipmentId'] as String?,
          _checkedReason(body),
        );
      case 'send-back':
        final Map<String, dynamic> body = await _readJson(request);
        final String reason = _checkedReason(body);
        final Object? cause = body['cause'];
        if (cause != null && (cause is! String || cause.trim().isEmpty)) {
          throw const FeedbackRefusal(400, 'cause must be a few words');
        }
        await store.sendBack(
          id,
          body['shipmentId'] as String?,
          reason,
          cause: (cause as String?)?.trim(),
        );
        _arrivals.note();
      case 'resolve':
        await _resolve(request, feedback);
    }
  }

  /// Stops an update of a campaign's list whose session has used more than its
  /// tokens, and drops one whose session ended without reporting.
  Future<void> _followCampaignUpdate(String id) async {
    final StoredFeedback? feedback = await store.find(id);
    if (feedback == null || !feedback.isCampaignUpdate) return;
    if (feedback.statusAt(now()) == FeedbackStatus.stopped &&
        unreadFollowUpsIn(feedback.json).isEmpty) {
      await _campaigns.dropIfUnfinished(
        feedback,
        problem: 'Its session ended before it had a list',
      );
    } else if (feedback.passedUpdateTokenCap &&
        feedback.hasSessionUnderWay(now()) &&
        feedback.openSession?.stopRequestedAt == null) {
      await store.requestHold(id);
    } else {
      return;
    }
    _arrivals.note();
  }

  static String _checkedReason(Map<String, dynamic> body) {
    final Object? reason = body['reason'];
    if (reason is! String || reason.trim().isEmpty) {
      throw const FeedbackRefusal(400, 'reason must say what failed');
    }
    final String trimmed = reason.trim();
    return trimmed.length > _maxMessageLength
        ? trimmed.substring(0, _maxMessageLength)
        : trimmed;
  }

  static Map<String, dynamic> _checkedProgress(Map<String, dynamic> report) {
    final List<String> wrong = SessionProgressRecord.wrongFieldsOf(report);
    if (report['step'] is! String || wrong.isNotEmpty) {
      throw FeedbackRefusal(
        400,
        'Progress needs a step, and known fields: ${wrong.join(', ')}',
      );
    }
    return report;
  }

  Future<void> _start(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? claudeSession = body['claudeSession'];
    final Object? joinReason = body['joinReason'];
    if (claudeSession != null && claudeSession is! String) {
      throw const FeedbackRefusal(400, 'claudeSession must be text');
    }
    if (joinReason != null && joinReason is! String) {
      throw const FeedbackRefusal(400, 'joinReason must be text');
    }
    if (feedback.isResolved) {
      throw const FeedbackRefusal(409, 'Already resolved');
    }
    if (feedback.currentRound.joint != null) {
      throw const FeedbackRefusal(
        409,
        'It is worked as one with another item: split it first',
      );
    }
    if (feedback.openReview != null) {
      throw const FeedbackRefusal(
        409,
        'It waits for the user to answer its review',
      );
    }
    await store.start(
      feedback.id,
      claudeSession: claudeSession as String?,
      isIsolated: body['isIsolated'] == true,
      hasJoined: body['hasJoined'] == true,
      joinReason: joinReason as String?,
    );
  }

  Future<void> _routeQuestion(
    HttpRequest request,
    StoredFeedback feedback,
  ) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? reason = body['reason'];
    final Object? candidates = body['candidates'];
    if (!_isText(reason) ||
        candidates is! List ||
        !candidates.every(
          (one) =>
              one is Map &&
              _isText(one['claudeSession']) &&
              _isText(one['note']),
        )) {
      throw const FeedbackRefusal(
        400,
        'A routing question needs a reason, and candidates of claudeSession and note',
      );
    }
    if (feedback.currentRound.sessions.isNotEmpty ||
        feedback.currentRound.routing != null ||
        feedback.isResolved) {
      throw const FeedbackRefusal(
        409,
        'Only new feedback is asked about, once',
      );
    }
    final List<Map<String, dynamic>> options = FeedbackQuestions.routeOptions(
      candidates.cast<Map<String, dynamic>>(),
      await store.all(),
    );
    if (options.length < 2) {
      throw const FeedbackRefusal(409, 'No session is at work to choose');
    }
    await store.askRouting(
      feedback.id,
      reason: (reason as String).trim(),
      options: options,
    );
    _arrivals.note();
    // Silence decides it too, and whoever starts sessions is to hear of that.
    Timer(FeedbackStanding.answersRoutingWithin, _arrivals.note);
  }

  Future<void> _join(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? withId = body['withId'];
    final Object? reason = body['reason'];
    if (reason != null && reason is! String) {
      throw const FeedbackRefusal(400, 'reason must be text');
    }
    final StoredFeedback? other = withId is String
        ? await store.find(withId)
        : null;
    await store.join(
      feedback.id,
      _checkedJoin(feedback, other, await store.all()),
      (reason as String?)?.trim(),
    );
    _arrivals.note();
  }

  /// What `{ onId, reason }` of a request asks to wait for, from now on.
  StoredBlocker _decodeBlocker(Object? blocker) {
    if (blocker case {'onId': final String onId, 'reason': final String reason}
        when reason.trim().isNotEmpty) {
      return StoredBlocker({
        'onId': onId,
        'at': now().asServiceTime,
        'reason': reason.trim(),
      });
    }
    throw const FeedbackRefusal(
      400,
      'onId must name an item, and reason must say why it waits',
    );
  }

  Future<void> _block(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final StoredBlocker blocker = _decodeBlocker(body);
    Never refuse(String why) => throw FeedbackRefusal(409, why);
    if (feedback.isResolved) refuse('Already resolved');
    final Map<String, dynamic>? joint = feedback.currentRound.joint;
    if (joint != null) {
      refuse('It is worked as one with ${joint['withId']}: split it first');
    }
    if ((await store.all()).joinedTo(feedback.id).isNotEmpty) {
      refuse('Others are worked as one with it: split them first');
    }
    if (feedback.currentRound.shipment != null) {
      refuse('The factory already has it');
    }
    if (feedback.openReview != null) {
      refuse('It waits for the user to answer its review');
    }
    // Its session would go on with it, unaware.
    if (body['byUser'] == true && feedback.hasSessionUnderWay(now())) {
      refuse('A session is at work on it: stop it first');
    }
    await store.block(feedback.id, blocker);
    _arrivals.note();
  }

  Future<void> _split(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic>? joint = feedback.currentRound.joint;
    if (joint == null || feedback.isResolved) {
      throw const FeedbackRefusal(409, 'It is not worked as one with another');
    }
    final Map<String, dynamic> body = await _readJson(request);
    await store.split(feedback.id);
    final String withId = joint.text('withId')!;
    // The session at work on the other may hold this one's part already.
    if (body['byUser'] == true &&
        (await _servedWithId(withId))?['status'] ==
            FeedbackStatus.working.name) {
      final String about = feedback.summary ?? feedback.message;
      await store.followUp(
        withId,
        randomId(),
        at: DateTime.now().asServiceTime,
        text:
            'I split “${about.length > 120 ? about.substring(0, 120) : about}” (${feedback.id}) off: it gets a session of its own, so leave its part out of what you ship.',
      );
    }
    _arrivals.note();
  }

  Future<void> _plan(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? steps = body['steps'];
    final Object? done = body['done'];
    final Object? shortName = body['shortName'];
    if (shortName != null &&
        (shortName is! String ||
            shortName.trim().isEmpty ||
            shortName.trim().length > _maxShortNameLength)) {
      throw const FeedbackRefusal(
        400,
        'shortName must be a few words of at most $_maxShortNameLength characters',
      );
    }
    final Object? summary = body['summary'];
    if (summary != null &&
        (summary is! String ||
            summary.trim().isEmpty ||
            summary.trim().length > _maxSummaryLength)) {
      throw const FeedbackRefusal(
        400,
        'summary must be one sentence of at most $_maxSummaryLength characters',
      );
    }
    final Map<String, dynamic>? joint = feedback.currentRound.joint;
    if (joint != null) {
      throw FeedbackRefusal(
        409,
        'It is worked as one with ${joint['withId']}: report the plan there, naming this item on its steps',
      );
    }
    Map<String, dynamic> stepOf(Object? step) => step is String
        ? {'title': step}
        : {
            if (step is Map) ...{
              'title': ?step['title'],
              'item': ?step['item'],
            },
          };
    bool isStep(Object? step) {
      final Map<String, dynamic> parts = stepOf(step);
      final Object? title = parts['title'];
      return _isText(title) &&
          (title as String).length <= _maxPlanStepLength &&
          parts['item'] is String?;
    }

    if (steps != null &&
        (steps is! List ||
            steps.isEmpty ||
            steps.length > _maxPlanSteps ||
            !steps.every(isStep))) {
      throw const FeedbackRefusal(
        400,
        'steps must be 1 to $_maxPlanSteps short titles',
      );
    }
    final int most = steps == null ? _maxPlanSteps : (steps as List).length;
    if (done is! int || done < 0 || done > most) {
      throw const FeedbackRefusal(
        400,
        'done must count the steps finished, from the first',
      );
    }
    final bool isKept = await store.plan(
      feedback.id,
      steps: (steps as List?)?.map(stepOf).toList(),
      done: done,
      summary: (summary as String?)?.trim(),
      shortName: (shortName as String?)?.trim(),
    );
    if (!isKept) {
      throw const FeedbackRefusal(
        409,
        'done counts more steps than the plan has: send steps',
      );
    }
  }

  Future<void> _keepSaid(HttpRequest request, String id) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? from = body['from'];
    final Object? text = body['text'];
    final Object? question = body['question'];
    if ((from != 'user' && from != 'claude') || !_isText(text)) {
      throw const FeedbackRefusal(
        400,
        'A message needs from (user or claude) and text',
      );
    }
    if (question != null && (question is! String || from != 'user')) {
      throw const FeedbackRefusal(
        400,
        'question must be text that the user answered',
      );
    }
    final String said = (text as String).trim();
    await store.say(
      id,
      from: from as String,
      text: said.length > _maxMessageLength
          ? said.substring(0, _maxMessageLength)
          : said,
      question: question as String?,
    );
  }

  Future<void> _ship(HttpRequest request, StoredFeedback feedback) async {
    if (feedback.isCampaignUpdate) {
      throw const FeedbackRefusal(
        409,
        'This updates a list and changes no code. Call report_wins, then '
        'resolve_feedback',
      );
    }
    final Map<String, dynamic> body = await _readJson(request);
    final Object? apps = body['apps'];
    if (apps is! List ||
        !apps.every((app) => app is String && app.isNotEmpty)) {
      throw const FeedbackRefusal(400, 'apps must list project ids');
    }
    final said = _checkedResolution(body, feedback);
    final List<StoredFeedback> unshipped = [
      for (final other in (await store.all()).joinedTo(feedback.id))
        if (other.currentRound.shipment == null) other,
    ];
    if (unshipped.isNotEmpty) {
      throw FeedbackRefusal(
        409,
        'Ship what is joined to it first, or split it off: ${unshipped.map((other) => other.id).join(', ')}',
      );
    }
    _checkApproved(feedback, said);
    final Object screens = body['screenshots'] ?? const <Object>[];
    if (screens is! List ||
        screens.length > maxShippedScreens ||
        !screens.every((screen) => screen is Map)) {
      throw const FeedbackRefusal(
        400,
        'screenshots must list at most $maxShippedScreens pictures',
      );
    }
    await store.ship(
      feedback.id,
      apps: apps.cast<String>(),
      resolution: said.resolution,
      changeSummary: said.changeSummary,
      preApprovalQuote: said.preApprovalQuote,
      screenshots: _decodeFixScreenshots(body),
      screens: _checkedPictures(screens),
    );
    // The factory and the session starter both act on it.
    _arrivals.note();
  }

  Future<void> _resolve(HttpRequest request, StoredFeedback feedback) async {
    final Map<String, dynamic> body = await _readJson(request);
    final Object? changes = body['changes'];
    if (changes != null && !_isChanges(changes)) {
      throw const FeedbackRefusal(
        400,
        'changes needs commits, a commitCount, and repos of repo and diff',
      );
    }
    final said = _checkedResolution(body, feedback);
    final bool isDropped = body['isDropped'] == true;
    if (feedback.currentRound.shipment == null && !isDropped) {
      _checkApproved(feedback, said);
    }
    final bool hasUpdatedList = feedback.isCampaignUpdate && !isDropped;
    if (hasUpdatedList) {
      final String? hold = await _campaigns.resolveHold(feedback);
      if (hold != null) throw FeedbackRefusal(409, hold);
    }
    await store.resolve(
      feedback.id,
      said.resolution,
      shipmentId: body['shipmentId'] as String?,
      changeSummary: hasUpdatedList
          ? await _campaigns.resultCaption(feedback)
          : said.changeSummary,
      isDropped: isDropped,
      preApprovalQuote: said.preApprovalQuote,
      changes: changes as Map<String, dynamic>?,
      screenshots: _decodeFixScreenshots(body),
    );
  }
}

/// A checked account of what was done, trimmed.
class const _SaidResolution({
  required final String resolution,
  required final String? changeSummary,
  required final String? preApprovalQuote,
});
