import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/landrop_controller.dart';
import 'app_theme.dart';
import 'text_input_dialog.dart';

/// 设置页：iOS 风格分组圆角卡片 + 彩色圆角图标底盘（1:1 还原视觉稿第 4 屏）。
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final identity = controller.identity;
    final saveLocationText = Platform.isIOS
        ? '文件 App → 我的 iPhone → LanDrop'
        : controller.saveDir;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 112),
        children: <Widget>[
          _buildGroupHeader(context, '设备身份'),
          SurfaceCard(
            child: Column(
              children: <Widget>[
                _SettingsRow(
                  icon: Icons.badge_rounded,
                  iconBg: const Color(0xFF2563EB),
                  title: '设备名称',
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
                  title: '设备 ID',
                  subtitle: identity.id,
                  trailing: Icon(
                    Icons.copy_rounded,
                    size: 18,
                    color: AppTheme.mutedText(context),
                  ),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: identity.id));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制设备 ID')),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, '外观主题'),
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
                          const Text(
                            '深色 / 浅色模式',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '全局液态玻璃会自动适配当前外观',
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
                  labels: const <String>['跟随系统', '浅色', '深色'],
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
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, '传输与接收'),
          SurfaceCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                        const Text(
                          '自动接收文件与图片',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '开启后收到局域网文件直接落盘，无需弹窗确认',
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
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, '网络与存储'),
          SurfaceCard(
            child: Column(
              children: <Widget>[
                _SettingsRow(
                  icon: Icons.folder_rounded,
                  iconBg: const Color(0xFFF59E0B),
                  title: '保存位置',
                  subtitle: saveLocationText,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: controller.saveDir));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制保存目录路径')),
                    );
                  },
                ),
                _buildDivider(context),
                _SettingsRow(
                  icon: Icons.lan_rounded,
                  iconBg: const Color(0xFF4F46E5),
                  title: '监听端口',
                  subtitle:
                      'UDP 45671 · HTTP ${controller.httpPort} · LDX ${controller.ldxPort}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _buildGroupHeader(context, '数据管理'),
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
                const Expanded(
                  child: Text(
                    '清空传输历史记录',
                    style: TextStyle(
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空历史记录？'),
        content: const Text('此操作仅移除历史列表，不会删除已接收的本地文件。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.clearHistory();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已清空历史记录')),
        );
      }
    }
  }

  Future<void> _editDeviceName(BuildContext context, String current) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: '修改设备名称',
        confirmLabel: '保存',
        initialValue: current,
        hintText: '例如：Timon 的 iPhone',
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
