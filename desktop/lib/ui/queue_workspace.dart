import 'package:flutter/material.dart';

import '../core/models/models.dart';
import '../core/protocol/path_expander.dart';
import '../core/protocol/path_safety.dart';
import '../state/desktop_controller.dart';
import 'app_theme.dart';

/// 右侧「传输」队列大工作区（1:1 覆蓋 Electron 队列：实时速度、ETA、单条与全部暂停/继续/取消/清除已完成）。
class QueueWorkspace extends StatelessWidget {
  const QueueWorkspace({super.key, required this.controller});

  final DesktopController controller;

  @override
  Widget build(BuildContext context) {
    final tasks = controller.transfers;
    final activeCount = controller.activeTransferCount;

    return LiquidGlass(
      borderRadius: 24,
      blurSigma: 20,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '传输队列',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tasks.isEmpty
                        ? '暂无传输任务'
                        : '进行中 $activeCount 项 · 共 ${tasks.length} 项（并发上限 ${controller.maxConcurrent}）',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.mutedText(context),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: activeCount == 0 ? null : controller.pauseAll,
                icon: const Icon(Icons.pause_rounded, size: 16),
                label: const Text('全部暂停'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: activeCount == 0 ? null : controller.resumeAll,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('全部继续'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: tasks.any((t) => !t.isActive)
                    ? controller.clearCompletedTransfers
                    : null,
                child: const Text('清除已完成'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: tasks.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.swap_horiz_rounded,
                          size: 42,
                          color: AppTheme.mutedText(context),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '队列为空',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '发送或接收的任务会排在这里，支持随时暂停、继续或取消。',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.mutedText(context),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    itemCount: tasks.length,
                    itemBuilder: (ctx, idx) =>
                        _buildTaskRow(ctx, tasks[idx]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTaskRow(BuildContext context, ActiveTransfer task) {
    final isSend = task.direction == TransferDirection.send;
    final percent = (task.progress * 100).round();
    final statusLabel = switch (task.status) {
      TransferStatus.queued => '排队中',
      TransferStatus.waiting => '等待对方确认',
      TransferStatus.transferring => '传输中',
      TransferStatus.paused => '已暂停',
      TransferStatus.completed => '已完成',
      TransferStatus.canceled => '已取消',
      TransferStatus.failed => task.errorMessage ?? '失败',
    };

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: (isSend ? AppTheme.primaryBlue : AppTheme.emerald)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isSend ? Icons.upload_rounded : Icons.download_rounded,
              color: isSend ? AppTheme.primaryBlue : AppTheme.emerald,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${task.currentFileName}  ${isSend ? '→' : '←'}  ${task.peerName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: task.status == TransferStatus.failed
                            ? Theme.of(context).colorScheme.error
                            : (task.status == TransferStatus.completed
                                ? AppTheme.emerald
                                : AppTheme.primaryBlue),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: task.status == TransferStatus.waiting ||
                            task.status == TransferStatus.queued
                        ? null
                        : task.progress,
                    backgroundColor: AppTheme.borderColor(context),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppTheme.primaryBlue,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Text(
                      '$percent% · ${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalSize)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '速度：${formatSpeed(task.bytesPerSecond)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.mutedText(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '剩余：${formatEta(task.etaSeconds)}',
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
          const SizedBox(width: 14),
          if (isSend &&
              task.viaLdx &&
              task.status == TransferStatus.transferring)
            CircleActionButton(
              icon: Icons.pause_rounded,
              tooltip: '暂停',
              onPressed: () => controller.pauseTransfer(task.transferId),
            ),
          if (isSend && task.viaLdx && task.status == TransferStatus.paused)
            CircleActionButton(
              icon: Icons.play_arrow_rounded,
              tooltip: '继续',
              onPressed: () => controller.resumeTransfer(task.transferId),
            ),
          if (task.isActive) ...<Widget>[
            const SizedBox(width: 8),
            CircleActionButton(
              icon: Icons.close_rounded,
              tooltip: '取消',
              onPressed: () => controller.cancelTransfer(task.transferId),
            ),
          ],
        ],
      ),
    );
  }
}
