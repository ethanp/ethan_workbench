import 'package:ethan_utils/headless.dart';

/// Where the daemon listens on this Mac, and the password that commands it, from
/// `.env` (see `.env.example`).
int get serverPort => envIntOr('SERVER_PORT', 8787);

/// What clients send the daemon as `Authorization: Bearer ...`.
/// Empty/unset → middleware fails closed (no open access).
String get serverPassword => envStringOr('SERVER_PASSWORD', '');

/// Programs on this Mac reach the daemon on loopback.
String get loopbackServerBaseUrl => 'http://127.0.0.1:$serverPort';

/// Workbench's service on the home server, which relays to the daemon.
const homeServerServicePort = 3005;
