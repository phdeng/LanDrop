/// 全局协议常量，与 desktop/src/main/constants.js 保持严格一致。
class LanDropConstants {
  LanDropConstants._();

  /// UDP 广播发现端口。
  static const int discoveryPort = 45671;

  /// HTTP 控制面与兼容文件传输优先端口。
  static const int transferPort = 45672;

  /// ldx/1 长连接二进制数据面优先端口。
  static const int ldxPort = 45673;

  /// IPv4 全局广播地址。
  static const String broadcastAddr = '255.255.255.255';

  /// 协议版本标识（硬过滤，禁止修改，分流一律走 capabilities）。
  static const String protocol = 'lan-drop/1';

  /// 当前客户端版本号。
  static const String appVersion = '2.0.1';

  /// 本机通告的能力列表，与桌面端保持对齐。
  static const List<String> capabilities = <String>[
    'message-dedupe-v1',
    'idempotent-offer-v1',
    'atomic-upload-v1',
    'ldx-stream-v1',
  ];

  /// 广播/剪枝周期（毫秒）。
  static const Duration announceInterval = Duration(seconds: 2);

  /// UDP 广播发现超时（毫秒）。
  static const Duration peerTimeout = Duration(seconds: 6);

  /// 主动扫描 / HTTP 嗅探发现保活时间。
  static const Duration activePeerTtl = Duration(seconds: 30);

  /// 接收方确认 Offer 超时。
  static const Duration offerTimeout = Duration(seconds: 60);

  /// 进度回调节流间隔（与桌面端 80ms 对齐）。
  static const Duration progressInterval = Duration(milliseconds: 80);

  /// LDX/1 单 DATA 帧最大字节数（1 MiB）。
  static const int ldxChunkSize = 1024 * 1024;

  /// LDX/1 续传衔接校验窗口（64 KiB，必须与桌面端 OVERLAP_WINDOW 一致）。
  static const int ldxOverlapWindow = 64 * 1024;

  /// LDX/1 ACK 触发字节间隔（4 MiB）。
  static const int ldxAckBytes = 4 * 1024 * 1024;

  /// LDX/1 ACK 触发时间间隔（200ms）。
  static const Duration ldxAckInterval = Duration(milliseconds: 200);

  /// LDX/1 Socket 空闲判定超时（60s，触发断连重连而非直接失败）。
  static const Duration ldxSocketIdleTimeout = Duration(seconds: 60);

  /// LDX/1 Offer 决策缓存有效期（10 分钟）。
  static const Duration decisionCacheTtl = Duration(minutes: 10);
}
