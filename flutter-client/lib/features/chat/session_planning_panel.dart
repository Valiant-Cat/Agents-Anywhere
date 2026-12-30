import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'chat_controller.dart';

/// Live planning status and draft, placed directly above the composer.
class SessionPlanningPanel extends StatelessWidget {
  const SessionPlanningPanel({super.key, required this.controller});

  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.planning;
    if (state == null) return const SizedBox.shrink();
    final status = <String>[
      if (state.effectiveMode == 'plan') '规划模式',
      if (state.execution != null && state.execution!.status != 'started')
        switch (state.execution!.status) {
          'accepted' => '执行请求已接受，等待原生开始',
          'rejected' => '计划已同意，执行尚未启动',
          _ => '执行结果待核对',
        },
    ];
    final draft = state.draft;
    if (status.isEmpty && draft == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                status.join(' · '),
                style: TextStyle(
                  color: context.palette.secondaryText,
                  fontSize: 13,
                ),
              ),
            ),
          if (draft != null)
            PlanCard(
              key: ValueKey<String>('draft:${draft.planId}:${draft.revision}'),
              draft: draft,
            ),
        ],
      ),
    );
  }
}

/// One finished plan in the timeline.
class SessionPlanTimelineEntry extends StatelessWidget {
  const SessionPlanTimelineEntry({
    super.key,
    required this.plan,
    required this.latestRevision,
    required this.status,
    required this.onRead,
  });

  final PlanDocument plan;
  final int latestRevision;
  final String? status;
  final ValueChanged<PlanDocument> onRead;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (plan.revision < latestRevision) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onRead(plan),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.stroke),
            ),
            child: Row(
              children: <Widget>[
                const AppSymbol('doc.text', size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    <String>[
                      plan.title,
                      '版本 ${plan.revision}',
                      '已修改为版本 $latestRevision',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '打开计划',
                  style: TextStyle(color: palette.secondaryText, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PlanCard(plan: plan, status: status, onRead: onRead),
    );
  }
}

class PlanCard extends StatefulWidget {
  const PlanCard({super.key, this.plan, this.draft, this.status, this.onRead})
    : assert(plan != null || draft != null);

  final PlanDocument? plan;
  final PlanDraft? draft;
  final String? status;
  final ValueChanged<PlanDocument>? onRead;

  @override
  State<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<PlanCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final plan = widget.plan;
    final draft = widget.draft;
    final body = draft == null
        ? planPreviewBody(markdown: plan!.markdown, title: plan.title)
        : draft.content;
    final writing = draft?.contentState == 'drafting';
    final collapsible = plan != null && body.trim().length > 650;
    return AppGlassSurface(
      borderRadius: BorderRadius.circular(24),
      fill: palette.elevatedFill,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AppSymbol(
                  'doc.text',
                  size: 17,
                  color: palette.secondaryText,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (draft != null)
                      Text(
                        writing ? '正在撰写计划' : '计划草稿已中断',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      Text(
                        plan!.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      plan == null
                          ? '正文随原生计划输出更新'
                          : <String>[
                              '版本 ${plan.revision}',
                              if (widget.status?.isNotEmpty == true)
                                widget.status!,
                            ].join(' · '),
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (plan != null)
                TextButton(
                  onPressed: () => widget.onRead?.call(plan),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: palette.foreground,
                  ),
                  child: const Text('打开计划', style: TextStyle(fontSize: 15)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (collapsible && !_expanded)
            ShaderMask(
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: <double>[0, 0.78, 1],
                colors: <Color>[Colors.black, Colors.black, Colors.transparent],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ClipRect(
                  child: _PlanMarkdown(text: body, streaming: writing),
                ),
              ),
            )
          else
            _PlanMarkdown(text: body, streaming: writing),
          if (collapsible)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: AppSymbol(
                  _expanded ? 'chevron.up' : 'chevron.down',
                  size: 14,
                ),
                label: Text(_expanded ? '收起' : '展开全文'),
                style: TextButton.styleFrom(
                  foregroundColor: palette.secondaryText,
                  minimumSize: const Size(44, 44),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlanMarkdown extends StatelessWidget {
  const _PlanMarkdown({required this.text, required this.streaming});

  final String text;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: streaming ? 0.84 : 1,
      duration: const Duration(milliseconds: 240),
      child: MarkdownBody(
        data: text,
        selectable: true,
        styleSheet: planMarkdownStyle(context),
      ),
    );
  }
}

MarkdownStyleSheet planMarkdownStyle(BuildContext context) {
  final palette = context.palette;
  final theme = Theme.of(context);
  return MarkdownStyleSheet.fromTheme(theme).copyWith(
    p: const TextStyle(fontSize: 15, height: 1.42),
    h1: const TextStyle(
      fontSize: 21,
      fontWeight: FontWeight.w700,
      height: 1.25,
    ),
    h2: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.3),
    h3: const TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w700,
      height: 1.35,
    ),
    blockSpacing: 8,
    listIndent: 20,
    code: TextStyle(
      fontFamily: 'Menlo',
      fontSize: 12.5,
      backgroundColor: palette.groupedFill,
      color: palette.foreground,
    ),
    codeblockDecoration: BoxDecoration(
      color: palette.groupedFill,
      borderRadius: BorderRadius.circular(12),
    ),
    codeblockPadding: const EdgeInsets.all(10),
    blockquoteDecoration: BoxDecoration(
      color: palette.groupedFill,
      border: Border(left: BorderSide(color: palette.stroke, width: 3)),
    ),
    blockquotePadding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
  );
}

/// Stops the card repeating a Markdown title already shown in its header.
String planPreviewBody({required String markdown, required String title}) {
  final text = markdown.replaceFirst(RegExp(r'^\s*\n'), '');
  final lines = text.split('\n');
  if (lines.isEmpty) return '';
  var heading = lines.first
      .replaceFirst(RegExp(r'^\s*(?:#{1,6}\s+|[-*+]\s+|\d+[.)]\s+|>\s*)'), '')
      .replaceAll(RegExp(r'`+|\*+|(?<!\w)_+|_+(?!\w)'), '')
      .trim();
  String bare(String value) =>
      value.trim().replaceAll(RegExp(r'^[:：]+|[:：]+$'), '').trim();
  if (heading.isEmpty || bare(heading) != bare(title)) return text;
  return lines.length > 1
      ? lines.skip(1).join('\n').replaceFirst(RegExp(r'^\s*\n'), '')
      : '';
}

Future<void> showPlanReaderSheet(BuildContext context, PlanDocument plan) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: Material(
          color: palette.elevatedFill,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            children: <Widget>[
              SizedBox(
                height: 52,
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const AppSymbol('xmark', size: 19),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        plan.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: IconButton(
                        tooltip: '复制',
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: plan.markdown),
                          );
                          if (!sheetContext.mounted) return;
                          ScaffoldMessenger.maybeOf(sheetContext)?.showSnackBar(
                            const SnackBar(
                              content: Text('计划已复制'),
                              duration: Duration(milliseconds: 900),
                            ),
                          );
                        },
                        icon: const AppSymbol('document.on.document', size: 18),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 0.7, color: palette.stroke),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: MarkdownBody(
                    data: plan.markdown,
                    selectable: true,
                    styleSheet: planMarkdownStyle(sheetContext),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Plan approval panel shown in place of the composer while a review is open.
class SessionPlanReviewPanel extends StatefulWidget {
  const SessionPlanReviewPanel({
    super.key,
    required this.controller,
    required this.target,
  });

  final ChatController controller;
  final PlanningState target;

  @override
  State<SessionPlanReviewPanel> createState() => _SessionPlanReviewPanelState();
}

class _SessionPlanReviewPanelState extends State<SessionPlanReviewPanel> {
  final TextEditingController _feedback = TextEditingController();
  bool _editing = false;
  String? _pending;

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  bool get _open => widget.target.review?.status == 'open';

  String get _trimmedFeedback => _feedback.text.trim();

  bool _allowed(String action) {
    final state = widget.target;
    return state.freshness == 'fresh' &&
        state.epoch.isNotEmpty &&
        (state.capabilities?.actions.contains(action) ?? false) &&
        !widget.controller.working;
  }

  Future<void> _respond(String action) async {
    setState(() => _pending = action);
    final accepted = await widget.controller.respondPlan(
      widget.target,
      action,
      feedback: action == 'request_revision' ? _trimmedFeedback : '',
    );
    if (!mounted) return;
    setState(() {
      _pending = null;
      if (action == 'request_revision' && accepted) {
        _editing = false;
        _feedback.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = widget.target;
    final controller = widget.controller;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: AppGlassSurface(
        borderRadius: BorderRadius.circular(24),
        fill: palette.elevatedFill,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AppSymbol(
                    'checkmark.shield',
                    size: 17,
                    color: palette.secondaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _open ? '是否执行这个计划？' : '计划已同意，执行尚未启动',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '版本 ${state.proposal?.revision ?? 1}',
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                        ),
                      ),
                      if (state.freshness != 'fresh')
                        Text(
                          '原生状态待核对，请刷新后再确认。',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                      if (controller.error?.isNotEmpty == true)
                        Text(
                          controller.error!,
                          style: TextStyle(color: palette.danger, fontSize: 13),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (_editing) ...<Widget>[
              const SizedBox(height: 10),
              TextField(
                controller: _feedback,
                enabled: !controller.working,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(hintText: '说明需要如何调整计划'),
              ),
            ],
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final buttons = <Widget>[
                  if (!_open)
                    _ReviewButton(
                      title: '重试启动',
                      prominent: true,
                      loading:
                          controller.working &&
                          _pending == 'approve_and_execute',
                      disabled: !_allowed('approve_and_execute'),
                      onPressed: () => _respond('approve_and_execute'),
                    )
                  else if (_editing) ...<Widget>[
                    _ReviewButton(
                      title: '取消',
                      disabled: controller.working,
                      onPressed: () {
                        setState(() {
                          _editing = false;
                          _feedback.clear();
                        });
                      },
                    ),
                    _ReviewButton(
                      title: '提交修改意见',
                      prominent: true,
                      loading:
                          controller.working && _pending == 'request_revision',
                      disabled:
                          !_allowed('request_revision') ||
                          _trimmedFeedback.isEmpty,
                      onPressed: () => _respond('request_revision'),
                    ),
                  ] else ...<Widget>[
                    _ReviewButton(
                      title: '暂不执行',
                      loading:
                          controller.working && _pending == 'dismiss_review',
                      disabled: !_allowed('dismiss_review'),
                      onPressed: () => _respond('dismiss_review'),
                    ),
                    _ReviewButton(
                      title: '修改计划',
                      disabled: !_allowed('request_revision'),
                      onPressed: () => setState(() => _editing = true),
                    ),
                    _ReviewButton(
                      title: '同意并执行',
                      prominent: true,
                      loading:
                          controller.working &&
                          _pending == 'approve_and_execute',
                      disabled: !_allowed('approve_and_execute'),
                      onPressed: () => _respond('approve_and_execute'),
                    ),
                  ],
                ];
                if (constraints.maxWidth >= 430) {
                  return Row(
                    children: <Widget>[
                      for (
                        var index = 0;
                        index < buttons.length;
                        index++
                      ) ...<Widget>[
                        if (index > 0) const SizedBox(width: 8),
                        Expanded(child: buttons[index]),
                      ],
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (
                      var index = 0;
                      index < buttons.length;
                      index++
                    ) ...<Widget>[
                      if (index > 0) const SizedBox(height: 8),
                      buttons[index],
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewButton extends StatelessWidget {
  const _ReviewButton({
    required this.title,
    required this.disabled,
    required this.onPressed,
    this.prominent = false,
    this.loading = false,
  });

  final String title;
  final bool disabled;
  final VoidCallback onPressed;
  final bool prominent;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final child = SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Opacity(
            opacity: loading ? 0 : 1,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: prominent
                    ? palette.strongForeground
                    : palette.foreground,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (loading)
            SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 1.7,
                color: prominent
                    ? palette.strongForeground
                    : palette.foreground,
              ),
            ),
        ],
      ),
    );
    final button = prominent
        ? FilledButton(
            onPressed: disabled ? null : onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: palette.strongFill,
              foregroundColor: palette.strongForeground,
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
            ),
            child: child,
          )
        : OutlinedButton(
            onPressed: disabled ? null : onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: palette.foreground,
              side: BorderSide(color: palette.stroke),
              padding: EdgeInsets.zero,
              shape: const StadiumBorder(),
            ),
            child: child,
          );
    return Opacity(opacity: disabled ? 0.45 : 1, child: button);
  }
}
