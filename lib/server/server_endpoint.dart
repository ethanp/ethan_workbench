import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';

/// LAN deploy server address + shared password from `.env` (see `.env.example`).
String get serverHost => envStringOr('SERVER_HOST', 'localhost');

/// The Mac's Tailscale name, for reaching it away from home. Empty when unset.
String get macTailscaleHost => envStringOr('MAC_HOST_TAILSCALE', '');

int get serverPort => envIntOr('SERVER_PORT', 8787);

/// Shared password the iOS client sends as `Authorization: Bearer …`.
/// Empty/unset → middleware fails closed (no open LAN access).
String get serverPassword => envStringOr('SERVER_PASSWORD', '');

String get serverBaseUrl => 'http://$serverHost:$serverPort';

/// Agent / Mac-local CLI talks to the daemon on loopback, never a LAN host.
String get loopbackServerBaseUrl => 'http://127.0.0.1:$serverPort';

Future<String?> firstLanIpv4Address() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: false,
  );
  for (final networkInterface in interfaces) {
    for (final address in networkInterface.addresses) {
      if (address.isLoopback) continue;
      return address.address;
    }
  }
  return null;
}
