import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import 'chat_controller.dart';

/// Recovery controls that belong to the runtime below the interaction dock.
class SessionRuntimeControls extends StatelessWidget {
  const SessionRuntimeControls({super.key, required this.controller});

  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.nativeHistory) {
      final canClose = controller.canCloseNativeTask;
      return _RuntimeControlSection(
        title: '原生历史',
        message: _nativeHistoryMessage(controller),
        busy: controller.nativeHistoryBusy,
        actionTitle: canClose
            ? '结束 AA 执行'
            : controller.hasNativeRecovery
            ? '查询恢复状态'
            : '继续任务',
        actionDisabled:
            controller.nativeHistoryBusy ||
            (!canClose &&
                !controller.hasNativeRecovery &&
                !controller.canContinueNativeHistory),
        onAction: () async {
          if (canClose) {
            await controller.endNativeTask();
            return;
          }
          if (controller.hasNativeRecovery) {
            await controller.continueNativeTask();
            return;
          }
          final confirmed = await _confirmNativeContinue(context);
          if (confirmed == true) {
            await controller.continueNativeTask();
          }
        },
      );
    }
    if (!controller.nativeHistory &&
        (controller.canContinueNativeHistory || controller.hasNativeRecovery)) {
      return _RuntimeControlSection(
        title: '执行者已断开',
        message: controller.nativeHistoryError ?? '重新连接后可以继续这个会话，未确认的消息不会自动重发。',
        busy: controller.nativeHistoryBusy,
        actionTitle: controller.hasNativeRecovery ? '查询恢复状态' : '恢复会话',
        actionDisabled: controller.nativeHistoryBusy,
        onAction: () => controller.continueNativeTask(),
      );
    }
    return const SizedBox.shrink();
  }

  String _nativeHistoryMessage(ChatController controller) {
    final explicit = controller.nativeHistoryError;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final runtimeError = controller.runtimeMetadata['error'];
    if (runtimeError is Map) {
      final description =
          stringValue(runtimeError['errorDescription']) ??
          stringValue(runtimeError['message']);
      if (description != null && description.isNotEmpty) return description;
    }
    return '退出 CLI 中对应会话后可在 AA 继续；结束 AA 执行并等待释放后，可切回 CLI。';
  }

  Future<bool?> _confirmNativeContinue(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('继续任务'),
        content: const Text(
          '将保留原生会话身份并写回后续历史。请先退出 CLI 中对应会话，继续期间不要在 CLI 同时打开它。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('已退出 CLI，继续任务'),
          ),
        ],
      ),
    );
  }
}

class _RuntimeControlSection extends StatelessWidget {
  const _RuntimeControlSection({
    required this.title,
    required this.message,
    required this.busy,
    required this.actionTitle,
    required this.actionDisabled,
    required this.onAction,
  });

  final String title;
  final String message;
  final bool busy;
  final String actionTitle;
  final bool actionDisabled;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          SelectableText(
            message,
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 1.7),
                  ),
                ),
              OutlinedButton(
                onPressed: actionDisabled ? null : () => unawaited(onAction()),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 38),
                  foregroundColor: palette.foreground,
                  side: BorderSide(color: palette.stroke),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(actionTitle, style: const TextStyle(fontSize: 14)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
