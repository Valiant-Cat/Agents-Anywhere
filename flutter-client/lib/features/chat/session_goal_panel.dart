import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'chat_controller.dart';

/// Mirrors the compact goal strip rendered above the Swift session composer.
class SessionGoalPanel extends StatelessWidget {
  const SessionGoalPanel({super.key, required this.controller});

  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.goalState;
    final goal = state?.goal;
    if (state == null || goal == null) return const SizedBox.shrink();
    final actions =
        state.freshness == 'fresh' &&
            controller.goalUsable &&
            (controller.session?.takeover ?? false)
        ? state.capabilities?.actions ?? const <String>[]
        : const <String>[];
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: <Widget>[
          const AppSymbol('target', size: 17),
          const SizedBox(width: 8),
          Text(
            _status(goal.status),
            style: TextStyle(color: palette.secondaryText, fontSize: 13),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: controller.working || !actions.contains('edit')
                  ? null
                  : () => unawaited(_editObjective(context, goal)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  goal.objective,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15),
                ),
              ),
            ),
          ),
          if (goal.tokenBudget != null &&
              goal.tokensUsed != null &&
              const <String>{'active', 'budgetLimited'}.contains(goal.status))
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                '${goal.tokensUsed} / ${goal.tokenBudget}',
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 13,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            )
          else if (goal.timeUsedSeconds != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                formatGoalDuration(goal.timeUsedSeconds!),
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 13,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          if (goal.status == 'active' && actions.contains('pause'))
            _GoalIconButton(
              symbol: 'pause',
              label: '暂停目标',
              disabled: controller.working,
              onPressed: () => unawaited(controller.goalAction('pause')),
            ),
          if (const <String>{
                'paused',
                'blocked',
                'usageLimited',
              }.contains(goal.status) &&
              actions.contains('resume'))
            _GoalIconButton(
              symbol: 'play',
              label: '恢复目标',
              disabled: controller.working,
              onPressed: () => unawaited(_confirmResume(context, goal)),
            ),
          if (actions.contains('clear'))
            _GoalIconButton(
              symbol: 'xmark',
              label: '清除目标',
              disabled: controller.working,
              onPressed: () => unawaited(controller.goalAction('clear')),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmResume(BuildContext context, Goal goal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('恢复此目标？'),
        content: Text(goal.objective),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('恢复目标'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.goalAction('resume');
    }
  }

  Future<void> _editObjective(BuildContext context, Goal goal) async {
    final text = TextEditingController(text: goal.objective);
    try {
      final next = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('编辑目标'),
          content: SizedBox(
            width: 420,
            child: TextField(
              controller: text,
              autofocus: true,
              minLines: 4,
              maxLines: 10,
              decoration: const InputDecoration(
                hintText: '目标内容',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: text,
              builder: (context, value, _) {
                final trimmed = value.text.trim();
                return FilledButton(
                  onPressed:
                      controller.working ||
                          trimmed.isEmpty ||
                          trimmed == goal.objective
                      ? null
                      : () => Navigator.of(dialogContext).pop(trimmed),
                  child: const Text('保存'),
                );
              },
            ),
          ],
        ),
      );
      if (next == null || !context.mounted) return;
      await controller.goalAction('edit', objective: next);
    } finally {
      text.dispose();
    }
  }

  static String _status(String value) {
    return switch (value) {
      'active' => '目标进行中',
      'paused' => '目标已暂停',
      'blocked' => '目标受阻',
      'usageLimited' => '目标用量受限',
      'budgetLimited' => '目标预算受限',
      'complete' => '目标已完成',
      'failed' => '目标未完成',
      _ => '目标',
    };
  }
}

class _GoalIconButton extends StatelessWidget {
  const _GoalIconButton({
    required this.symbol,
    required this.label,
    required this.disabled,
    required this.onPressed,
  });

  final String symbol;
  final String label;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: disabled ? 0.42 : 1,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: 44,
          height: 44,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: disabled ? null : onPressed,
            child: Center(child: AppSymbol(symbol, size: 18)),
          ),
        ),
      ),
    );
  }
}
