import '../constants.dart';

enum PeerReachability {
  discovered,
  checking,
  reachable,
  unreachable,
}

class PeerDevice {
  PeerDevice({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.platform,
    this.ldxPort,
    this.capabilities = const <String>[],
    this.manual = false,
    this.reachability = PeerReachability.discovered,
    DateTime? lastSeen,
    DateTime? expiresAt,
  })  : lastSeen = lastSeen ?? DateTime.now(),
        expiresAt = expiresAt ?? DateTime.now().add(const Duration(seconds: 6));

  final String id;
  final String name;
  final String host;
  final int port;
  final String platform;
  final int? ldxPort;
  final List<String> capabilities;
  final bool manual;
  final PeerReachability reachability;
  final DateTime lastSeen;
  final DateTime? expiresAt;

  bool get isLocal => id == LanDropConstants.localPeerId;

  bool get supportsLdx =>
      capabilities.contains('ldx-stream-v1') && (ldxPort ?? 0) > 0;

  String get platformLabel {
    if (isLocal) return 'Local';
    switch (platform.toLowerCase()) {
      case 'darwin':
      case 'macos':
        return 'macOS';
      case 'win32':
      case 'windows':
        return 'Windows';
      case 'linux':
        return 'Linux';
      case 'ios':
        return 'iOS';
      case 'android':
        return 'Android';
      default:
        return platform.isEmpty ? 'Unknown OS' : platform;
    }
  }
}

class TransferFileMeta {
  const TransferFileMeta({
    required this.name,
    required this.size,
    this.localPath,
  });

  final String name;
  final int size;
  final String? localPath;

  Map<String, dynamic> toOfferJson() => <String, dynamic>{
        'name': name,
        'size': size,
      };

  factory TransferFileMeta.fromJson(Map<String, dynamic> json) {
    return TransferFileMeta(
      name: (json['name'] ?? '').toString(),
      size: (json['size'] is num) ? (json['size'] as num).toInt() : 0,
    );
  }
}

class IncomingOffer {
  const IncomingOffer({
    required this.transferId,
    required this.senderName,
    required this.kind,
    required this.totalSize,
    required this.files,
    required this.viaLdx,
  });

  final String transferId;
  final String senderName;
  final String kind;
  final int totalSize;
  final List<TransferFileMeta> files;
  final bool viaLdx;
}

enum TransferDirection { send, receive }

enum TransferStatus {
  queued,
  waiting,
  transferring,
  paused,
  completed,
  canceled,
  failed,
}

class ActiveTransfer {
  const ActiveTransfer({
    required this.transferId,
    required this.peerName,
    required this.direction,
    required this.totalSize,
    required this.transferredBytes,
    required this.fileCount,
    required this.currentFileName,
    required this.status,
    required this.viaLdx,
    this.bytesPerSecond = 0,
    this.etaSeconds,
    this.errorMessage,
  });

  final String transferId;
  final String peerName;
  final TransferDirection direction;
  final int totalSize;
  final int transferredBytes;
  final int fileCount;
  final String currentFileName;
  final TransferStatus status;
  final bool viaLdx;
  final double bytesPerSecond;
  final int? etaSeconds;
  final String? errorMessage;

  double get progress =>
      totalSize > 0 ? (transferredBytes / totalSize).clamp(0.0, 1.0) : 1.0;

  bool get isActive =>
      status == TransferStatus.queued ||
      status == TransferStatus.waiting ||
      status == TransferStatus.transferring ||
      status == TransferStatus.paused;

  ActiveTransfer copyWith({
    int? transferredBytes,
    String? currentFileName,
    TransferStatus? status,
    double? bytesPerSecond,
    int? etaSeconds,
    bool clearEta = false,
    String? errorMessage,
  }) {
    return ActiveTransfer(
      transferId: transferId,
      peerName: peerName,
      direction: direction,
      totalSize: totalSize,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      fileCount: fileCount,
      currentFileName: currentFileName ?? this.currentFileName,
      status: status ?? this.status,
      viaLdx: viaLdx,
      bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
      etaSeconds: clearEta ? null : (etaSeconds ?? this.etaSeconds),
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class TextMessageRecord {
  const TextMessageRecord({
    required this.id,
    required this.direction, // 'sent' | 'received' | 'self'
    required this.peerName,
    required this.text,
    required this.timestampMs,
  });

  final String id;
  final String direction;
  final String peerName;
  final String text;
  final int timestampMs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'direction': direction,
        'peerName': peerName,
        'text': text,
        'timestampMs': timestampMs,
      };

  factory TextMessageRecord.fromJson(Map<String, dynamic> json) {
    return TextMessageRecord(
      id: (json['id'] ?? '').toString(),
      direction: (json['direction'] ?? 'received').toString(),
      peerName: (json['peerName'] ?? 'Unknown Device').toString(),
      text: (json['text'] ?? '').toString(),
      timestampMs: (json['timestampMs'] is num)
          ? (json['timestampMs'] as num).toInt()
          : 0,
    );
  }
}

class FileHistoryRecord {
  const FileHistoryRecord({
    required this.id,
    required this.direction, // 'sent' | 'received' | 'self'
    required this.peerName,
    required this.fileName,
    required this.filePath,
    required this.size,
    required this.timestampMs,
  });

  final String id;
  final String direction;
  final String peerName;
  final String fileName;
  final String filePath;
  final int size;
  final int timestampMs;

  bool get isImage {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.heic');
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'direction': direction,
        'peerName': peerName,
        'fileName': fileName,
        'filePath': filePath,
        'size': size,
        'timestampMs': timestampMs,
      };

  factory FileHistoryRecord.fromJson(Map<String, dynamic> json) {
    return FileHistoryRecord(
      id: (json['id'] ?? '').toString(),
      direction: (json['direction'] ?? 'received').toString(),
      peerName: (json['peerName'] ?? 'Unknown Device').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      size: (json['size'] is num) ? (json['size'] as num).toInt() : 0,
      timestampMs: (json['timestampMs'] is num)
          ? (json['timestampMs'] as num).toInt()
          : 0,
    );
  }
}

class LocalIdentity {
  const LocalIdentity({
    required this.id,
    required this.name,
    required this.platform,
    required this.appVersion,
  });

  final String id;
  final String name;
  final String platform;
  final String appVersion;
}

/// 新消息（Inbox）统一内容类型。
enum IncomingItemType { text, image, file }

/// 新消息（Inbox）聚合时间线条目（零破坏现有 JSON 存储，直接投影入站消息与文件/图片）。
class IncomingFeedItem {
  const IncomingFeedItem({
    required this.id,
    required this.type,
    required this.peerName,
    required this.timestampMs,
    this.text = '',
    this.fileName = '',
    this.filePath = '',
    this.size = 0,
  });

  final String id;
  final IncomingItemType type;
  final String peerName;
  final int timestampMs;
  final String text;
  final String fileName;
  final String filePath;
  final int size;
}
