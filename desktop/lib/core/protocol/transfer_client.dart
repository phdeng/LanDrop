import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../constants.dart';
import '../models/models.dart';

/// `/whoami` 探测结果。
class WhoamiInfo {
  const WhoamiInfo({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.platform,
    required this.capabilities,
    this.ldxPort,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String platform;
  final List<String> capabilities;
  final int? ldxPort;

  bool get supportsLdx =>
      capabilities.contains('ldx-stream-v1') && (ldxPort ?? 0) > 0;
}

/// HTTP 控制面与兼容旧版文件传输客户端。
class TransferHttpClient {
  TransferHttpClient({
    required this.getIdentity,
    required this.getLocalTransferPort,
  });

  final LocalIdentity Function() getIdentity;
  final int Function() getLocalTransferPort;

  static const _uuid = Uuid();

  void _attachIdentityHeaders(HttpClientRequest req) {
    final id = getIdentity();
    req.headers.set('x-landrop-proto', LanDropConstants.protocol);
    req.headers.set('x-landrop-id', id.id);
    req.headers.set('x-landrop-name', Uri.encodeComponent(id.name));
    req.headers.set('x-landrop-port', getLocalTransferPort().toString());
    req.headers.set('x-landrop-platform', id.platform);
  }

  /// 探测目标设备的身份与能力（同时通过请求头让对端反向发现本机）。
  Future<WhoamiInfo?> probeWhoami(
    String host, {
    int port = LanDropConstants.transferPort,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .getUrl(Uri.parse('http://$host:$port/whoami'))
          .timeout(timeout);
      _attachIdentityHeaders(req);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != HttpStatus.ok) return null;
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic>) return null;
      if (data['proto'] != LanDropConstants.protocol) return null;
      final id = (data['id'] ?? '').toString();
      if (id.isEmpty) return null;

      final caps = (data['capabilities'] is List)
          ? (data['capabilities'] as List<dynamic>)
              .map((e) => e.toString())
              .toList()
          : const <String>[];
      final ldxPort =
          (data['ldxPort'] is num) ? (data['ldxPort'] as num).toInt() : null;
      final reportedPort =
          (data['port'] is num) ? (data['port'] as num).toInt() : port;

      return WhoamiInfo(
        id: id,
        name: (data['name'] ?? 'Unknown Device').toString(),
        host: host,
        port: reportedPort > 0 ? reportedPort : port,
        platform: (data['platform'] ?? 'unknown').toString(),
        capabilities: caps,
        ldxPort: ldxPort,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 发送文本/剪贴板消息（走控制面 POST /message，自带 messageId 去重）。
  Future<void> sendMessage({
    required PeerDevice peer,
    required String text,
  }) async {
    final id = getIdentity();
    final messageId = _uuid.v4();
    final payload = jsonEncode(<String, dynamic>{
      'proto': LanDropConstants.protocol,
      'senderId': id.id,
      'senderName': id.name,
      'messageId': messageId,
      'text': text,
    });

    final bodyBytes = utf8.encode(payload);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client
          .postUrl(Uri.parse('http://${peer.host}:${peer.port}/message'))
          .timeout(const Duration(seconds: 8));
      req.headers.contentType = ContentType.json;
      req.headers.contentLength = bodyBytes.length;
      req.add(bodyBytes);
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('发送失败 (HTTP ${res.statusCode})');
      }
      await res.drain<void>();
    } finally {
      client.close(force: true);
    }
  }

  /// 兼容旧版桌面端的 HTTP 文件发送（POST /offer + POST /upload/:id/:index）。
  Future<bool> sendFilesHttp({
    required PeerDevice peer,
    required String transferId,
    required List<TransferFileMeta> files,
    required void Function(
      int index,
      String fileName,
      int fileSent,
      int fileSize,
      int totalSent,
      int totalSize,
    ) onProgress,
    bool Function()? isCanceled,
  }) async {
    final id = getIdentity();
    final totalSize = files.fold<int>(0, (sum, f) => sum + f.size);
    final kind = files.length > 1 ? 'folder' : 'file';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      // 1. POST /offer 等待对方同意
      final offerBytes = utf8.encode(jsonEncode(<String, dynamic>{
        'proto': LanDropConstants.protocol,
        'transferId': transferId,
        'senderId': id.id,
        'senderName': id.name,
        'kind': kind,
        'totalSize': totalSize,
        'files': files.map((f) => f.toOfferJson()).toList(),
      }));
      final offerReq = await client
          .postUrl(Uri.parse('http://${peer.host}:${peer.port}/offer'))
          .timeout(const Duration(seconds: 10));
      offerReq.headers.contentType = ContentType.json;
      offerReq.headers.contentLength = offerBytes.length;
      offerReq.add(offerBytes);
      final offerRes =
          await offerReq.close().timeout(const Duration(seconds: 65));
      if (offerRes.statusCode != HttpStatus.ok) {
        throw HttpException('请求发送被拒 (HTTP ${offerRes.statusCode})');
      }
      final offerBody = await offerRes.transform(utf8.decoder).join();
      final offerJson = jsonDecode(offerBody) as Map<String, dynamic>;
      if (offerJson['accept'] != true) {
        return false;
      }

      // 2. 按序流式上传每个文件
      var totalSentBefore = 0;
      var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);

      for (var i = 0; i < files.length; i++) {
        if (isCanceled?.call() == true) {
          throw StateError('已取消');
        }
        final fileMeta = files[i];
        final localPath = fileMeta.localPath;
        if (localPath == null) {
          throw StateError('缺少本地文件路径：${fileMeta.name}');
        }
        final file = File(localPath);
        final uri = Uri.parse(
          'http://${peer.host}:${peer.port}/upload/${Uri.encodeComponent(transferId)}/$i',
        );
        final uploadReq = await client.postUrl(uri);
        uploadReq.headers.set(HttpHeaders.contentLengthHeader, fileMeta.size);

        var fileSent = 0;
        await for (final chunk in file.openRead()) {
          if (isCanceled?.call() == true) {
            uploadReq.abort();
            throw StateError('已取消');
          }
          uploadReq.add(chunk);
          await uploadReq.flush();
          fileSent += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastProgressAt) >=
                  LanDropConstants.progressInterval ||
              fileSent >= fileMeta.size) {
            lastProgressAt = now;
            onProgress(
              i,
              fileMeta.name,
              fileSent,
              fileMeta.size,
              totalSentBefore + fileSent,
              totalSize,
            );
          }
        }

        final uploadRes = await uploadReq.close();
        await uploadRes.drain<void>();
        if (uploadRes.statusCode != HttpStatus.ok) {
          throw HttpException('上传 ${fileMeta.name} 失败 (HTTP ${uploadRes.statusCode})');
        }
        totalSentBefore += fileMeta.size;
      }
      return true;
    } finally {
      client.close(force: true);
    }
  }
}
