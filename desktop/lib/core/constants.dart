/// 全局协议常量，与原 Electron 桌面端及移动端保持严格一致。
class LanDropConstants {
  LanDropConstants._();

  static const int discoveryPort = 45671;
  static const int transferPort = 45672;
  static const int ldxPort = 45673;
  static const String broadcastAddr = '255.255.255.255';
  static const String protocol = 'lan-drop/1';
  static const String appVersion = '2.0.0';

  /// 「本机」虚拟设备 ID：选中它时内容直接落盘本地，不经过网络。
  static const String localPeerId = '__local__';

  /// 并发传输数上限与默认值（与 Electron 桌面端保持一致）。
  static const int maxConcurrentTransfers = 32;
  static const int defaultConcurrentTransfers = 10;

  static const List<String> capabilities = <String>[
    'message-dedupe-v1',
    'idempotent-offer-v1',
    'atomic-upload-v1',
    'ldx-stream-v1',
  ];

  static const Duration announceInterval = Duration(seconds: 2);
  static const Duration peerTimeout = Duration(seconds: 6);
  static const Duration activePeerTtl = Duration(seconds: 30);
  static const Duration offerTimeout = Duration(seconds: 60);
  static const Duration progressInterval = Duration(milliseconds: 80);

  static const int ldxChunkSize = 1024 * 1024;
  static const int ldxOverlapWindow = 64 * 1024;
  static const int ldxAckBytes = 4 * 1024 * 1024;
  static const Duration ldxAckInterval = Duration(milliseconds: 200);
  static const Duration ldxSocketIdleTimeout = Duration(seconds: 60);
  static const Duration decisionCacheTtl = Duration(minutes: 10);
}
