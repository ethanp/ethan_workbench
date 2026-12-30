import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/build/build_requester.dart';
import 'package:workbench/phone/deploy_http_client.dart';

const String _home = 'mac.local';
const String _tailscale = 'mac.tailnet.test';

class _AnsweringHosts(final Set<String> hosts) extends TcpProbe {
  @override
  Future<bool> isReachable(String host, int port, Duration timeout) async =>
      hosts.contains(host);
}

void main() {
  final Set<String> answering = {};
  final List<String> requestedHosts = [];
  late DeployServerClient client;

  setUp(() {
    answering.clear();
    requestedHosts.clear();
    client = DeployServerClient(
      requestedBy: BuildRequester.iphoneApp,
      baseUrl: 'http://$_home:8787',
      tailscaleHost: _tailscale,
      macProbe: _AnsweringHosts(answering),
      httpClient: MockClient((request) async {
        requestedHosts.add(request.url.host);
        if (!answering.contains(request.url.host)) {
          throw http.ClientException(
            'SocketException: Failed host lookup',
            request.url,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  test('follows the Mac away from home and back', () async {
    answering.add(_tailscale);
    await client.checkHealth();
    await client.checkHealth();
    answering
      ..clear()
      ..add(_home);
    await client.checkHealth();

    expect(requestedHosts, [_home, _tailscale, _tailscale, _tailscale, _home]);
    expect(client.whyMacIsUnreachable.value, isNull);
  });

  test('a Mac at neither address is reported as not found', () async {
    await expectLater(
      client.checkHealth(),
      throwsA(
        isA<ServerUnreachableException>()
            .having(
              (error) => error.cause,
              'cause',
              ServerUnreachableCause.macNotFound,
            )
            .having((error) => error.triedTailscale, 'triedTailscale', isTrue),
      ),
    );
    expect(requestedHosts, [_home]);
  });
}
