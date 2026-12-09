import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../constants.dart';
import '../models/models.dart';
import 'ldx_frame.dart';
import 'ldx_part_store.dart';

/// LDX/1 发送端结果。
class LdxSendResult {
  const LdxSendResult({
    required this.accepted,
    required this.canceled,
    this.error,
  });

  final bool accepted;
  final bool canceled;
  final String? error;
}

/// LDX/1 长连接二进制帧发送控制器（支持断点续传、带内暂停/继续/取消、自动重连）。
class LdxTransferClient {
  LdxTransferClient({
    required this.host,
    required this.port,
    required this.transferId,
    required this.files,
    required this.identity,
    required this.localTransferPort,
    required this.onProgress,
    this.onStateChanged,
  });

  static const List<int> _retryDelaysMs = <int>[
    0,
    300,
    700,
    1200,
    1800,
    2600,
    3500,
    5000,
  ];
  static const int _maxZeroProgressRounds = 6;

  final String host;
  final int port;
  final String transferId;
  final List<TransferFileMeta> files;
  final LocalIdentity identity;
  final int localTransferPort;
  final void Function(
    int index,
    String fileName,
    int fileSent,
    int fileSize,
    int totalSent,
    int totalSize,
  ) onProgress;
  final void Function(TransferStatus status)? onStateChanged;

  bool _paused = false;
  bool _canceled = false;
  Socket? _activeSocket;
  Completer<void>? _resumeCompleter;
  Completer<void>? _backoffInterrupt;

  bool get isPaused => _paused;
  bool get isCanceled => _canceled;

  /// 带内暂停：向接收端发送 PAUSE 帧并停在当前位置，不销毁断点。
  void pause() {
    if (_paused || _canceled) return;
    _paused = true;
    _resumeCompleter = Completer<void>();
    _backoffInterrupt?.complete();
    _backoffInterrupt = null;
    try {
      _activeSocket?.add(LdxCodec.encode(LdxFrameType.pause));
    } catch (_) {}
    onStateChanged?.call(TransferStatus.paused);
  }

  /// 恢复传输：若连接存活则发 RESUME，否则自动重连从接收端偏移续传。
  void resume() {
    if (!_paused || _canceled) return;
    _paused = false;
    final c = _resumeCompleter;
    _resumeCompleter = null;
    if (c != null && !c.isCompleted) c.complete();
    try {
      _activeSocket?.add(LdxCodec.encode(LdxFrameType.resume));
    } catch (_) {}
    onStateChanged?.call(TransferStatus.transferring);
  }

  /// 立即取消：发送 CANCEL 帧、销毁连接并打断任何退避等待。
  void cancel() {
    if (_canceled) return;
    _canceled = true;
    _paused = false;
    final rc = _resumeCompleter;
    _resumeCompleter = null;
    if (rc != null && !rc.isCompleted) rc.complete();
    final bi = _backoffInterrupt;
    _backoffInterrupt = null;
    if (bi != null && !bi.isCompleted) bi.complete();
    try {
      _activeSocket?.add(LdxCodec.encode(
        LdxFrameType.cancel,
        jsonPayload: <String, dynamic>{'transferId': transferId},
      ));
      _activeSocket?.destroy();
    } catch (_) {}
    onStateChanged?.call(TransferStatus.canceled);
  }

  Future<LdxSendResult> run() async {
    final totalSize = files.fold<int>(0, (sum, f) => sum + f.size);
    final completed = <int>{};
    var zeroProgressRounds = 0;
    var retryIndex = 0;
    var lastTotalAcked = 0;

    while (!_canceled && completed.length < files.length) {
      if (_paused) {
        await _resumeCompleter?.future;
        if (_canceled) break;
      }

      if (retryIndex > 0) {
        final delayMs = _retryDelaysMs[
            retryIndex < _retryDelaysMs.length ? retryIndex : _retryDelaysMs.length - 1];
        if (delayMs > 0) {
          await _interruptibleSleep(Duration(milliseconds: delayMs));
          if (_canceled) break;
          if (_paused) continue;
        }
      }

      var progressedThisRound = false;
      Socket? socket;
      try {
        socket = await Socket.connect(
          host,
          port,
          timeout: const Duration(seconds: 15),
        );
        try {
          socket.setOption(SocketOption.tcpNoDelay, true);
        } catch (_) {}
        _activeSocket = socket;

        final reader = _LdxSocketReader(socket);

        // 1. HELLO / HELLO_ACK
        socket.add(LdxCodec.encode(
          LdxFrameType.hello,
          jsonPayload: <String, dynamic>{
            'proto': LanDropConstants.protocol,
            'deviceId': identity.id,
            'deviceName': identity.name,
            'platform': identity.platform,
            'appVersion': identity.appVersion,
            'port': localTransferPort,
          },
        ));
        final helloAck = await reader.nextFrame(const Duration(seconds: 15));
        if (helloAck.type != LdxFrameType.helloAck) {
          throw StateError('握手失败：收到帧 ${helloAck.type}');
        }

        // 2. OFFER / OFFER_RESULT
        onStateChanged?.call(TransferStatus.waiting);
        socket.add(LdxCodec.encode(
          LdxFrameType.offer,
          jsonPayload: <String, dynamic>{
            'transferId': transferId,
            'kind': files.length > 1 ? 'folder' : 'file',
            'totalSize': totalSize,
            'files': files.map((f) => f.toOfferJson()).toList(),
          },
        ));
        final offerRes = await reader.nextFrame(const Duration(seconds: 65));
        if (offerRes.type == LdxFrameType.error) {
          final msg = (offerRes.jsonPayload?['message'] ?? '协议错误').toString();
          final retryable = offerRes.jsonPayload?['retryable'] == true;
          if (!retryable) {
            return LdxSendResult(accepted: false, canceled: false, error: msg);
          }
          throw StateError(msg);
        }
        if (offerRes.type != LdxFrameType.offerResult) {
          throw StateError('意外帧类型：${offerRes.type}');
        }
        final accepted = offerRes.jsonPayload?['accept'] == true;
        if (!accepted) {
          return const LdxSendResult(accepted: false, canceled: false);
        }

        final rawOffsets = offerRes.jsonPayload?['offsets'];
        final offsets = List<int>.generate(files.length, (i) {
          if (rawOffsets is List && i < rawOffsets.length && rawOffsets[i] is num) {
            return (rawOffsets[i] as num).toInt();
          }
          return 0;
        });

        onStateChanged?.call(
          _paused ? TransferStatus.paused : TransferStatus.transferring,
        );

        var lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
        final fileAcked = List<int>.from(offsets);

        // 3. 逐文件发送（遵循接收端给出的偏移）
        for (var i = 0; i < files.length; i++) {
          if (_canceled) break;
          if (completed.contains(i)) continue;

          final fileMeta = files[i];
          final localPath = fileMeta.localPath;
          if (localPath == null) {
            return LdxSendResult(
              accepted: true,
              canceled: false,
              error: '缺少本地文件路径：${fileMeta.name}',
            );
          }
          final file = File(localPath);
          if (!file.existsSync()) {
            return LdxSendResult(
              accepted: true,
              canceled: false,
              error: '源文件不存在：${fileMeta.name}',
            );
          }

          var startOffset = offsets[i];
          if (startOffset > fileMeta.size) startOffset = 0;

          // FILE_BEGIN（带 64KiB SHA-256 衔接校验；若对端回 EOVERLAP 则自动从 0 重传）
          var beginAcked = false;
          var alreadyDone = false;
          for (var attempt = 0; attempt < 2 && !beginAcked; attempt++) {
            final overlap = startOffset > 0
                ? LdxPartStore.computeFileOverlapDigest(file, startOffset)
                : null;
            socket.add(LdxCodec.encode(
              LdxFrameType.fileBegin,
              jsonPayload: <String, dynamic>{
                'index': i,
                'offset': startOffset,
                if (overlap != null) 'overlap': overlap,
              },
            ));
            final resp = await reader.nextFrame(const Duration(seconds: 20));
            if (resp.type == LdxFrameType.fileDone &&
                resp.jsonPayload?['ok'] == true) {
              completed.add(i);
              fileAcked[i] = fileMeta.size;
              alreadyDone = true;
              beginAcked = true;
            } else if (resp.type == LdxFrameType.ack) {
              startOffset =
                  (resp.jsonPayload?['received'] as num?)?.toInt() ?? startOffset;
              fileAcked[i] = startOffset;
              beginAcked = true;
            } else if (resp.type == LdxFrameType.error &&
                resp.jsonPayload?['code'] == 'EOVERLAP' &&
                startOffset > 0) {
              // 衔接校验失败，按协议回退到 0 重传。
              startOffset = 0;
            } else {
              final msg =
                  (resp.jsonPayload?['message'] ?? 'FILE_BEGIN 失败').toString();
              final retryable = resp.jsonPayload?['retryable'] == true;
              if (!retryable && resp.jsonPayload?['code'] == 'ECANCELED') {
                return const LdxSendResult(accepted: true, canceled: true);
              }
              throw StateError(msg);
            }
          }
          if (alreadyDone) continue;

          // 流式发送 DATA 帧（每帧 1 MiB）
          final raf = file.openSync(mode: FileMode.read);
          try {
            var cursor = startOffset;
            raf.setPositionSync(cursor);

            while (cursor < fileMeta.size && !_canceled) {
              if (_paused) {
                // 等待恢复，期间响应对端的 ACK / ERROR / PING
                await _resumeCompleter?.future;
                if (_canceled) break;
                // 读取 RESUME 后的权威 ACK（若有）
                final maybeAck = reader.tryPopNow();
                if (maybeAck != null && maybeAck.type == LdxFrameType.ack) {
                  final ackPos = (maybeAck.jsonPayload?['received'] as num?)?.toInt();
                  if (ackPos != null && ackPos <= fileMeta.size) {
                    cursor = ackPos;
                    raf.setPositionSync(cursor);
                  }
                }
              }

              final toRead = (fileMeta.size - cursor) > LanDropConstants.ldxChunkSize
                  ? LanDropConstants.ldxChunkSize
                  : (fileMeta.size - cursor);
              final bytes = raf.readSync(toRead);
              if (bytes.isEmpty) {
                throw StateError('源文件提前结束：${fileMeta.name}');
              }

              socket.add(LdxCodec.encode(LdxFrameType.data, binaryPayload: bytes));
              await socket.flush();
              cursor += bytes.length;

              // 非阻塞消费对端发来的 ACK / ERROR / PING
              while (true) {
                final incoming = reader.tryPopNow();
                if (incoming == null) break;
                if (incoming.type == LdxFrameType.ack) {
                  final acked =
                      (incoming.jsonPayload?['received'] as num?)?.toInt();
                  if (acked != null) {
                    fileAcked[i] = acked;
                    final totalNow = fileAcked.fold<int>(0, (s, v) => s + v);
                    if (totalNow > lastTotalAcked) {
                      lastTotalAcked = totalNow;
                      progressedThisRound = true;
                    }
                  }
                } else if (incoming.type == LdxFrameType.ping) {
                  socket.add(LdxCodec.encode(
                    LdxFrameType.pong,
                    jsonPayload: <String, dynamic>{
                      't': incoming.jsonPayload?['t'] ??
                          DateTime.now().millisecondsSinceEpoch,
                    },
                  ));
                } else if (incoming.type == LdxFrameType.error) {
                  final code = (incoming.jsonPayload?['code'] ?? '').toString();
                  final msg =
                      (incoming.jsonPayload?['message'] ?? '对端错误').toString();
                  if (code == 'ECANCELED') {
                    return const LdxSendResult(accepted: true, canceled: true);
                  }
                  throw StateError(msg);
                }
              }

              final now = DateTime.now();
              if (now.difference(lastProgressEmit) >=
                      LanDropConstants.progressInterval ||
                  cursor >= fileMeta.size) {
                lastProgressEmit = now;
                final totalNow = fileAcked.fold<int>(0, (s, v) => s + v) -
                    fileAcked[i] +
                    cursor;
                onProgress(
                  i,
                  fileMeta.name,
                  cursor,
                  fileMeta.size,
                  totalNow,
                  totalSize,
                );
              }
            }
          } finally {
            raf.closeSync();
          }

          if (_canceled) break;

          // FILE_END -> 等待 FILE_DONE（忽略中间剩余 ACK）
          socket.add(LdxCodec.encode(
            LdxFrameType.fileEnd,
            jsonPayload: <String, dynamic>{'index': i},
          ));
          await socket.flush();

          while (true) {
            final frame = await reader.nextFrame(const Duration(seconds: 30));
            if (frame.type == LdxFrameType.ack) {
              continue;
            }
            if (frame.type == LdxFrameType.ping) {
              socket.add(LdxCodec.encode(
                LdxFrameType.pong,
                jsonPayload: <String, dynamic>{
                  't': frame.jsonPayload?['t'] ??
                      DateTime.now().millisecondsSinceEpoch,
                },
              ));
              continue;
            }
            if (frame.type == LdxFrameType.fileDone) {
              if (frame.jsonPayload?['ok'] == true) {
                completed.add(i);
                fileAcked[i] = fileMeta.size;
                progressedThisRound = true;
                final totalNow = fileAcked.fold<int>(0, (s, v) => s + v);
                onProgress(
                  i,
                  fileMeta.name,
                  fileMeta.size,
                  fileMeta.size,
                  totalNow,
                  totalSize,
                );
                break;
              }
              throw StateError(
                (frame.jsonPayload?['error'] ?? '文件未收齐').toString(),
              );
            }
            if (frame.type == LdxFrameType.error) {
              final code = (frame.jsonPayload?['code'] ?? '').toString();
              if (code == 'ECANCELED') {
                return const LdxSendResult(accepted: true, canceled: true);
              }
              throw StateError(
                (frame.jsonPayload?['message'] ?? '对端异常').toString(),
              );
            }
          }
        }
      } catch (e) {
        if (_canceled) {
          return const LdxSendResult(accepted: true, canceled: true);
        }
        if (progressedThisRound) {
          zeroProgressRounds = 0;
          retryIndex = 1;
        } else {
          zeroProgressRounds++;
          retryIndex++;
        }
        if (zeroProgressRounds >= _maxZeroProgressRounds) {
          return LdxSendResult(
            accepted: true,
            canceled: false,
            error: '多次重试无进展：$e',
          );
        }
      } finally {
        _activeSocket = null;
        try {
          socket?.destroy();
        } catch (_) {}
      }
    }

    if (_canceled) {
      return const LdxSendResult(accepted: true, canceled: true);
    }
    return const LdxSendResult(accepted: true, canceled: false);
  }

  Future<void> _interruptibleSleep(Duration duration) async {
    final completer = Completer<void>();
    _backoffInterrupt = completer;
    final timer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
    timer.cancel();
    if (_backoffInterrupt == completer) _backoffInterrupt = null;
  }
}

/// 将 Socket 字节流包装成按帧拉取的队列，兼顾阻塞等待与非阻塞消费。
class _LdxSocketReader {
  _LdxSocketReader(Socket socket) {
    socket.listen(
      (Uint8List chunk) {
        try {
          final frames = _parser.push(chunk);
          for (final frame in frames) {
            if (_waiters.isNotEmpty) {
              _waiters.removeAt(0).complete(frame);
            } else {
              _buffered.add(frame);
            }
          }
        } catch (e) {
          _failAll(e);
        }
      },
      onError: _failAll,
      onDone: () => _failAll(StateError('连接已关闭')),
      cancelOnError: true,
    );
  }

  final LdxFrameParser _parser = LdxFrameParser();
  final List<LdxFrame> _buffered = <LdxFrame>[];
  final List<Completer<LdxFrame>> _waiters = <Completer<LdxFrame>>[];
  Object? _closedError;

  LdxFrame? tryPopNow() {
    if (_buffered.isEmpty) return null;
    return _buffered.removeAt(0);
  }

  Future<LdxFrame> nextFrame(Duration timeout) {
    if (_buffered.isNotEmpty) {
      return Future<LdxFrame>.value(_buffered.removeAt(0));
    }
    if (_closedError != null) {
      return Future<LdxFrame>.error(_closedError!);
    }
    final completer = Completer<LdxFrame>();
    _waiters.add(completer);
    return completer.future.timeout(timeout);
  }

  void _failAll(Object error) {
    _closedError ??= error;
    while (_waiters.isNotEmpty) {
      final w = _waiters.removeAt(0);
      if (!w.isCompleted) w.completeError(error);
    }
  }
}
