import 'dart:convert';
import 'dart:typed_data';

/// LDX/1 协议异常，错误码与桌面端 ldxFrame.js 保持一致。
class LdxFrameException implements Exception {
  LdxFrameException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LdxFrameException($code): $message';
}

/// LDX/1 帧类型常量（与 desktop/src/main/ldxFrame.js 完全一致）。
class LdxFrameType {
  LdxFrameType._();

  static const int hello = 0x01;
  static const int helloAck = 0x02;
  static const int offer = 0x10;
  static const int offerResult = 0x11;
  static const int fileBegin = 0x20;
  static const int data = 0x21;
  static const int fileEnd = 0x22;
  static const int ack = 0x23;
  static const int fileDone = 0x24;
  static const int pause = 0x30;
  static const int resume = 0x31;
  static const int cancel = 0x32;
  static const int ping = 0x40;
  static const int pong = 0x41;
  static const int error = 0x50;
}

/// 解析后的 LDX/1 帧。
class LdxFrame {
  const LdxFrame({
    required this.type,
    required this.flags,
    this.jsonPayload,
    this.binaryPayload,
  });

  final int type;
  final int flags;
  final Map<String, dynamic>? jsonPayload;
  final Uint8List? binaryPayload;
}

/// LDX/1 编解码常量。
class LdxCodec {
  LdxCodec._();

  static const List<int> magic = <int>[0x4C, 0x44, 0x58, 0x31]; // 'LDX1'
  static const int version = 1;
  static const int headerSize = 12;
  static const int maxPayload = 8 * 1024 * 1024;

  /// 将控制帧（JSON）或数据帧（原始字节）编码为 12 字节帧头 + 负载。
  ///
  /// 帧头格式（小端序）：
  ///   0..3   MAGIC  'LDX1'
  ///   4      VER    u8
  ///   5      TYPE   u8
  ///   6..7   FLAGS  u16 LE
  ///   8..11  LENGTH u32 LE
  static Uint8List encode(
    int type, {
    Map<String, dynamic>? jsonPayload,
    Uint8List? binaryPayload,
    int flags = 0,
  }) {
    final Uint8List body;
    if (binaryPayload != null) {
      body = binaryPayload;
    } else if (jsonPayload != null) {
      body = Uint8List.fromList(utf8.encode(jsonEncode(jsonPayload)));
    } else {
      body = Uint8List(0);
    }

    if (body.length > maxPayload) {
      throw LdxFrameException(
        'ELDXFRAMESIZE',
        '帧过大：${body.length} > $maxPayload',
      );
    }

    final frame = Uint8List(headerSize + body.length);
    final header = ByteData.sublistView(frame, 0, headerSize);
    frame[0] = magic[0];
    frame[1] = magic[1];
    frame[2] = magic[2];
    frame[3] = magic[3];
    header.setUint8(4, version);
    header.setUint8(5, type);
    header.setUint16(6, flags, Endian.little);
    header.setUint32(8, body.length, Endian.little);
    if (body.isNotEmpty) {
      frame.setRange(headerSize, headerSize + body.length, body);
    }
    return frame;
  }
}

/// 增量式 TCP 流帧解析器：正确处理粘包与半包。
class LdxFrameParser {
  LdxFrameParser({this.maxPayload = LdxCodec.maxPayload});

  final int maxPayload;
  Uint8List _buffer = Uint8List(0);

  /// 尚未凑成完整帧的缓存字节数。
  int get pendingBytes => _buffer.length;

  /// 喂入一段 TCP 数据，返回本次可解析出的所有完整帧。
  List<LdxFrame> push(Uint8List chunk) {
    if (chunk.isEmpty) return const <LdxFrame>[];
    if (_buffer.isEmpty) {
      _buffer = chunk;
    } else {
      final merged = Uint8List(_buffer.length + chunk.length);
      merged.setRange(0, _buffer.length, _buffer);
      merged.setRange(_buffer.length, merged.length, chunk);
      _buffer = merged;
    }

    final frames = <LdxFrame>[];
    var offset = 0;

    while (_buffer.length - offset >= LdxCodec.headerSize) {
      if (_buffer[offset] != LdxCodec.magic[0] ||
          _buffer[offset + 1] != LdxCodec.magic[1] ||
          _buffer[offset + 2] != LdxCodec.magic[2] ||
          _buffer[offset + 3] != LdxCodec.magic[3]) {
        throw LdxFrameException('ELDXMAGIC', '帧头魔数不匹配，对端不是 ldx/1');
      }

      final header = ByteData.sublistView(
        _buffer,
        offset,
        offset + LdxCodec.headerSize,
      );
      final version = header.getUint8(4);
      if (version != LdxCodec.version) {
        throw LdxFrameException('ELDXVERSION', '不支持的 ldx 版本 $version');
      }

      final type = header.getUint8(5);
      final flags = header.getUint16(6, Endian.little);
      final length = header.getUint32(8, Endian.little);
      if (length > maxPayload) {
        throw LdxFrameException(
          'ELDXFRAMESIZE',
          '帧过大：$length > $maxPayload',
        );
      }

      final frameTotal = LdxCodec.headerSize + length;
      if (_buffer.length - offset < frameTotal) break;

      final payloadStart = offset + LdxCodec.headerSize;
      // 拷贝独立副本，避免异步落盘期间与后续缓冲共享内存。
      final rawPayload = Uint8List.fromList(
        _buffer.sublist(payloadStart, payloadStart + length),
      );
      offset += frameTotal;

      if (type == LdxFrameType.data) {
        frames.add(LdxFrame(
          type: type,
          flags: flags,
          binaryPayload: rawPayload,
        ));
      } else if (rawPayload.isEmpty) {
        frames.add(LdxFrame(
          type: type,
          flags: flags,
          jsonPayload: const <String, dynamic>{},
        ));
      } else {
        try {
          final decoded = jsonDecode(utf8.decode(rawPayload));
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('not a JSON object');
          }
          frames.add(LdxFrame(
            type: type,
            flags: flags,
            jsonPayload: decoded,
          ));
        } catch (_) {
          throw LdxFrameException('ELDXBADJSON', '控制帧 $type 的 JSON 无法解析');
        }
      }
    }

    if (offset > 0) {
      _buffer = offset == _buffer.length
          ? Uint8List(0)
          : Uint8List.fromList(_buffer.sublist(offset));
    }
    return frames;
  }
}
