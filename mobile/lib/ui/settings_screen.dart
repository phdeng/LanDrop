import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../state/landrop_controller.dart';
import 'app_theme.dart';
import 'text_input_dialog.dart';

/// 设置页：iOS 风格分组圆角卡片 + 彩色圆角图标底盘（1:1 还原视觉稿第 4 屏）。
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final identity = controller.identity;
    final saveLocationText = Platform.isIOS
        ? s.t('文件 App → 我的 iPhone → LanDrop', '檔案 App → 我的 iPhone → LanDrop', 'Files App → On My iPhone → LanDrop')
        : controller.saveDir;

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 112),
        children: <Widget>[
          _buildGroupHeader(context, s.t('设备身份', '裝置身份', 'Device Identity')),
          SurfaceCard(
            child: Column(
              children: <Widget>[
                _SettingsRow(
                  icon: Icons.badge_rounded,
                  iconBg: const Color(0xFF2563EB),
                  title: s.t('设备名称', '裝置名稱', 'Device Name'),
                  subtitle: identity.name,
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.mutedText(context),
                  ),
                  onTap: () => _editDeviceName(context, identity.name),
                ),
                _buildDivider(context),
                _SettingsRow(
                  icon: Icons.fingerprint_rounded,
                  iconBg: const Color(0xFF64748B),
                  title: s.t('设备 ID', '裝置 ID', 'Device ID'),
                  subtitle: identity.id,
                  trailing: Icon(
                    Icons.copy_rounded,
                    size: 18,
                    color: AppTheme.mutedText(context),
                  ),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: identity.id));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t('已复制设备 ID', '已複製裝置 ID', 'Device ID copied'),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, s.t('外观与语言', '外觀與語言', 'Appearance & Language')),
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const _IconBadge(
                      icon: Icons.contrast_rounded,
                      color: Color(0xFF8B5CF6),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            s.t('深色 / 浅色模式', '深色 / 淺色模式', 'Dark / Light Mode'),
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.t(
                              '全局液态玻璃会自动适配当前外观',
                              '全域液態玻璃會自動適配目前外觀',
                              'Liquid Glass UI adapts automatically to theme',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.mutedText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LiquidSegmentedControl(
                  accentActive: true,
                  labels: <String>[s.followSystem, s.themeLight, s.themeDark],
                  selectedIndex: switch (controller.themeMode) {
                    ThemeMode.system => 0,
                    ThemeMode.light => 1,
                    ThemeMode.dark => 2,
                  },
                  onChanged: (idx) {
                    final mode = switch (idx) {
                      1 => ThemeMode.light,
                      2 => ThemeMode.dark,
                      _ => ThemeMode.system,
                    };
                    controller.setThemeMode(mode);
                  },
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: AppTheme.borderColor(context)),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    const _IconBadge(
                      icon: Icons.translate_rounded,
                      color: Color(0xFF0EA5E9),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            s.language,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.t(
                              '即时切换简体中文、繁體中文与英文',
                              '即時切換簡體中文、繁體中文與英文',
                              'Switch Simplified / Traditional Chinese & English instantly',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.mutedText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LiquidSegmentedControl(
                  accentActive: true,
                  labels: <String>[s.followSystem, '简体', '繁體', 'EN'],
                  selectedIndex: switch (controller.language) {
                    AppLanguage.system => 0,
                    AppLanguage.zhHans => 1,
                    AppLanguage.zhHant => 2,
                    AppLanguage.en => 3,
                  },
                  onChanged: (idx) {
                    controller.setLanguage(switch (idx) {
                      1 => AppLanguage.zhHans,
                      2 => AppLanguage.zhHant,
                      3 => AppLanguage.en,
                      _ => AppLanguage.system,
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, s.t('传输与接收', '傳輸與接收', 'Transfers & Receiving')),
          SurfaceCard(
            child: Column(
              children: <Widget>[
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: <Widget>[
                      const _IconBadge(
                        icon: Icons.bolt_rounded,
                        color: AppTheme.emerald,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              s.t('自动接收文件与图片', '自動接收檔案與圖片', 'Auto-Accept Files & Images'),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.t(
                                '开启后收到局域网文件直接落盘，无需弹窗确认',
                                '開啟後收到區域網路檔案直接儲存，無需彈窗確認',
                                'Save incoming LAN files directly without confirmation',
                              ),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.mutedText(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch.adaptive(
                        value: controller.autoAccept,
                        activeTrackColor: AppTheme.primaryBlue,
                        onChanged: (value) => controller.setAutoAccept(value),
                      ),
                    ],
                  ),
                ),
                _buildDivider(context),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: <Widget>[
                      const _IconBadge(
                        icon: Icons.inbox_rounded,
                        color: AppTheme.primaryBlue,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              s.t('收到内容自动跳转', '收到內容自動跳轉', 'Auto-Switch on Incoming'),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.t(
                                '收到文本、图片或文件后自动切换到「新接收」页展示',
                                '收到文字、圖片或檔案後自動切換到「新接收」頁顯示',
                                'Open Incoming view automatically when new content arrives',
                              ),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.mutedText(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch.adaptive(
                        value: controller.autoSwitchOnIncoming,
                        activeTrackColor: AppTheme.primaryBlue,
                        onChanged: (value) =>
                            controller.setAutoSwitchOnIncoming(value),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, s.t('网络与存储', '網路與儲存', 'Network & Storage')),
          SurfaceCard(
            child: Column(
              children: <Widget>[
                _SettingsRow(
                  icon: Icons.folder_rounded,
                  iconBg: const Color(0xFFF59E0B),
                  title: s.t('保存位置', '儲存位置', 'Save Location'),
                  subtitle: saveLocationText,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: controller.saveDir));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          s.t('已复制保存目录路径', '已複製儲存目錄路徑', 'Save directory copied'),
                        ),
                      ),
                    );
                  },
                ),
                _buildDivider(context),
                _SettingsRow(
                  icon: Icons.lan_rounded,
                  iconBg: const Color(0xFF4F46E5),
                  title: s.t('监听端口', '監聽連接埠', 'Listening Ports'),
                  subtitle:
                      'UDP 45671 · HTTP ${controller.httpPort} · LDX ${controller.ldxPort}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, s.t('数据管理', '資料管理', 'Data Management')),
          SurfaceCard(
            onTap: () => _confirmClearAll(context),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.delete_sweep_rounded,
                  color: Color(0xFFDC2626),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    s.t('清空传输历史记录', '清空傳輸歷史記錄', 'Clear Transfer History'),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.mutedText(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.mutedText(context),
        ),
      ),
    );
  }

  Widget _buildDivider(BuildContext context) {
    return Divider(
      height: 1,
      indent: 64,
      endIndent: 16,
      color: AppTheme.borderColor(context),
    );
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('清空历史记录？', '清空歷史記錄？', 'Clear History?')),
        content: Text(
          s.t(
            '此操作仅移除历史列表，不会删除已接收的本地文件。',
            '此操作僅移除歷史清單，不會刪除已接收的本機檔案。',
            'This only clears the history list and keeps saved local files.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.t('清空', '清空', 'Clear')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.clearHistory();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.t('已清空历史记录', '已清空歷史記錄', 'History cleared')),
          ),
        );
      }
    }
  }

  Future<void> _editDeviceName(BuildContext context, String current) async {
    final s = context.s;
    final next = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: s.t('修改设备名称', '修改裝置名稱', 'Edit Device Name'),
        confirmLabel: s.save,
        initialValue: current,
        hintText: s.t('例如：Timon 的 iPhone', '例如：Timon 的 iPhone', 'e.g. Timon\'s iPhone'),
        maxLength: 32,
      ),
    );
    if (next != null && next.trim().isNotEmpty) {
      await controller.updateDeviceName(next);
    }
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: <Widget>[
            _IconBadge(icon: icon, color: iconBg),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: Colors.white, size: 19),
    );
  }
}
