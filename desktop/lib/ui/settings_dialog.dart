import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/desktop/desktop_integration.dart';
import '../l10n/app_strings.dart';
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
        final s = context.s;
        final shortcutHint = Platform.isMacOS ? 'Cmd + Shift + X' : 'Ctrl + Shift + X';

        return Dialog(
          child: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            s.settings,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.t(
                              '本机身份、外观主题、界面语言与桌面系统集成',
                              '本機身份、外觀主題、介面語言與桌面系統整合',
                              'Device identity, appearance, language & desktop integration',
                            ),
                            style: const TextStyle(fontSize: 12.5, color: Colors.grey),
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
                  Text(
                    s.t('本机名称', '本機名稱', 'Device Name'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
                              SnackBar(
                                content: Text(
                                  s.t(
                                    '本机名称已更新并广播',
                                    '本機名稱已更新並廣播',
                                    'Device name updated and announced',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                        child: Text(s.save),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    s.t('外观主题', '外觀主題', 'Appearance'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  LiquidSegmentedControl(
                    labels: <String>[s.followSystem, s.themeLight, s.themeDark],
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
                  Text(
                    s.language,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  LiquidSegmentedControl(
                    labels: <String>[s.followSystem, '简体中文', '繁體中文', 'English'],
                    selectedIndex: switch (c.language) {
                      AppLanguage.system => 0,
                      AppLanguage.zhHans => 1,
                      AppLanguage.zhHant => 2,
                      AppLanguage.en => 3,
                    },
                    onChanged: (idx) {
                      c.setLanguage(switch (idx) {
                        1 => AppLanguage.zhHans,
                        2 => AppLanguage.zhHant,
                        3 => AppLanguage.en,
                        _ => AppLanguage.system,
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    s.t('接收目录', '接收目錄', 'Download Folder'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
                        child: Text(s.open),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final picked =
                              await FilePicker.platform.getDirectoryPath();
                          if (picked != null && picked.isNotEmpty) {
                            await c.setDownloadDir(picked);
                          }
                        },
                        child: Text(s.change),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      s.t('自动接收文件与图片', '自動接收檔案與圖片', 'Auto-Accept Files & Images'),
                    ),
                    subtitle: Text(
                      s.t(
                        '收到传输不再弹窗确认，直接保存到接收目录',
                        '收到傳輸不再彈窗確認，直接儲存到接收目錄',
                        'Save incoming transfers automatically without confirmation',
                      ),
                    ),
                    value: c.autoAccept,
                    onChanged: c.setAutoAccept,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.t('开机自动启动', '開機自動啟動', 'Launch at Startup')),
                    subtitle: Text(
                      s.t(
                        '登录系统后自动启动，随时接收局域网文件',
                        '登入系統後自動啟動，隨時接收區域網路檔案',
                        'Start automatically at login to receive LAN files anytime',
                      ),
                    ),
                    value: c.openAtLogin,
                    onChanged: c.setOpenAtLogin,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      s.t(
                        '全局快捷键截图 ($shortcutHint)',
                        '全域快捷鍵截圖 ($shortcutHint)',
                        'Global Screenshot Hotkey ($shortcutHint)',
                      ),
                    ),
                    subtitle: Text(
                      s.t(
                        '按下快捷键立即区域截图并保存到本机',
                        '按下快捷鍵立即區域截圖並儲存到本機',
                        'Capture a screen region and save locally via shortcut',
                      ),
                    ),
                    value: c.screenshotShortcutEnabled,
                    onChanged: c.setScreenshotShortcutEnabled,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Text(
                        s.t('最大并发传输数', '最大並發傳輸數', 'Max Concurrent Transfers'),
                        style: const TextStyle(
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
