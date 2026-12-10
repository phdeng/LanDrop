import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models/models.dart';
import '../core/protocol/path_safety.dart';
import '../l10n/app_strings.dart';
import '../state/landrop_controller.dart';
import 'app_theme.dart';
import 'text_input_dialog.dart';

/// 主页面：蓝靛渐变本机状态 Hero 卡、活跃传输卡、局域网设备流与 3 宫格发送面板。
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final LanDropController controller;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final identity = controller.identity;
    final peers = controller.peers;
    final transfers = controller.activeTransfers;

    return Scaffold(
      appBar: AppBar(
        title: const Text('LanDrop'),
        actions: <Widget>[
          CircleActionButton(
            icon: Icons.link_rounded,
            tooltip: s.t('手动输入 IP', '手動輸入 IP', 'Connect by IP'),
            onPressed: () => _showManualIpDialog(context),
          ),
          const SizedBox(width: 8),
          CircleActionButton(
            icon: Icons.radar_rounded,
            tooltip: s.t('扫描局域网设备', '掃描區域網路裝置', 'Scan LAN Devices'),
            loading: controller.isScanning,
            onPressed: () => controller.refreshNetwork(),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: controller.refreshNetwork,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 112),
          children: <Widget>[
            _buildHeroCard(context, identity),
            if (transfers.isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              for (final task in transfers) _buildTransferCard(context, task),
            ],
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: <Widget>[
                  Text(
                    '${s.t('局域网设备', '區域網路裝置', 'LAN Devices')} (${peers.length})',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (controller.isScanning)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          s.t('正在探测网段...', '正在探測網段...', 'Scanning LAN...'),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.mutedText(context),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (peers.isEmpty)
              _buildEmptyPeersCard(context)
            else
              for (final peer in peers) _buildPeerCard(context, peer),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroCard(BuildContext context, LocalIdentity identity) {
    final s = context.s;
    final primaryIp = controller.localIps.isNotEmpty
        ? controller.localIps.first
        : s.t('未连接局域网 Wi-Fi', '未連線區域網路 Wi-Fi', 'Wi-Fi Disconnected');
    final online = controller.localIps.isNotEmpty;

    return _LiquidHeroCard(
      deviceName: identity.name,
      primaryIp: primaryIp,
      online: online,
      ldxPort: controller.ldxPort,
      onCopyIp: online
          ? () {
              Clipboard.setData(ClipboardData(text: primaryIp));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    s.t('已复制本机 IP：$primaryIp', '已複製本機 IP：$primaryIp', 'Copied local IP: $primaryIp'),
                  ),
                ),
              );
            }
          : null,
    );
  }

  Widget _buildTransferCard(BuildContext context, ActiveTransfer task) {
    final s = context.s;
    final isSend = task.direction == TransferDirection.send;
    final dirLabel = isSend
        ? s.t('发送至', '傳送至', 'Sending to')
        : s.t('接收自', '接收自', 'Receiving from');
    final percent = (task.progress * 100).round();
    final speedPart = task.bytesPerSecond > 0
        ? ' · ${formatSpeed(task.bytesPerSecond)}'
        : '';
    final etaPart = task.etaSeconds != null
        ? ' · ${s.t('剩余', '剩餘', 'ETA')} ${formatEta(task.etaSeconds)}'
        : '';
    final statusText = switch (task.status) {
      TransferStatus.waiting => s.t('等待对方确认...', '等待對方確認...', 'Waiting for confirmation...'),
      TransferStatus.transferring =>
        '$percent% · ${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)}$speedPart$etaPart',
      TransferStatus.paused =>
        '${s.t('已暂停', '已暫停', 'Paused')} · $percent% · ${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)}',
      TransferStatus.completed =>
        '${s.t('传输完成', '傳輸完成', 'Completed')} · ${formatBytes(task.totalSize)}',
      TransferStatus.canceled => s.t('已取消', '已取消', 'Canceled'),
      TransferStatus.failed => task.errorMessage ?? s.t('传输失败', '傳輸失敗', 'Transfer failed'),
    };

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$dirLabel ${task.peerName} · ${task.currentFileName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 6,
                        value: task.status == TransferStatus.waiting
                            ? null
                            : task.progress,
                        backgroundColor: AppTheme.isDark(context)
                            ? const Color(0xFF262E3B)
                            : const Color(0xFFE2E8F0),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppTheme.primaryBlue,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 12,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                        color: task.status == TransferStatus.failed
                            ? Theme.of(context).colorScheme.error
                            : AppTheme.mutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (isSend &&
                      task.viaLdx &&
                      task.status == TransferStatus.transferring)
                    _MiniRoundButton(
                      icon: Icons.pause_rounded,
                      tooltip: s.t('暂停', '暫停', 'Pause'),
                      onTap: () => controller.pauseTransfer(task.transferId),
                    ),
                  if (isSend &&
                      task.viaLdx &&
                      task.status == TransferStatus.paused)
                    _MiniRoundButton(
                      icon: Icons.play_arrow_rounded,
                      tooltip: s.t('继续', '繼續', 'Resume'),
                      onTap: () => controller.resumeTransfer(task.transferId),
                    ),
                  if (task.status == TransferStatus.waiting ||
                      task.status == TransferStatus.transferring ||
                      task.status == TransferStatus.paused) ...<Widget>[
                    const SizedBox(width: 6),
                    _MiniRoundButton(
                      icon: Icons.close_rounded,
                      tooltip: s.cancel,
                      onTap: () => controller.cancelTransfer(task.transferId),
                    ),
                  ] else
                    _MiniRoundButton(
                      icon: Icons.close_rounded,
                      tooltip: s.close,
                      onTap: () => controller.dismissTransfer(task.transferId),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyPeersCard(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
      child: Column(
        children: <Widget>[
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: isDark
                  ? AppTheme.primaryBlue.withValues(alpha: 0.16)
                  : const Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.radar_rounded,
              size: 32,
              color: AppTheme.primaryBlue,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            context.s.t('暂未发现同网段设备', '暫未發現同網段裝置', 'No Nearby Devices Found'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            context.s.t(
              '请确认对方与本机连接同一 Wi-Fi 并已打开 LanDrop。\n若所在网络屏蔽广播，可直接手动输入对方 IP。',
              '請確認對方與本機連線同一 Wi-Fi 並已開啟 LanDrop。\n若所在網路封鎖廣播，可直接手動輸入對方 IP。',
              'Make sure both devices are on the same Wi-Fi with LanDrop open.\nIf broadcast is blocked, add the device by IP manually.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppTheme.mutedText(context),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => _showManualIpDialog(context),
            icon: const Icon(Icons.link_rounded, size: 18),
            label: Text(context.s.t('手动添加设备 IP', '手動新增裝置 IP', 'Add Device by IP')),
          ),
        ],
      ),
    );
  }

  Widget _buildPeerCard(BuildContext context, PeerDevice peer) {
    final style = AppTheme.platformStyle(peer.platform);
    final isDark = AppTheme.isDark(context);

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      onTap: () => _showSendSheet(context, peer),
      child: Row(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: style.bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(style.icon, color: style.fg, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  peer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${peer.platformLabel} · ${peer.host}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.mutedText(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (peer.supportsLdx)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.primaryBlue.withValues(alpha: 0.22)
                    : const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'LDX',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color:
                      isDark ? const Color(0xFF60A5FA) : AppTheme.primaryBlue,
                ),
              ),
            ),
          if (peer.manual) ...<Widget>[
            const SizedBox(width: 4),
            IconButton(
              tooltip: context.s.t('移除手动设备', '移除手動裝置', 'Remove Device'),
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: AppTheme.mutedText(context),
              ),
              onPressed: () async {
                final s = context.s;
                final ok = await showDestructiveConfirmDialog(
                  context,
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
              },
            ),
          ],
        ],
      ),
    );
  }

  /// 3 宫格柔和彩色卡片发送操作面板（严格按视觉稿第 2 屏还原）。
  Future<void> _showSendSheet(BuildContext context, PeerDevice peer) async {
    final isDark = AppTheme.isDark(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ctx.s.t('发送到 ${peer.name}', '傳送到 ${peer.name}', 'Send to ${peer.name}'),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${peer.host}:${peer.port}'
                '${peer.supportsLdx ? ctx.s.t(' · LDX 极速通道', ' · LDX 極速通道', ' · LDX Fast Stream') : ctx.s.t(' · HTTP 通道', ' · HTTP 通道', ' · HTTP')}',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.mutedText(ctx),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _SendActionTile(
                      icon: Icons.photo_library_rounded,
                      label: ctx.s.t('相册图片', '相簿圖片', 'Photos'),
                      bgColor: isDark
                          ? const Color(0xFF2E1E4A)
                          : const Color(0xFFF3E8FF),
                      iconColor: isDark
                          ? const Color(0xFFC084FC)
                          : const Color(0xFF7C3AED),
                      onTap: () => Navigator.of(ctx).pop('media'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SendActionTile(
                      icon: Icons.photo_camera_rounded,
                      label: ctx.s.t('拍照发送', '拍照傳送', 'Camera'),
                      bgColor: isDark
                          ? const Color(0xFF3B2415)
                          : const Color(0xFFFEF3C7),
                      iconColor: isDark
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFFD97706),
                      onTap: () => Navigator.of(ctx).pop('camera'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _SendActionTile(
                      icon: Icons.folder_rounded,
                      label: ctx.s.t('本地文件', '本機檔案', 'Files'),
                      bgColor: isDark
                          ? const Color(0xFF172B4D)
                          : const Color(0xFFE0F2FE),
                      iconColor: isDark
                          ? const Color(0xFF60A5FA)
                          : const Color(0xFF2563EB),
                      onTap: () => Navigator.of(ctx).pop('files'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SendActionTile(
                      icon: Icons.assignment_rounded,
                      label: ctx.s.t('发送文本', '傳送文字', 'Text'),
                      bgColor: isDark
                          ? const Color(0xFF123632)
                          : const Color(0xFFCCFBF1),
                      iconColor: isDark
                          ? const Color(0xFF2DD4BF)
                          : const Color(0xFF0D9488),
                      onTap: () => Navigator.of(ctx).pop('text'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xFF21262D)
                        : const Color(0xFFF1F5F9),
                    foregroundColor: isDark
                        ? const Color(0xFFE2E8F0)
                        : const Color(0xFF334155),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    ctx.s.cancel,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'media') {
      await _pickAndSendMedia(context, peer);
    } else if (action == 'camera') {
      await _captureAndSendPhoto(context, peer);
    } else if (action == 'files') {
      await _pickAndSendFiles(context, peer);
    } else if (action == 'text') {
      await _showSendTextDialog(context, peer);
    }
  }

  Future<void> _captureAndSendPhoto(
    BuildContext context,
    PeerDevice peer,
  ) async {
    final picker = ImagePicker();
    final photo = await picker.pickImage(source: ImageSource.camera);
    if (photo == null) return;
    final err = await controller.sendFiles(peer, <String>[photo.path]);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _pickAndSendMedia(BuildContext context, PeerDevice peer) async {
    final picker = ImagePicker();
    final items = await picker.pickMultipleMedia();
    if (items.isEmpty) return;
    final paths = items.map((e) => e.path).toList();
    final err = await controller.sendFiles(peer, paths);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _pickAndSendFiles(BuildContext context, PeerDevice peer) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null) return;
    final paths = result.paths.whereType<String>().toList();
    if (paths.isEmpty) return;
    final err = await controller.sendFiles(peer, paths);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _showSendTextDialog(
    BuildContext context,
    PeerDevice peer,
  ) async {
    final s = context.s;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: s.t('发送文本给 ${peer.name}', '傳送文字給 ${peer.name}', 'Send Text to ${peer.name}'),
        confirmLabel: s.t('发送', '傳送', 'Send'),
        hintText: s.t('输入或粘贴要发送的内容...', '輸入或貼上要傳送的內容...', 'Type or paste text to send...'),
        maxLines: 5,
        showPasteButton: true,
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final err = await controller.sendText(peer, text);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('文本已发送至 ${peer.name}', '文字已傳送至 ${peer.name}', 'Text sent to ${peer.name}'),
        ),
      ),
    );
  }

  Future<void> _showManualIpDialog(BuildContext context) async {
    final s = context.s;
    final input = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: s.t('手动添加设备 IP', '手動新增裝置 IP', 'Add Device by IP'),
        confirmLabel: s.t('连接探测', '連線探測', 'Connect'),
        labelText: s.t('IP 地址（可选 :端口）', 'IP 位址（可選 :連接埠）', 'IP Address (optional :port)'),
        hintText: s.t('例如 192.168.1.100', '例如 192.168.1.100', 'e.g. 192.168.1.100'),
        keyboardType: TextInputType.url,
      ),
    );
    if (input == null || input.trim().isEmpty) return;

    final err = await controller.addManualPeer(input);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? s.t('已成功添加设备', '已成功新增裝置', 'Device added'),
        ),
      ),
    );
  }
}

class _HeroGlassPill extends StatelessWidget {
  const _HeroGlassPill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniRoundButton extends StatelessWidget {
  const _MiniRoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isDark ? const Color(0xFF21262D) : const Color(0xFFF1F5F9),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendActionTile extends StatelessWidget {
  const _SendActionTile({
    required this.icon,
    required this.label,
    required this.bgColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color bgColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LiquidTap(
      onTap: onTap,
      pressedScale: 0.93,
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: iconColor.withValues(alpha: 0.18),
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 32, color: iconColor),
            const SizedBox(height: 10),
            Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 高性能极光高光 Hero 卡片（RepaintBoundary 缓存，零后台持续重绘开销）。
class _LiquidHeroCard extends StatelessWidget {
  const _LiquidHeroCard({
    required this.deviceName,
    required this.primaryIp,
    required this.online,
    required this.ldxPort,
    this.onCopyIp,
  });

  final String deviceName;
  final String primaryIp;
  final bool online;
  final int ldxPort;
  final VoidCallback? onCopyIp;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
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
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.25),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: 0.28),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            children: <Widget>[
              Positioned(
                right: -24,
                top: -24,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.22),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: online ? AppTheme.emerald : Colors.amberAccent,
                            shape: BoxShape.circle,
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: (online
                                        ? AppTheme.emerald
                                        : Colors.amberAccent)
                                    .withValues(alpha: 0.75),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          online
                              ? context.s.t('局域网在线', '區域網路在線', 'LAN Online')
                              : context.s.t('等待接入 Wi-Fi', '等待接入 Wi-Fi', 'Waiting for Wi-Fi'),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      deviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _HeroGlassPill(label: primaryIp, onTap: onCopyIp),
                        _HeroGlassPill(label: 'LDX · $ldxPort'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
