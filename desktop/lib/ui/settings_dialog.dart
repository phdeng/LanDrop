import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/desktop/desktop_integration.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 液态玻璃设置弹窗（1:1 覆蓋 Electron 桌面端全部配置项 + 深浅色三档主题切换）。
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.controller.identity.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (_, __) {
        final c = widget.controller;
        final shortcutHint = Platform.isMacOS ? 'Cmd + Shift + X' : 'Ctrl + Shift + X';

        return Dialog(
          child: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '设置',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '本机身份、外观主题与桌面系统集成',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                        ],
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    '本机名称',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _nameController,
                          maxLength: 40,
                          decoration: InputDecoration(
                            counterText: '',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          await c.updateDeviceName(_nameController.text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('本机名称已更新并广播')),
                            );
                          }
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '外观主题',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  LiquidSegmentedControl(
                    labels: const <String>['跟随系统', '浅色', '深色'],
                    selectedIndex: switch (c.themeMode) {
                      ThemeMode.system => 0,
                      ThemeMode.light => 1,
                      ThemeMode.dark => 2,
                    },
                    onChanged: (idx) {
                      c.setThemeMode(switch (idx) {
                        1 => ThemeMode.light,
                        2 => ThemeMode.dark,
                        _ => ThemeMode.system,
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '接收目录',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          c.downloadDir,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.mutedText(context),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            DesktopIntegration.openPath(c.downloadDir),
                        child: const Text('打开'),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final picked =
                              await FilePicker.platform.getDirectoryPath();
                          if (picked != null && picked.isNotEmpty) {
                            await c.setDownloadDir(picked);
                          }
                        },
                        child: const Text('更改'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('自动接收文件与图片'),
                    subtitle: const Text('收到传输不再弹窗确认，直接保存到接收目录'),
                    value: c.autoAccept,
                    onChanged: c.setAutoAccept,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('开机自动启动'),
                    subtitle: const Text('登录系统后自动启动，随时接收局域网文件'),
                    value: c.openAtLogin,
                    onChanged: c.setOpenAtLogin,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('全局快捷键截图 ($shortcutHint)'),
                    subtitle: const Text('按下快捷键立即区域截图并保存到本机'),
                    value: c.screenshotShortcutEnabled,
                    onChanged: c.setScreenshotShortcutEnabled,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      const Text(
                        '最大并发传输数',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${c.maxConcurrent}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    min: 1,
                    max: LanDropConstants.maxConcurrentTransfers.toDouble(),
                    divisions: LanDropConstants.maxConcurrentTransfers - 1,
                    value: c.maxConcurrent.toDouble(),
                    onChanged: (v) => c.setMaxConcurrent(v.round()),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
