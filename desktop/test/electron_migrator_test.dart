import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:landrop_desktop/core/models/models.dart';
import 'package:landrop_desktop/core/storage/electron_migrator.dart';
import 'package:path/path.dart' as p;

void main() {
  test('ElectronMigrator 解析原 Electron 配置、文本历史与文件/截图历史并去重合并', () {
    final tmp = Directory.systemTemp.createTempSync('landrop_elec_mig_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    File(p.join(tmp.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'deviceId': 'elec-device-123',
      'deviceName': 'Timon-MacBook-Air',
      'downloadDir': p.join(tmp.path, 'Downloads'),
      'autoAccept': true,
      'maxConcurrentTransfers': 16,
      'openAtLogin': true,
      'screenshotShortcutEnabled': false,
    }));

    File(p.join(tmp.path, 'messages.json')).writeAsStringSync(jsonEncode([
      {'dir': 'recv', 'name': 'com-work-pc', 'text': 'older msg', 'at': 1000},
      {'dir': 'sent', 'name': 'com-work-pc', 'text': 'newer msg', 'at': 2000},
      {'dir': 'self', 'name': 'Timon-MacBook-Air', 'text': 'self note', 'at': 1500},
    ]));

    File(p.join(tmp.path, 'content-history.json')).writeAsStringSync(jsonEncode([
      {
        'id': 'f-1',
        'direction': 'recv',
        'peerName': 'com-work-pc',
        'name': 'report.pdf',
        'path': '/tmp/report.pdf',
        'size': 1024,
        'kind': 'file',
        'at': 1100,
      },
      {
        'id': 'img-1',
        'direction': 'self',
        'peerName': 'Timon-MacBook-Air',
        'name': 'shot.png',
        'path': '/tmp/history-media/shot.png',
        'size': 2048,
        'kind': 'screenshot',
        'archived': true,
        'at': 2200,
      },
    ]));

    final snap = ElectronMigrator.detectAndRead(overrideDir: tmp.path);
    expect(snap, isNotNull);
    expect(snap!.deviceId, 'elec-device-123');
    expect(snap.deviceName, 'Timon-MacBook-Air');
    expect(snap.autoAccept, isTrue);
    expect(snap.maxConcurrentTransfers, 16);
    expect(snap.openAtLogin, isTrue);
    expect(snap.screenshotShortcutEnabled, isFalse);

    // 文本历史应转为倒序，且 recv -> received
    expect(snap.messages.length, 3);
    expect(snap.messages[0].text, 'newer msg');
    expect(snap.messages[0].direction, 'sent');
    expect(snap.messages[1].direction, 'self');
    expect(snap.messages[2].text, 'older msg');
    expect(snap.messages[2].direction, 'received');

    // 文件与截图历史应转为倒序，保留路径与 ID
    expect(snap.fileHistory.length, 2);
    expect(snap.fileHistory[0].id, 'img-1');
    expect(snap.fileHistory[0].isImage, isTrue);
    expect(snap.fileHistory[1].id, 'f-1');
    expect(snap.fileHistory[1].direction, 'received');

    // 去重合并验证
    final mergedMsgs = ElectronMigrator.mergeMessages(
      existing: const <TextMessageRecord>[
        TextMessageRecord(
          id: 'dup',
          direction: 'sent',
          peerName: 'com-work-pc',
          text: 'newer msg',
          timestampMs: 2000,
        ),
        TextMessageRecord(
          id: 'brand-new',
          direction: 'received',
          peerName: 'Android',
          text: 'latest',
          timestampMs: 3000,
        ),
      ],
      imported: snap.messages,
    );
    expect(mergedMsgs.length, 4);
    expect(mergedMsgs.first.text, 'latest');

    final mergedFiles = ElectronMigrator.mergeFileHistory(
      existing: <FileHistoryRecord>[snap.fileHistory.first],
      imported: snap.fileHistory,
    );
    expect(mergedFiles.length, 2);
  });
}
