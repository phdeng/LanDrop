import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/desktop/desktop_integration.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// Apple macOS System Settings 风格独立设置页面（嵌入右侧主画布，不再使用弹窗）。
class SettingsWorkspace extends StatefulWidget {
  const SettingsWorkspace({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<SettingsWorkspace> createState() => _SettingsWorkspaceState();
}

class _SettingsWorkspaceState extends State<SettingsWorkspace> {
  late final TextEditingController _nameController;
  final FocusNode _nameFocusNode = FocusNode();
  late String _lastSyncedName;

  @override
  void initState() {
    super.initState();
    _lastSyncedName = widget.controller.identity.name;
    _nameController = TextEditingController(text: _lastSyncedName);
    widget.controller.addListener(_syncDeviceNameIfNeeded);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncDeviceNameIfNeeded);
    _nameFocusNode.dispose();
    _nameController.dispose();
    super.dispose();
  }

  /// 等待 controller.init() 异步加载完本地配置后，自动将真实本机名称同步到输入框。
  void _syncDeviceNameIfNeeded() {
    final latest = widget.controller.identity.name;
    if (latest == _lastSyncedName) return;
    final prev = _lastSyncedName;
    _lastSyncedName = latest;
    if (!_nameFocusNode.hasFocus || _nameController.text == prev) {
      _nameController.text = latest;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = context.s;
    final shortcutHint =
        Platform.isMacOS ? 'Cmd + Shift + X' : 'Ctrl + Shift + X';

    return ColoredBox(
      color: AppTheme.isDark(context)
          ? AppTheme.darkCanvas
          : const Color(0xFFF6F6F8),
      child: SizedBox.expand(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 524),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                _SectionHeader(s.t('通用与身份', '一般與身份', 'General & Identity')),
                _SettingsGroup(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 110,
                            child: Text(
                              s.t('本机名称', '本機名稱', 'Device Name'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _nameController,
                              focusNode: _nameFocusNode,
                              maxLength: 40,
                              style: const TextStyle(fontSize: 13),
                              decoration: InputDecoration(
                                counterText: '',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                filled: true,
                                fillColor: AppTheme.canvasBg(context),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(7),
                                  borderSide: BorderSide(
                                    color: AppTheme.borderColor(context),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(7),
                                  borderSide: BorderSide(
                                    color: AppTheme.borderColor(context),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(7),
                                  borderSide: BorderSide(
                                    color: AppTheme.accent(context),
                                    width: 1.5,
                                  ),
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
                    ),
                    _GroupDivider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 110,
                            child: Text(
                              s.t('外观主题', '外觀主題', 'Appearance'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Expanded(
                            child: LiquidSegmentedControl(
                              accentActive: true,
                              labels: <String>[
                                s.followSystem,
                                s.themeLight,
                                s.themeDark,
                              ],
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
                          ),
                        ],
                      ),
                    ),
                    _GroupDivider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 110,
                            child: Text(
                              s.language,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Expanded(
                            child: LiquidSegmentedControl(
                              accentActive: true,
                              labels: <String>[
                                s.followSystem,
                                '简体中文',
                                '繁體中文',
                                'English',
                              ],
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
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),
                _SectionHeader(s.t('传输与存储', '傳輸與儲存', 'Transfers & Storage')),
                _SettingsGroup(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  s.t('接收目录', '接收目錄', 'Download Folder'),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c.downloadDir,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.mutedText(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          TextButton(
                            onPressed: () =>
                                DesktopIntegration.openPath(c.downloadDir),
                            child: Text(s.open),
                          ),
                          const SizedBox(width: 4),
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
                    ),
                    _GroupDivider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  s.t('数据存储位置', '資料儲存位置', 'Data Storage Folder'),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c.dataDir,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.mutedText(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: () =>
                                DesktopIntegration.openPath(c.dataDir),
                            child: Text(s.t('定位打开', '定位開啟', 'Reveal')),
                          ),
                        ],
                      ),
                    ),
                    _GroupDivider(),
                    _SwitchRow(
                      title: s.t('自动接收文件与图片', '自動接收檔案與圖片', 'Auto-Accept Files & Images'),
                      subtitle: s.t(
                        '收到传输不再弹窗确认，直接保存到接收目录',
                        '收到傳輸不再彈窗確認，直接儲存到接收目錄',
                        'Save incoming transfers automatically without confirmation',
                      ),
                      value: c.autoAccept,
                      onChanged: c.setAutoAccept,
                    ),
                    _GroupDivider(),
                    _SwitchRow(
                      title: s.t('收到新消息自动跳转', '收到新訊息自動跳轉', 'Auto-Switch on New Message'),
                      subtitle: s.t(
                        '收到文本、图片或文件时自动切换到「新消息」页面展示',
                        '收到文字、圖片或檔案時自動切換到「新訊息」頁面顯示',
                        'Automatically open the Inbox view when new content arrives',
                      ),
                      value: c.autoSwitchOnIncoming,
                      onChanged: c.setAutoSwitchOnIncoming,
                    ),
                    _GroupDivider(),
                    _SwitchRow(
                      title: s.t('后台收到消息时唤起窗口', '背景收到訊息時喚起視窗', 'Bring Window to Front on Incoming'),
                      subtitle: s.t(
                        '最小化或隐藏到托盘时收到新消息自动弹出主窗口',
                        '最小化或隱藏到系統列時收到新訊息自動彈出主視窗',
                        'Restore and focus window when minimized to tray',
                      ),
                      value: c.bringWindowToFrontOnIncoming,
                      onChanged: c.setBringWindowToFrontOnIncoming,
                    ),
                    _GroupDivider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                      child: Column(
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Text(
                                s.t('最大并发传输数', '最大並發傳輸數', 'Max Concurrent Transfers'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${c.maxConcurrent}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: AppTheme.accent(context),
                                ),
                              ),
                            ],
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7,
                              ),
                            ),
                            child: Slider(
                              min: 1,
                              max: LanDropConstants.maxConcurrentTransfers
                                  .toDouble(),
                              divisions:
                                  LanDropConstants.maxConcurrentTransfers - 1,
                              value: c.maxConcurrent.toDouble(),
                              onChanged: (v) => c.setMaxConcurrent(v.round()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),
                _SectionHeader(s.t('桌面系统集成', '桌面系統整合', 'System Integration')),
                _SettingsGroup(
                  children: <Widget>[
                    _SwitchRow(
                      title: s.t('开机自动启动', '開機自動啟動', 'Launch at Startup'),
                      subtitle: s.t(
                        '登录系统后自动启动，随时接收局域网文件',
                        '登入系統後自動啟動，隨時接收區域網路檔案',
                        'Start automatically at login to receive LAN files anytime',
                      ),
                      value: c.openAtLogin,
                      onChanged: c.setOpenAtLogin,
                    ),
                    _GroupDivider(),
                    _SwitchRow(
                      title: s.t(
                        '全局快捷键截图 ($shortcutHint)',
                        '全域快捷鍵截圖 ($shortcutHint)',
                        'Global Screenshot Hotkey ($shortcutHint)',
                      ),
                      subtitle: s.t(
                        '按下快捷键立即区域截图并保存到本机',
                        '按下快捷鍵立即區域截圖並儲存到本機',
                        'Capture a screen region and save locally via shortcut',
                      ),
                      value: c.screenshotShortcutEnabled,
                      onChanged: c.setScreenshotShortcutEnabled,
                    ),
                  ],
                ),

                const SizedBox(height: 18),
                Center(
                  child: Text(
                    'LanDrop v${LanDropConstants.appVersion} · HTTP ${c.httpPort} · LDX ${c.ldxPort}',
                    style: TextStyle(
                      fontSize: 11,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                      color: AppTheme.tertiaryText(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppTheme.mutedText(context),
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF262628) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppTheme.subtleHairline(context),
          width: 0.5,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: 14,
      endIndent: 14,
      color: AppTheme.subtleHairline(context),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _DesktopToggleSwitch(
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// macOS Sequoia 原生比例精致桌面开关（36×20，与 28px 小按钮视觉高度完美对齐）。
class _DesktopToggleSwitch extends StatelessWidget {
  const _DesktopToggleSwitch({
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final trackColor = value
        ? AppTheme.accent(context)
        : (isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.14));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(999),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.18),
                      blurRadius: 2.5,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
