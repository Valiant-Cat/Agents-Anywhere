import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/session_extensions.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';
import 'chat_controller.dart';

const double _noticeLineHeight = 20;
const double _noticeTitleHeight = 44;
const double _noticeActionHeight = 50;
const double _noticeCompactHeight = 166;
const double _noticeDockHeight = 190;

class SessionInteractionDock extends StatefulWidget {
  const SessionInteractionDock({super.key, required this.controller});

  final ChatController controller;

  @override
  State<SessionInteractionDock> createState() => _SessionInteractionDockState();
}

class _SessionInteractionDockState extends State<SessionInteractionDock> {
  late PageController _pageController;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      viewportFraction: _noticeCompactHeight / _noticeDockHeight,
    );
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant SessionInteractionDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _pageController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    final items = widget.controller.blockingNotices;
    if (items.isNotEmpty &&
        (_selectedId == null || !items.any((item) => item.id == _selectedId))) {
      _selectedId = items.first.id;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.controller.blockingNotices;
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: _noticeDockHeight,
      child: PageView.builder(
        controller: _pageController,
        scrollDirection: Axis.vertical,
        padEnds: true,
        itemCount: items.length,
        onPageChanged: (value) {
          if (value >= 0 && value < items.length) {
            _selectedId = items[value].id;
            setState(() {});
          }
        },
        itemBuilder: (context, itemIndex) {
          final draft = items[itemIndex];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: SessionInteractionCard(
                  controller: widget.controller,
                  draft: draft,
                  page: items.length > 1
                      ? '${itemIndex + 1}/${items.length}'
                      : null,
                  onExpand: () {
                    unawaited(
                      showSessionNoticesSheet(
                        context,
                        widget.controller,
                        initialNoticeId: draft.id,
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class SessionInteractionCard extends StatelessWidget {
  const SessionInteractionCard({
    super.key,
    required this.controller,
    required this.draft,
    this.page,
    this.onExpand,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final String? page;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final notice = draft.notice;
    final titleColor = notice.severity == 'error'
        ? palette.danger
        : palette.foreground;
    final summary = _summary(draft);
    final status = _status(draft, controller);
    return SizedBox(
      height: _noticeCompactHeight,
      width: double.infinity,
      child: AppGlassSurface(
        borderRadius: BorderRadius.circular(24),
        fill: palette.elevatedFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                height: _noticeTitleHeight,
                child: Row(
                  children: <Widget>[
                    AppSymbol(
                      draft.form == null ? 'checkmark.shield' : 'text.bubble',
                      size: 17,
                      color: titleColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        notice.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.18,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        unawaited(
                          showSessionInteractionDetailsSheet(
                            context,
                            controller,
                            draft.id,
                          ),
                        );
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        foregroundColor: palette.foreground,
                      ),
                      child: const Text('操作详情', style: TextStyle(fontSize: 13)),
                    ),
                    SizedBox(
                      width: 48,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap:
                            onExpand ??
                            () {
                              unawaited(
                                showSessionNoticesSheet(
                                  context,
                                  controller,
                                  initialNoticeId: draft.id,
                                ),
                              );
                            },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const Text('展开', style: TextStyle(fontSize: 13)),
                            if (page != null)
                              Text(
                                page!,
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 11,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: _noticeLineHeight * 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      summary,
                      maxLines: status.isEmpty ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontFamily: notice.interactionType == 'approval'
                            ? 'Menlo'
                            : null,
                        fontSize: 15,
                        height: 20 / 15,
                      ),
                    ),
                    if (status.isNotEmpty)
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.secondaryText,
                          fontSize: 13,
                          height: 20 / 13,
                        ),
                      ),
                  ],
                ),
              ),
              if (notice.type == 'interaction')
                SizedBox(
                  height: _noticeActionHeight,
                  child: _NoticeActions(
                    controller: controller,
                    draft: draft,
                    compact: true,
                    onEdit:
                        onExpand ??
                        () => unawaited(
                          showSessionNoticesSheet(
                            context,
                            controller,
                            initialNoticeId: draft.id,
                          ),
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _summary(NoticeDraft draft) {
    final message = draft.notice.message;
    if (message != null && message.trim().isNotEmpty) return message;
    final questions = draft.form?.questions;
    if (questions != null && questions.isNotEmpty) {
      return questions.first.prompt;
    }
    final contextData = draft.notice.context;
    final command = stringValue(contextData['command']);
    if (command != null && command.isNotEmpty) return command;
    final toolInput = asJsonMap(contextData['toolInput']);
    return stringValue(toolInput['command']) ?? '';
  }

  String _status(NoticeDraft draft, ChatController controller) {
    switch (draft.submission) {
      case NoticeSubmission.sending:
        return '正在提交…';
      case NoticeSubmission.accepted:
        return '已提交，等待 ${controller.agentName}';
      case NoticeSubmission.uncertain:
        return '结果未确认 · 查看详情';
      case NoticeSubmission.unavailable:
        return '此交互已结束';
      case NoticeSubmission.idle:
        break;
    }
    if (draft.isExpiredAt(DateTime.now())) return '此交互已过期';
    if (draft.responseError != null ||
        draft.notice.status == RuntimeNoticeStatus.failed) {
      return '回应失败 · 查看详情';
    }
    if (!controller.socketConnected) return '连接不可用 · 查看详情';
    if (const <RuntimeNoticeStatus>{
      RuntimeNoticeStatus.responding,
      RuntimeNoticeStatus.responseAccepted,
      RuntimeNoticeStatus.resolving,
    }.contains(draft.notice.status)) {
      return '${controller.agentName} 正在处理…';
    }
    final form = draft.form;
    if (form != null) return '${form.questions.length} 个问题';
    return '';
  }
}

class _NoticeActions extends StatelessWidget {
  const _NoticeActions({
    required this.controller,
    required this.draft,
    this.compact = false,
    this.onEdit,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final bool compact;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final layout = NoticeActionPresentation(draft.notice.actions);
    if (compact) {
      return Row(
        children: <Widget>[
          for (final action in layout.direct)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _ActionButton(
                  action: action,
                  draft: draft,
                  controller: controller,
                  compact: true,
                  showSymbol: false,
                  onEdit: onEdit,
                ),
              ),
            ),
          if (layout.more.isNotEmpty)
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: _canUseMore(layout.more)
                    ? () => _showMoreActions(context, layout.more)
                    : null,
                icon: const AppSymbol('ellipsis', size: 16),
                label: const Text('更多', style: TextStyle(fontSize: 15)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: context.palette.stroke),
                  shape: const StadiumBorder(),
                ),
              ),
            ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final intrinsic = draft.notice.actions.length <= 2;
        final buttons = draft.notice.actions
            .map(
              (action) => Padding(
                padding: const EdgeInsets.all(4),
                child: _ActionButton(
                  action: action,
                  draft: draft,
                  controller: controller,
                  onEdit: onEdit,
                ),
              ),
            )
            .toList(growable: false);
        if (intrinsic && constraints.maxWidth >= 430) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.start,
            children: buttons
                .map(
                  (button) => IntrinsicWidth(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 112),
                      child: button,
                    ),
                  ),
                )
                .toList(growable: false),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: buttons,
        );
      },
    );
  }

  bool _canUseMore(List<RuntimeNoticeAction> actions) {
    return !controller.working &&
        (draft.canRespond(fresh: controller.socketConnected) ||
            actions.every((action) => !draft.hasValidInput(action)));
  }

  Future<void> _showMoreActions(
    BuildContext context,
    List<RuntimeNoticeAction> actions,
  ) async {
    RuntimeNoticeAction? selected;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        final palette = sheetContext.palette;
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final action in actions)
                ListTile(
                  leading: AppSymbol(
                    action.actionId == 'reject'
                        ? 'exclamationmark.circle'
                        : 'checkmark',
                    color: action.style == 'danger'
                        ? palette.danger
                        : palette.foreground,
                  ),
                  title: Text(
                    NoticeActionPresentation.title(
                      action,
                      notice: draft.notice,
                    ),
                  ),
                  enabled:
                      !controller.working &&
                      draft.canRespond(fresh: controller.socketConnected) &&
                      draft.hasValidInput(action),
                  onTap: () {
                    selected = action;
                    Navigator.of(sheetContext).pop();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected == null || !context.mounted) return;
    if (!draft.hasValidInput(selected!)) {
      onEdit?.call();
      return;
    }
    await controller.respondNotice(draft.id, selected!);
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.draft,
    required this.controller,
    this.compact = false,
    this.showSymbol = true,
    this.onEdit,
  });

  final RuntimeNoticeAction action;
  final NoticeDraft draft;
  final ChatController controller;
  final bool compact;
  final bool showSymbol;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prominent = action.style == 'primary';
    final danger = action.style == 'danger' || action.actionId == 'reject';
    final foreground = prominent
        ? palette.strongForeground
        : danger
        ? palette.danger
        : palette.foreground;
    final validInput = draft.hasValidInput(action);
    final canRespond = draft.canRespond(fresh: controller.socketConnected);
    final disabled =
        controller.working || !canRespond || (!validInput && onEdit == null);
    final loading = draft.isSending(action);
    return Semantics(
      button: true,
      label: NoticeActionPresentation.title(action, notice: draft.notice),
      hint: !validInput && onEdit != null ? '打开表单，填写后提交' : null,
      child: Opacity(
        opacity: disabled ? 0.45 : 1,
        child: Material(
          color: prominent ? palette.strongFill : palette.groupedFill,
          shape: StadiumBorder(
            side: prominent
                ? BorderSide.none
                : BorderSide(color: palette.stroke),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled || loading
                ? null
                : () {
                    if (!validInput && onEdit != null) {
                      onEdit!();
                    } else {
                      unawaited(controller.respondNotice(draft.id, action));
                    }
                  },
            child: SizedBox(
              height: compact ? 40 : 44,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Opacity(
                    opacity: loading ? 0 : 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (showSymbol) ...<Widget>[
                            AppSymbol(
                              NoticeActionPresentation.symbol(action),
                              size: 16,
                              color: foreground,
                            ),
                            const SizedBox(width: 7),
                          ],
                          Flexible(
                            child: Text(
                              NoticeActionPresentation.title(
                                action,
                                notice: draft.notice,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: foreground,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (loading)
                    SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.7,
                        color: foreground,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SessionInteractionContent extends StatelessWidget {
  const SessionInteractionContent({
    super.key,
    required this.controller,
    required this.draft,
    this.showsContext = false,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final bool showsContext;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final notice = draft.notice;
    final titleColor = notice.severity == 'error'
        ? palette.danger
        : palette.foreground;
    final form = draft.form;
    final otherActions = notice.actions
        .where((action) => action.actionId != form?.actionId)
        .toList(growable: false);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.groupedFill.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AppSymbol(_icon(notice), size: 17, color: titleColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  notice.displayTitle,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (notice.message?.isNotEmpty == true) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              notice.message!,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 15,
                height: 1.35,
              ),
            ),
          ],
          if (showsContext) ...<Widget>[
            const SizedBox(height: 12),
            if (notice.context.isNotEmpty)
              SelectableText(
                const JsonEncoder.withIndent('  ').convert(notice.context),
                style: const TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            if (notice.metadata.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              SelectableText(
                const JsonEncoder.withIndent('  ').convert(notice.metadata),
                style: TextStyle(
                  color: palette.secondaryText,
                  fontFamily: 'Menlo',
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ] else ...<Widget>[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => unawaited(
                showSessionInteractionDetailsSheet(
                  context,
                  controller,
                  draft.id,
                ),
              ),
              icon: const AppSymbol('arrow.up.right.square', size: 15),
              label: const Text('操作详情', style: TextStyle(fontSize: 13)),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                foregroundColor: palette.foreground,
              ),
            ),
          ],
          if (form != null)
            for (final question in form.questions)
              _QuestionFields(
                key: ValueKey<String>('${draft.id}:${question.id}'),
                controller: controller,
                draft: draft,
                question: question,
              ),
          for (final action in otherActions)
            _ActionFormFields(
              key: ValueKey<String>('${draft.id}:${action.actionId}'),
              controller: controller,
              draft: draft,
              action: action,
            ),
          if (notice.type == 'interaction') ...<Widget>[
            const SizedBox(height: 12),
            _NoticeActions(controller: controller, draft: draft, onEdit: null),
          ],
          const SizedBox(height: 12),
          _SubmissionStatus(controller: controller, draft: draft),
          if (draft.responseError?.isNotEmpty == true) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              draft.responseError!,
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }

  String _icon(RuntimeNotice notice) {
    return switch (notice.interactionType) {
      'approval' => 'checkmark.shield',
      'input_request' => 'text.bubble',
      'execution_error' => 'exclamationmark.triangle',
      'confirmation' => 'questionmark.circle',
      _ =>
        notice.severity == 'error' ? 'exclamationmark.circle' : 'info.circle',
    };
  }
}

class _QuestionFields extends StatelessWidget {
  const _QuestionFields({
    super.key,
    required this.controller,
    required this.draft,
    required this.question,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final NoticeInputQuestion question;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = draft.choices[question.id] ?? const <String>{};
    final customSelected = draft.customQuestions.contains(question.id);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (question.header?.isNotEmpty == true) ...<Widget>[
            Text(
              question.header!,
              style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
            ),
            const SizedBox(height: 3),
          ],
          Text(
            question.prompt,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 7),
          for (final option in question.options)
            InkWell(
              onTap: () =>
                  controller.selectNoticeOption(draft.id, question, option.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: <Widget>[
                    AppSymbol(
                      selected.contains(option.id)
                          ? question.multiple
                                ? 'checkmark.square.fill'
                                : 'checkmark.circle.fill'
                          : question.multiple
                          ? 'square'
                          : 'circle',
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            option.label,
                            style: const TextStyle(fontSize: 15),
                          ),
                          if (option.detail?.isNotEmpty == true) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              option.detail!,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (question.allowCustom) ...<Widget>[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 44,
                  height: 44,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => controller.setNoticeCustomSelected(
                      draft.id,
                      question,
                      question.multiple ? !customSelected : true,
                    ),
                    child: Center(
                      child: AppSymbol(
                        customSelected
                            ? question.multiple
                                  ? 'checkmark.square.fill'
                                  : 'checkmark.circle.fill'
                            : question.multiple
                            ? 'square'
                            : 'circle',
                        size: 20,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _BoundTextField(
                    key: ValueKey<String>(
                      '${draft.id}:${question.id}:${draft.notice.revision}',
                    ),
                    initialValue: draft.custom[question.id] ?? '',
                    hintText: '其他回答',
                    onChanged: (value) =>
                        controller.setNoticeCustom(draft.id, question, value),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionFormFields extends StatelessWidget {
  const _ActionFormFields({
    super.key,
    required this.controller,
    required this.draft,
    required this.action,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final RuntimeNoticeAction action;

  @override
  Widget build(BuildContext context) {
    final schema = action.input.schema;
    if (schema == null) {
      if (action.input.required) {
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            '此操作的表单版本暂未支持，请在 Web 中处理。',
            style: TextStyle(
              color: context.palette.secondaryText,
              fontSize: 13,
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }
    final form = NoticeActionForm.parse(
      schema,
      uiSchema: action.input.uiSchema,
    );
    if (form == null || form.fields.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            action.label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          for (final field in form.fields)
            _ActionFormFieldInput(
              key: ValueKey<String>(
                '${draft.id}:${action.actionId}:${field.id}:'
                '${draft.notice.revision}',
              ),
              controller: controller,
              draft: draft,
              action: action,
              field: field,
            ),
        ],
      ),
    );
  }
}

class _ActionFormFieldInput extends StatelessWidget {
  const _ActionFormFieldInput({
    super.key,
    required this.controller,
    required this.draft,
    required this.action,
    required this.field,
  });

  final ChatController controller;
  final NoticeDraft draft;
  final RuntimeNoticeAction action;
  final NoticeActionField field;

  Object? get _value {
    final values = draft.fields[action.actionId];
    return values?.containsKey(field.id) == true
        ? values![field.id]
        : field.defaultValue;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(field.title, style: const TextStyle(fontSize: 15)),
          if (field.detail?.isNotEmpty == true) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              field.detail!,
              style: TextStyle(color: palette.secondaryText, fontSize: 13),
            ),
          ],
          const SizedBox(height: 6),
          _buildInput(context),
        ],
      ),
    );
  }

  Widget _buildInput(BuildContext context) {
    switch (field.kind) {
      case NoticeFieldKind.text:
      case NoticeFieldKind.secureText:
        return _BoundTextField(
          initialValue: stringValue(_value) ?? '',
          hintText: field.title,
          obscureText: field.kind == NoticeFieldKind.secureText,
          autocorrect: false,
          onChanged: (value) => controller.setNoticeField(
            draft.id,
            action.actionId,
            field.id,
            value.isEmpty ? null : value,
          ),
        );
      case NoticeFieldKind.number:
        return _BoundTextField(
          initialValue: stringValue(_value) ?? '',
          hintText: field.title,
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          onChanged: (value) => controller.setNoticeField(
            draft.id,
            action.actionId,
            field.id,
            value.isEmpty ? null : value,
          ),
        );
      case NoticeFieldKind.boolean:
        return SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Switch.adaptive(
              value: boolValue(_value),
              onChanged: (value) => controller.setNoticeField(
                draft.id,
                action.actionId,
                field.id,
                value,
              ),
            ),
          ),
        );
      case NoticeFieldKind.choice:
        return Column(
          children: <Widget>[
            for (final option in field.options)
              InkWell(
                onTap: () => controller.setNoticeField(
                  draft.id,
                  action.actionId,
                  field.id,
                  option,
                ),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      AppSymbol(
                        jsonValuesEqual(_value, option)
                            ? 'checkmark.circle.fill'
                            : 'circle',
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          stringValue(option) ?? '',
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      case NoticeFieldKind.choices:
        final selected = _value is List
            ? List<Object?>.from(_value as List)
            : const <Object?>[];
        return Column(
          children: <Widget>[
            for (final option in field.options)
              InkWell(
                onTap: () {
                  final next = List<Object?>.from(selected);
                  final index = next.indexWhere(
                    (item) => jsonValuesEqual(item, option),
                  );
                  if (index >= 0) {
                    next.removeAt(index);
                  } else {
                    next.add(option);
                  }
                  controller.setNoticeField(
                    draft.id,
                    action.actionId,
                    field.id,
                    next,
                  );
                },
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      AppSymbol(
                        selected.any((item) => jsonValuesEqual(item, option))
                            ? 'checkmark.square.fill'
                            : 'square',
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          stringValue(option) ?? '',
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
    }
  }
}

class _BoundTextField extends StatefulWidget {
  const _BoundTextField({
    super.key,
    required this.initialValue,
    required this.hintText,
    required this.onChanged,
    this.obscureText = false,
    this.autocorrect = true,
    this.keyboardType,
  });

  final String initialValue;
  final String hintText;
  final ValueChanged<String> onChanged;
  final bool obscureText;
  final bool autocorrect;
  final TextInputType? keyboardType;

  @override
  State<_BoundTextField> createState() => _BoundTextFieldState();
}

class _BoundTextFieldState extends State<_BoundTextField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void didUpdateWidget(covariant _BoundTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        _controller.text != widget.initialValue) {
      _controller.value = _controller.value.copyWith(
        text: widget.initialValue,
        selection: TextSelection.collapsed(offset: widget.initialValue.length),
        composing: TextRange.empty,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TextField(
      controller: _controller,
      obscureText: widget.obscureText,
      autocorrect: widget.autocorrect,
      enableSuggestions: widget.autocorrect,
      keyboardType: widget.keyboardType,
      onChanged: widget.onChanged,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        hintText: widget.hintText,
        filled: true,
        fillColor: palette.groupedFill.withValues(alpha: 0.7),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.stroke),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.foreground, width: 1),
        ),
      ),
    );
  }
}

class _SubmissionStatus extends StatelessWidget {
  const _SubmissionStatus({required this.controller, required this.draft});

  final ChatController controller;
  final NoticeDraft draft;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = TextStyle(color: palette.secondaryText, fontSize: 13);
    if (draft.submission == NoticeSubmission.accepted) {
      return Text('回应已提交，等待 Agent 确认', style: style);
    }
    if (draft.submission == NoticeSubmission.sending) {
      return Text('正在提交回应…', style: style);
    }
    if (draft.isExpiredAt(DateTime.now())) {
      return Text('此交互已过期，等待 Agent 更新状态。', style: style);
    }
    if (!controller.socketConnected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('网络已断开，已填写的内容会保留。', style: style),
          TextButton(onPressed: controller.refresh, child: const Text('刷新状态')),
        ],
      );
    }
    if (draft.submission == NoticeSubmission.uncertain) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('回应结果未确认，不会自动重试。', style: style),
          TextButton(
            onPressed: controller.refresh,
            child: const Text('重新检查状态'),
          ),
          TextButton(
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('回应结果尚未确认'),
                  content: const Text('再次回应前，请确认 Agent 仍在等待此操作。'),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: const Text('已检查，允许再次回应'),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                controller.acknowledgeUncertainNotice(draft.id);
              }
            },
            child: const Text('处理未确认的回应'),
          ),
        ],
      );
    }
    if (const <RuntimeNoticeStatus>{
      RuntimeNoticeStatus.responding,
      RuntimeNoticeStatus.responseAccepted,
      RuntimeNoticeStatus.resolving,
    }.contains(draft.notice.status)) {
      return Text('${controller.agentName} 正在处理回应…', style: style);
    }
    if (draft.notice.status == RuntimeNoticeStatus.failed) {
      return Text('上次回应未完成，请检查后重新选择。', style: style);
    }
    return const SizedBox.shrink();
  }
}

Future<void> showSessionNoticesSheet(
  BuildContext context,
  ChatController controller, {
  String? initialNoticeId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 0.86,
        child: Material(
          color: sheetContext.palette.elevatedFill,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            children: <Widget>[
              _SheetHeader(
                title: '交互与通知',
                onClose: () => Navigator.of(sheetContext).pop(),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    final notices = controller.visibleNotices;
                    if (notices.isEmpty) {
                      return Center(
                        child: Text(
                          '当前没有交互或通知',
                          style: TextStyle(
                            color: context.palette.secondaryText,
                          ),
                        ),
                      );
                    }
                    final ordered = <NoticeDraft>[
                      ...notices.where((item) => item.id == initialNoticeId),
                      ...notices.where((item) => item.id != initialNoticeId),
                    ];
                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: ordered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 16),
                      itemBuilder: (context, index) {
                        return SessionInteractionContent(
                          key: ValueKey<String>(ordered[index].id),
                          controller: controller,
                          draft: ordered[index],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showSessionInteractionDetailsSheet(
  BuildContext context,
  ChatController controller,
  String noticeId,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 0.84,
        child: Material(
          color: sheetContext.palette.elevatedFill,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            children: <Widget>[
              _SheetHeader(
                title: '操作详情',
                onClose: () => Navigator.of(sheetContext).pop(),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    NoticeDraft? draft;
                    for (final candidate in controller.noticeDrafts) {
                      if (candidate.id == noticeId) {
                        draft = candidate;
                        break;
                      }
                    }
                    if (draft == null) {
                      return Center(
                        child: Text(
                          '这个交互已不可用',
                          style: TextStyle(
                            color: context.palette.secondaryText,
                          ),
                        ),
                      );
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SessionInteractionContent(
                        controller: controller,
                        draft: draft,
                        showsContext: true,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              const SizedBox(width: 52),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                height: 44,
                child: AppToolbarButton(
                  symbol: 'xmark',
                  tooltip: '关闭',
                  iconSize: 19,
                  onPressed: onClose,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 0.7, color: palette.stroke),
      ],
    );
  }
}
