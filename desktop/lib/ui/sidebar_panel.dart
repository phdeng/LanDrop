import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models/models.dart';
import '../l10n/app_strings.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 左侧常驻液态玻璃设备侧栏（与视觉稿左栏 1:1 对齐）：
/// 顶部动态极光 Hero 本机卡 + 中部局域网设备流 + 底部通过 IP 连接。
class SidebarPanel extends StatefulWidget {
  const SidebarPanel({super.key, required this.controller});

  final DesktopController controller;

  @override
  State<SidebarPanel> createState() => _SidebarPanelState();
}

class _SidebarPanelState extends State<SidebarPanel> {
  final TextEditingController _ipController = TextEditingController();
  bool _connecting = false;

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _connectManualIp() async {
    final text = _ipController.text.trim();
    if (text.isEmpty || _connecting) return;
    setState(() => _connecting = true);
    final err = await widget.controller.addManualPeer(text);
    if (!mounted) return;
    setState(() => _connecting = false);
    if (err == null) {
      _ipController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.s.t('已成功连接并添加设备', '已成功連線並新增裝置', 'Device connected and added'),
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
    final peers = controller.allPeers;
    final selectedId = controller.selectedPeer.id;

    return SizedBox(
      width: 276,
      child: LiquidGlass(
        borderRadius: 24,
        blurSigma: 20,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _DesktopHeroCard(
              deviceName: controller.identity.name,
              primaryIp: controller.localIps.isNotEmpty
                  ? controller.localIps.first
                  : s.t('未连接局域网', '未連線區域網路', 'LAN Offline'),
              online: controller.localIps.isNotEmpty,
              ldxPort: controller.ldxPort,
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: <Widget>[
                  Text(
                    '${s.t('局域网设备', '區域網路裝置', 'LAN Devices')} (${controller.remotePeers.length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: s.t('重新扫描局域网', '重新掃描區域網路', 'Rescan LAN'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: controller.isScanning
                          ? null
                          : () => controller.refreshNetwork(),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: controller.isScanning
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                Icons.refresh_rounded,
                                size: 17,
                                color: AppTheme.mutedText(context),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: peers.length,
                itemBuilder: (ctx, idx) {
                  final peer = peers[idx];
                  final selected = peer.id == selectedId;
                  return _PeerSidebarItem(
                    peer: peer,
                    selected: selected,
                    onTap: () => controller.selectPeer(peer.id),
                    onRemove: (peer.manual && !peer.isLocal)
                        ? () => controller.removeManualPeer(peer.id)
                        : null,
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _ipController,
                    onSubmitted: (_) => _connectManualIp(),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: s.t('通过 IP 连接', '透過 IP 連線', 'Connect by IP'),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      filled: true,
                      fillColor: AppTheme.isDark(context)
                          ? const Color(0xFF0F172A).withValues(alpha: 0.7)
                          : Colors.white.withValues(alpha: 0.75),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppTheme.borderColor(context),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppTheme.borderColor(context),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                          color: AppTheme.primaryBlue,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CircleActionButton(
                  icon: Icons.link_rounded,
                  tooltip: s.t('连接此 IP', '連線此 IP', 'Connect IP'),
                  loading: _connecting,
                  onPressed: _connectManualIp,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PeerSidebarItem extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final style = peer.isLocal
        ? (
            icon: Icons.save_alt_rounded,
            bg: const Color(0xFF4F46E5),
            fg: Colors.white,
          )
        : AppTheme.platformStyle(peer.platform);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LiquidTap(
        onTap: onTap,
        pressedScale: 0.97,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? (isDark
                    ? AppTheme.primaryBlue.withValues(alpha: 0.24)
                    : const Color(0xFFEFF6FF))
                : (isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.white.withValues(alpha: 0.65)),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppTheme.primaryBlue
                  : AppTheme.borderColor(context).withValues(alpha: 0.7),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: style.bg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(style.icon, color: style.fg, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      peer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      peer.isLocal
                          ? context.s.t('直接保存到本机', '直接儲存到本機', 'Save directly to this device')
                          : '${peer.platformLabel} · ${peer.host}',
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
              if (peer.supportsLdx)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withValues(
                      alpha: isDark ? 0.28 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'LDX',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? const Color(0xFF93C5FD)
                          : AppTheme.primaryBlue,
                    ),
                  ),
                ),
              if (onRemove != null) ...<Widget>[
                const SizedBox(width: 2),
                InkWell(
                  onTap: onRemove,
                  borderRadius: BorderRadius.circular(999),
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
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopHeroCard extends StatelessWidget {
  const _DesktopHeroCard({
    required this.deviceName,
    required this.primaryIp,
    required this.online,
    required this.ldxPort,
  });

  final String deviceName;
  final String primaryIp;
  final bool online;
  final int ldxPort;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color(0xFF2563EB),
              Color(0xFF4F46E5),
              Color(0xFF3B82F6),
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: 0.26),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: online ? AppTheme.emerald : Colors.amberAccent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  online
                      ? context.s.t('局域网在线', '區域網路在線', 'LAN Online')
                      : context.s.t('未连接局域网', '未連線區域網路', 'LAN Offline'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              deviceName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                _MiniGlassTag(
                  text: primaryIp,
                  onTap: online
                      ? () {
                          Clipboard.setData(ClipboardData(text: primaryIp));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                context.s.t(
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
                _MiniGlassTag(text: 'LDX · $ldxPort'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniGlassTag extends StatelessWidget {
  const _MiniGlassTag({required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
