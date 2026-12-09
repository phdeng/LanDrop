import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../constants.dart';
import '../models/models.dart';

/// 过滤虚拟网卡、VPN 隧道和容器网桥，规则与桌面端 discovery.js 对齐。
final RegExp _virtualInterfacePattern = RegExp(
  r'(^|\b)(awdl|llw|utun|tun|tap|bridge|br|veth|vmenet|docker|virbr|vmnet|vethernet|hyper-v|wsl|virtualbox|vmware|tailscale|zerotier|wireguard|wintun|clash|vpn|loopback|bluetooth|isatap|teredo|pdp_ip|rmnet)(\b|\d|\s|[-_(])',
  caseSensitive: false,
);

bool isPrivateIpv4(String address) {
  final parts = address.split('.');
  if (parts.length != 4) return false;
  final nums = parts.map(int.tryParse).toList();
  if (nums.any((n) => n == null || n < 0 || n > 255)) return false;
  final a = nums[0]!;
  final b = nums[1]!;
  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  return false;
}

/// 获取本机局域网 IPv4 地址列表（优先物理 Wi-Fi 网卡与 192.168.x.x）。
Future<List<String>> listLocalLanIpv4s() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
      includeLoopback: false,
    );
    final physical = <String>[];
    final fallback = <String>[];
    for (final iface in interfaces) {
      final isVirtual = _virtualInterfacePattern.hasMatch(iface.name);
      for (final addr in iface.addresses) {
        if (!isPrivateIpv4(addr.address)) continue;
        if (isVirtual) {
          fallback.add(addr.address);
        } else {
          physical.add(addr.address);
        }
      }
    }
    final selected = physical.isNotEmpty ? physical : fallback;
    selected.sort((a, b) {
      int score(String ip) =>
          ip.startsWith('192.168.') ? 2 : (ip.startsWith('10.') ? 1 : 0);
      return score(b).compareTo(score(a));
    });
    return selected.toSet().toList();
  } catch (_) {
    return const <String>[];
  }
}

/// 由本机局域网 IP 推导定向广播地址（按 /24 计算，兼容移动平台拿不到 netmask 的情况）。
Future<List<String>> computeBroadcastTargets() async {
  final targets = <String>{LanDropConstants.broadcastAddr};
  final ips = await listLocalLanIpv4s();
  for (final ip in ips) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
  }
  return targets.toList();
}

/// 生成同网段 /24 待探测主机列表（排除本机自身）。
Future<List<String>> listSubnetProbeHosts() async {
  final ips = await listLocalLanIpv4s();
  final selfSet = ips.toSet();
  final hosts = <String>{};
  for (final ip in ips) {
    final parts = ip.split('.');
    if (parts.length != 4) continue;
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    for (var i = 1; i <= 254; i++) {
      final candidate = '$prefix.$i';
      if (!selfSet.contains(candidate)) {
        hosts.add(candidate);
      }
    }
  }
  return hosts.toList();
}

/// UDP 45671 局域网设备发现服务（与桌面端 discovery.js 双向互通）。
class DiscoveryService {
  DiscoveryService({
    required this.getIdentity,
    required this.getTransferPort,
    required this.onPeersChanged,
  });

  final LocalIdentity Function() getIdentity;
  final int Function() getTransferPort;
  final void Function(List<PeerDevice> peers) onPeersChanged;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  Timer? _pruneTimer;
  final Map<String, PeerDevice> _peers = <String, PeerDevice>{};

  List<PeerDevice> get peers => _sortedPeers();

  Future<void> start() async {
    if (_socket != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        LanDropConstants.discoveryPort,
        reuseAddress: true,
        reusePort: Platform.isIOS || Platform.isMacOS,
      );
      socket.broadcastEnabled = true;
      _socket = socket;
      socket.listen(
        (event) {
          if (event == RawSocketEvent.read) {
            final datagram = socket.receive();
            if (datagram != null) _onDatagram(datagram);
          }
        },
        onError: (_) {
          // 移动端切换 Wi-Fi 时可能短暂抛错，保留服务等待恢复。
        },
      );
    } catch (_) {
      // 若 iOS 未获 Multicast Entitlement 或端口受限，仍允许走主动探测与手动 IP。
    }

    await announceNow();
    _announceTimer = Timer.periodic(
      LanDropConstants.announceInterval,
      (_) => unawaited(announceNow()),
    );
    _pruneTimer = Timer.periodic(
      LanDropConstants.announceInterval,
      (_) => _pruneExpired(),
    );
  }

  Future<void> stop({bool sendBye = true}) async {
    _announceTimer?.cancel();
    _announceTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    if (sendBye) {
      await _sendPacket('bye');
    }
    _socket?.close();
    _socket = null;
  }

  Future<void> announceNow() => _sendPacket('announce');

  Future<void> _sendPacket(String type) async {
    final socket = _socket;
    final port = getTransferPort();
    if (socket == null || port <= 0) return;

    final id = getIdentity();
    final payload = utf8.encode(jsonEncode(<String, dynamic>{
      'proto': LanDropConstants.protocol,
      'type': type,
      'id': id.id,
      'name': id.name,
      'port': port,
      'platform': id.platform,
    }));

    final targets = await computeBroadcastTargets();
    for (final addr in targets) {
      try {
        socket.send(
          payload,
          InternetAddress(addr),
          LanDropConstants.discoveryPort,
        );
      } catch (_) {
        // 个别网卡无路由时忽略。
      }
    }
  }

  void _onDatagram(Datagram datagram) {
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map<String, dynamic>) return;
      data = decoded;
    } catch (_) {
      return;
    }

    final selfId = getIdentity().id;
    if (data['proto'] != LanDropConstants.protocol) return;
    final peerId = (data['id'] ?? '').toString();
    if (peerId.isEmpty || peerId == selfId) return;

    final type = (data['type'] ?? '').toString();
    if (type == 'bye') {
      final existing = _peers[peerId];
      if (existing != null && !existing.manual) {
        _peers.remove(peerId);
        _emit();
      }
      return;
    }
    if (type != 'announce') return;

    final port = (data['port'] is num) ? (data['port'] as num).toInt() : 0;
    if (port <= 0 || port > 65535) return;

    // 永远使用报文真实来源 IP，不信任对端自报地址。
    final host = datagram.address.address;
    final name = (data['name'] ?? 'Unknown Device').toString().trim();
    final platform = (data['platform'] ?? 'unknown').toString();

    upsertPeer(
      id: peerId,
      name: name.isEmpty ? 'Unknown Device' : name,
      host: host,
      port: port,
      platform: platform,
      ttl: LanDropConstants.peerTimeout,
    );
  }

  /// 统一更新对端记录（来自 UDP 广播、/whoami 探测、入站嗅探或手动输入 IP）。
  void upsertPeer({
    required String id,
    required String name,
    required String host,
    required int port,
    required String platform,
    int? ldxPort,
    List<String>? capabilities,
    Duration? ttl,
    bool manual = false,
    PeerReachability? reachability,
  }) {
    if (id.isEmpty || id == getIdentity().id) return;
    final now = DateTime.now();
    final prev = _peers[id];
    final isManual = manual || (prev?.manual ?? false);
    final endpointChanged =
        prev != null && (prev.host != host || prev.port != port);

    DateTime? nextExpires;
    if (isManual) {
      nextExpires = null;
    } else {
      final candidate = now.add(ttl ?? LanDropConstants.peerTimeout);
      if (prev?.expiresAt != null && prev!.expiresAt!.isAfter(candidate)) {
        nextExpires = prev.expiresAt;
      } else {
        nextExpires = candidate;
      }
    }

    final nextReachability = reachability ??
        (endpointChanged
            ? PeerReachability.discovered
            : (prev?.reachability ?? PeerReachability.discovered));

    final updated = PeerDevice(
      id: id,
      name: name,
      host: host,
      port: port,
      platform: platform,
      ldxPort: ldxPort ?? (endpointChanged ? null : prev?.ldxPort),
      capabilities: capabilities ??
          (endpointChanged ? const <String>[] : (prev?.capabilities ?? const <String>[])),
      manual: isManual,
      reachability: nextReachability,
      lastSeen: now,
      expiresAt: nextExpires,
    );

    final visibleChanged = prev == null ||
        prev.name != updated.name ||
        prev.host != updated.host ||
        prev.port != updated.port ||
        prev.platform != updated.platform ||
        prev.manual != updated.manual ||
        prev.reachability != updated.reachability ||
        prev.ldxPort != updated.ldxPort;

    _peers[id] = updated;
    if (visibleChanged) _emit();
  }

  void removePeer(String id) {
    if (_peers.remove(id) != null) _emit();
  }

  void _pruneExpired() {
    final now = DateTime.now();
    final removed = <String>[];
    for (final entry in _peers.entries) {
      final exp = entry.value.expiresAt;
      if (exp != null && now.isAfter(exp)) {
        removed.add(entry.key);
      }
    }
    if (removed.isNotEmpty) {
      for (final id in removed) {
        _peers.remove(id);
      }
      _emit();
    }
  }

  List<PeerDevice> _sortedPeers() {
    final list = _peers.values.toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  void _emit() => onPeersChanged(_sortedPeers());
}
