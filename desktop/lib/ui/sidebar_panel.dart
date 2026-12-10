import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core/models/models.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';
import 'text_input_dialog.dart';

/// 桌面端左侧栏全局互斥一级页面。
enum DesktopSection { send, inbox, queue, history, settings }

/// Apple macOS Sequoia 通顶双栏左侧边栏（240px，通顶通底，无外框卡片）：
/// 上半段：本机锚点 + 附近设备（点击即直接进入向该设备发送页）；
/// 下半段：固定一级导航（传输队列 / 历史记录 / 设置）。
class SidebarPanel extends StatefulWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    required this.activeSection,
    required this.onSelectSection,
    required this.onSelectPeer,
  });

  final DesktopController controller;
  final DesktopSection activeSection;
  final ValueChanged<DesktopSection> onSelectSection;
  final ValueChanged<String> onSelectPeer;

  @override
  State<SidebarPanel> createState() => _SidebarPanelState();
}

class _SidebarPanelState extends State<SidebarPanel> {
  Future<void> _showManualIpDialog() async {
    final s = context.s;
    final input = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: s.t('通过 IP 连接设备', '透過 IP 連線裝置', 'Connect by IP'),
        confirmLabel: s.t('连接', '連線', 'Connect'),
        labelText: s.t('IP 地址（可选 :端口）', 'IP 位址（可選 :連接埠）', 'IP Address (optional :port)'),
        hintText: '192.168.1.100',
        keyboardType: TextInputType.url,
      ),
    );
    if (input == null || input.trim().isEmpty || !mounted) return;
    final err = await widget.controller.addManualPeer(input.trim());
    if (!mounted) return;
    if (err == null) {
      widget.onSelectSection(DesktopSection.send);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.t('已成功连接并添加设备', '已成功連線並新增裝置', 'Device connected and added'),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final s = context.s;
    final localPeer = controller.localPeer;
    final remotePeers = controller.remotePeers;
    final selectedId = controller.selectedPeer.id;
    final isSendMode = widget.activeSection == DesktopSection.send;
    final online = controller.localIps.isNotEmpty;
    final primaryIp = online
        ? controller.localIps.first
        : s.t('未连接局域网', '未連線區域網路', 'LAN Offline');

    return Container(
      width: 240,
      color: AppTheme.sidebarBg(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 顶部 52px：macOS 原生红黄绿交通灯 + 右侧无框「+」手动添加 IP
          DragToMoveArea(
            child: SizedBox(
              height: 52,
              child: Padding(
                padding: EdgeInsets.only(
                  left: Platform.isMacOS ? 76 : 14,
                  right: 10,
                ),
                child: Row(
                  children: <Widget>[
                    if (!Platform.isMacOS)
                      Text(
                        s.t('设备', '裝置', 'Devices'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.mutedText(context),
                        ),
                      ),
                    const Spacer(),
                    CircleActionButton(
                      icon: Icons.add_rounded,
                      tooltip: s.t('通过 IP 连接', '透過 IP 連線', 'Connect by IP'),
                      size: 28,
                      iconSize: 17,
                      onPressed: _showManualIpDialog,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 去色块化的「本机」首项锚点
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
            child: _LocalIdentityRow(
              deviceName: controller.identity.name,
              localTag: s.localDevice,
              ipText: online
                  ? '$primaryIp · LDX ${controller.ldxPort}'
                  : primaryIp,
              online: online,
              selected: isSendMode && selectedId == localPeer.id,
              onTap: () => widget.onSelectPeer(localPeer.id),
              onCopyIp: online
                  ? () {
                      Clipboard.setData(ClipboardData(text: primaryIp));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            s.t(
                              '已复制本机 IP：$primaryIp',
                              '已複製本機 IP：$primaryIp',
                              'Copied local IP: $primaryIp',
                            ),
                          ),
                        ),
                      );
                    }
                  : null,
            ),
          ),

          // 「附近设备」分组头 + 极简无框刷新图标
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 6),
            child: Row(
              children: <Widget>[
                Text(
                  remotePeers.isEmpty
                      ? s.t('附近设备', '附近裝置', 'Nearby Devices')
                      : '${s.t('附近设备', '附近裝置', 'Nearby Devices')} (${remotePeers.length})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.tertiaryText(context),
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                CircleActionButton(
                  icon: Icons.refresh_rounded,
                  tooltip: s.t('重新扫描局域网', '重新掃描區域網路', 'Rescan LAN'),
                  loading: controller.isScanning,
                  size: 24,
                  iconSize: 14,
                  onPressed: controller.isScanning
                      ? null
                      : () => controller.refreshNetwork(),
                ),
              ],
            ),
          ),

          // 局域网设备列表（点击即进入向该设备发送页）
          Expanded(
            child: remotePeers.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Text(
                      s.t(
                        '正在发现同一局域网设备，或点击右上角 + 手动输入 IP。',
                        '正在探索同一區域網路裝置，或點擊右上角 + 手動輸入 IP。',
                        'Searching for devices on the same LAN, or click + to add by IP.',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: AppTheme.tertiaryText(context),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: remotePeers.length,
                    itemBuilder: (ctx, idx) {
                      final peer = remotePeers[idx];
                      final selected = isSendMode && peer.id == selectedId;
                      return _PeerSidebarItem(
                        peer: peer,
                        selected: selected,
                        onTap: () => widget.onSelectPeer(peer.id),
                        onRemove: peer.manual
                            ? () async {
                                final ok = await showDestructiveConfirmDialog(
                                  ctx,
                                  title: s.t('移除手动设备？', '移除手動裝置？', 'Remove Manual Device?'),
                                  message: s.t(
                                    '确定要从设备列表中移除 ${peer.name}（${peer.host}）吗？',
                                    '確定要從裝置清單中移除 ${peer.name}（${peer.host}）嗎？',
                                    'Remove ${peer.name} (${peer.host}) from the device list?',
                                  ),
                                  cancelLabel: s.cancel,
                                  confirmLabel: s.delete,
                                );
                                if (ok) controller.removeManualPeer(peer.id);
                              }
                            : null,
                      );
                    },
                  ),
          ),

          // 底部固定一级导航（传输队列 / 历史记录 / 设置）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Divider(
              height: 1,
              thickness: 0.5,
              color: AppTheme.hairlineColor(context),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _SidebarNavRow(
                  icon: Icons.inbox_rounded,
                  label: s.t('新消息', '新訊息', 'Inbox'),
                  selected: widget.activeSection == DesktopSection.inbox,
                  badgeCount: controller.unreadInboxCount,
                  onTap: () => widget.onSelectSection(DesktopSection.inbox),
                ),
                _SidebarNavRow(
                  icon: Icons.swap_vert_rounded,
                  label: s.t('传输队列', '傳輸佇列', 'Transfers'),
                  selected: widget.activeSection == DesktopSection.queue,
                  badgeCount: controller.activeTransferCount,
                  onTap: () => widget.onSelectSection(DesktopSection.queue),
                ),
                _SidebarNavRow(
                  icon: Icons.history_rounded,
                  label: s.t('历史记录', '歷史記錄', 'History'),
                  selected: widget.activeSection == DesktopSection.history,
                  badgeCount: controller.unreadTotal,
                  onTap: () => widget.onSelectSection(DesktopSection.history),
                ),
                _SidebarNavRow(
                  icon: Icons.settings_outlined,
                  label: s.settings,
                  selected: widget.activeSection == DesktopSection.settings,
                  onTap: () => widget.onSelectSection(DesktopSection.settings),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarNavRow extends StatefulWidget {
  const _SidebarNavRow({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_SidebarNavRow> createState() => _SidebarNavRowState();
}

class _SidebarNavRowState extends State<_SidebarNavRow> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = AppTheme.accent(context);
    final bg = widget.selected
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : (_hovering ? AppTheme.hoverFill(context) : Colors.transparent);
    final iconColor = widget.selected
        ? accent
        : (isDark ? const Color(0xFFAEAEB2) : const Color(0xFF515154));

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: <Widget>[
                Icon(widget.icon, size: 16, color: iconColor),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          widget.selected ? FontWeight.w600 : FontWeight.w500,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ),
                if (widget.badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${widget.badgeCount}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LocalIdentityRow extends StatefulWidget {
  const _LocalIdentityRow({
    required this.deviceName,
    required this.localTag,
    required this.ipText,
    required this.online,
    required this.selected,
    required this.onTap,
    this.onCopyIp,
  });

  final String deviceName;
  final String localTag;
  final String ipText;
  final bool online;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onCopyIp;

  @override
  State<_LocalIdentityRow> createState() => _LocalIdentityRowState();
}

class _LocalIdentityRowState extends State<_LocalIdentityRow> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = AppTheme.accent(context);
    final bg = widget.selected
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : (_hovering ? AppTheme.hoverFill(context) : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: <Widget>[
              Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.055),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.laptop_mac_rounded,
                      size: 15,
                      color: widget.selected
                          ? accent
                          : AppTheme.primaryText(context),
                    ),
                  ),
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 8.5,
                      height: 8.5,
                      decoration: BoxDecoration(
                        color: widget.online
                            ? (isDark ? AppTheme.emeraldDark : AppTheme.emerald)
                            : AppTheme.amber,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.sidebarBg(context),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            widget.deviceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryText(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          widget.localTag,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.tertiaryText(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.ipText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovering && widget.onCopyIp != null)
                GestureDetector(
                  onTap: widget.onCopyIp,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeerSidebarItem extends StatefulWidget {
  const _PeerSidebarItem({
    required this.peer,
    required this.selected,
    required this.onTap,
    this.onRemove,
  });

  final PeerDevice peer;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  State<_PeerSidebarItem> createState() => _PeerSidebarItemState();
}

class _PeerSidebarItemState extends State<_PeerSidebarItem> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = AppTheme.accent(context);
    final style = AppTheme.platformStyle(widget.peer.platform);

    final bg = widget.selected
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : (_hovering ? AppTheme.hoverFill(context) : Colors.transparent);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  style.icon,
                  size: 18,
                  color: widget.selected
                      ? accent
                      : (isDark
                          ? const Color(0xFFAEAEB2)
                          : const Color(0xFF515154)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.peer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              widget.selected ? FontWeight.w600 : FontWeight.w500,
                          color: AppTheme.primaryText(context),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '${widget.peer.platformLabel}${widget.peer.supportsLdx ? ' · LDX' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.mutedText(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_hovering && widget.onRemove != null)
                  GestureDetector(
                    onTap: widget.onRemove,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
