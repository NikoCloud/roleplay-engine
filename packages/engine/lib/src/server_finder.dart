import 'dart:async';
import 'dart:io';

import 'model_client.dart';

typedef FoundServer = ({Uri address, List<String> models});

/// Looks for model servers on the ports the common ones use.
class ServerFinder {
  ServerFinder({ModelClient? client, this.ports = _usualPorts})
    : _client = client ?? ModelClient();

  static const _usualPorts = [8080, 1234, 11434, 5000, 5001, 8000];

  final ModelClient _client;
  final List<int> ports;

  Future<List<FoundServer>> onThisDevice() => _search(['127.0.0.1']);

  /// Knocks on every address of the home network, so ask the user first.
  Future<List<FoundServer>> onLocalNetwork() async {
    final networks = <String>{};
    for (final card in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      for (final ip in card.addresses) {
        // Tailnet addresses (100.x) aren't neighbours, so skip them.
        if (isPrivateHost(ip.address) && ip.rawAddress[0] != 100) {
          networks.add(ip.address.substring(0, ip.address.lastIndexOf('.')));
        }
      }
    }
    return _search([
      for (final network in networks.take(2))
        for (var i = 1; i < 255; i++) '$network.$i',
    ]);
  }

  Future<List<FoundServer>> _search(List<String> hosts) async {
    final targets = [
      for (final port in ports)
        for (final host in hosts) (host, port),
    ];
    final found = <FoundServer>[];
    var next = 0;
    Future<void> worker() async {
      while (next < targets.length) {
        final (host, port) = targets[next++];
        try {
          final socket = await Socket.connect(
            host,
            port,
            timeout: const Duration(milliseconds: 500),
          );
          socket.destroy();
          found.add(
            await _client.connect(
              'http://$host:$port',
              timeout: const Duration(seconds: 3),
            ),
          );
        } on SocketException {
          // Nothing there.
        } on ModelException {
          // Something there, but not a model we can use without help.
        }
      }
    }

    await Future.wait([for (var i = 0; i < 96; i++) worker()]);
    return found;
  }
}
