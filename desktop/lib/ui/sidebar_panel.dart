import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core/models/models.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';
import 'text_input_dialog.dart';

/// Apple macOS Sequoia 通顶双栏左侧边栏（宽 240px，通顶通底，无外框卡片）。
class SidebarPanel extends StatefulWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    this.onPeerSelected,
  });

  final DesktopController controller;
  final VoidCallback? onPeerSelected;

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
      widget.onPeerSelected?.call();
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
          // 顶部 52px 区域：macOS 左侧自然承载原生红黄绿交通灯，右侧放无框「+」手动添加 IP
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
                    if (!Platform.isMacOS) ...<Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: Image.asset(
                          'assets/app-icon.png',
                          width: 20,
                          height: 20,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'LanDrop',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryText(context),
                        ),
                      ),
                    ],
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

          // 去色块化的「本机」首项锚点（自然融于侧栏，点击可选中本机或复制 IP）
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
            child: _LocalIdentityRow(
              deviceName: controller.identity.name,
              localTag: s.localDevice,
              ipText: online
                  ? '$primaryIp · LDX ${controller.ldxPort}'
                  : primaryIp,
              online: online,
              selected: selectedId == localPeer.id,
              onTap: () {
                controller.selectPeer(localPeer.id);
                widget.onPeerSelected?.call();
              },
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
            padding: const EdgeInsets.fromLTRB(16, 16, 10, 6),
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

          // 局域网设备列表（macOS Finder 原生柔和选中态，无硬框）
          Expanded(
            child: remotePeers.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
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
                      final selected = peer.id == selectedId;
                      return _PeerSidebarItem(
                        peer: peer,
                        selected: selected,
                        onTap: () {
                          controller.selectPeer(peer.id);
                          widget.onPeerSelected?.call();
                        },
                        onRemove: peer.manual
                            ? () => controller.removeManualPeer(peer.id)
                            : null,
                      );
                    },
                  ),
          ),
        ],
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
        ? accent.withValues(alpha: isDark ? 0.22 : 0.11)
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
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.055),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.laptop_mac_rounded,
                      size: 16,
                      color: widget.selected
                          ? accent
                          : AppTheme.primaryText(context),
                    ),
                  ),
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 9,
                      height: 9,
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
        ? accent.withValues(alpha: isDark ? 0.22 : 0.11)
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
                  size: 19,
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
                        '${widget.peer.platformLabel}${widget.peer.supportsLdx ? ' · LDX' : ''} · ${widget.peer.host}',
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
