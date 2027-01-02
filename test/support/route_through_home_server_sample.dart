import 'package:ethan_sync/ethan_sync.dart';
import 'package:workbench/phone/route_to_daemon.dart';

/// The phone's route, where nothing is really dialed: requests go to the
/// client's stand-in for the network, with `/mac` in front of their paths.
/// [answeringHosts] is asked on every probe; the default answers nowhere.
RouteThroughHomeServer sampleRouteThroughHomeServer({
  List<String> hosts = const ['home-server.test'],
  Set<String> Function()? answeringHosts,
}) => RouteThroughHomeServer(
  homeServer: BackendHostResolver(
    candidates: hosts,
    probePort: 3005,
    probe: _AnsweringHosts(answeringHosts ?? () => const {}),
  ),
  port: 3005,
  feedbackPassword: 'feedback password',
  daemonPassword: 'daemon password',
);

class _AnsweringHosts(final Set<String> Function() hosts) extends TcpProbe {
  @override
  Future<bool> isReachable(String host, int port, Duration timeout) async =>
      hosts().contains(host);
}
