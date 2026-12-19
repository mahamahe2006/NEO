import 'dart:async';
import 'dart:io';

/// Scans active IPv4 Wi-Fi/hotspot `/24` subnets on mobile devices to locate a
/// reachable NEO AI PHP backend listening on [port] even when the laptop's IP
/// address changes via DHCP.
Future<List<String>> discoverLocalLanPortCandidates({int port = 5000}) async {
  try {
    final List<NetworkInterface> interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );

    final Set<String> prefixes = <String>{};
    final Set<String> selfIps = <String>{};
    for (final NetworkInterface iface in interfaces) {
      for (final InternetAddress addr in iface.addresses) {
        final String ip = addr.address;
        if (ip.isEmpty || ip.startsWith('127.')) {
          continue;
        }
        selfIps.add(ip);
        final List<String> parts = ip.split('.');
        if (parts.length == 4) {
          prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
        }
      }
    }

    if (prefixes.isEmpty) {
      return const <String>[];
    }

    final List<String> probeIps = <String>[];
    for (final String prefix in prefixes.take(2)) {
      // Prioritize common router/hotspot host octets first before scanning rest.
      final List<int> orderedOctets = <int>[
        1,
        113,
        219,
        100,
        2,
        ...List<int>.generate(254, (int i) => i + 1),
      ];
      final Set<int> seen = <int>{};
      for (final int octet in orderedOctets) {
        if (!seen.add(octet)) {
          continue;
        }
        final String candidate = '$prefix.$octet';
        if (!selfIps.contains(candidate)) {
          probeIps.add(candidate);
        }
      }
    }

    final List<String> openUrls = <String>[];
    const int batchSize = 36;
    for (int i = 0; i < probeIps.length; i += batchSize) {
      final List<String> batch = probeIps.sublist(
        i,
        (i + batchSize) > probeIps.length ? probeIps.length : (i + batchSize),
      );
      await Future.wait(
        batch.map((String ip) async {
          try {
            final Socket socket = await Socket.connect(
              ip,
              port,
              timeout: const Duration(milliseconds: 380),
            );
            socket.destroy();
            openUrls.add('http://$ip:$port');
          } catch (_) {
            // Port closed or filtered on this LAN host.
          }
        }),
      );
      if (openUrls.isNotEmpty) {
        break;
      }
    }
    return openUrls;
  } catch (_) {
    return const <String>[];
  }
}
