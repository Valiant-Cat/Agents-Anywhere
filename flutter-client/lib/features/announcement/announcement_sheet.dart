import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_symbol.dart';

Future<void> showAnnouncementSheet(
  BuildContext context,
  PublicAnnouncement announcement,
) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: AnnouncementSheet(announcement: announcement),
      ),
    ),
  );
}

class AnnouncementSheet extends StatelessWidget {
  const AnnouncementSheet({super.key, required this.announcement});

  final PublicAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    final published = announcement.publishedDate?.toLocal();
    return Scaffold(
      backgroundColor: palette.background,
      body: Column(
        children: <Widget>[
          SizedBox(height: padding.top),
          SizedBox(
            height: 44,
            child: Stack(
              children: <Widget>[
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: SheetCloseButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                const Center(
                  child: Text(
                    '公告',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (published != null) ...<Widget>[
                        Text(
                          '发布于 ${_formatDate(published)}',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      MarkdownBody(
                        data: announcement.markdown,
                        selectable: true,
                        styleSheet:
                            MarkdownStyleSheet.fromTheme(
                              Theme.of(context),
                            ).copyWith(
                              p: TextStyle(
                                color: palette.foreground,
                                fontSize: 16,
                                height: 1.5,
                              ),
                              a: TextStyle(
                                color: palette.info,
                                decoration: TextDecoration.underline,
                              ),
                              code: TextStyle(
                                color: palette.foreground,
                                backgroundColor: palette.groupedFill,
                                fontFamily: 'monospace',
                                fontSize: 14,
                              ),
                              codeblockDecoration: BoxDecoration(
                                color: palette.groupedFill,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              blockquoteDecoration: BoxDecoration(
                                color: palette.groupedFill,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              blockquotePadding: const EdgeInsets.all(12),
                            ),
                        onTapLink: (_, href, _) {
                          final uri = href == null ? null : Uri.tryParse(href);
                          if (uri != null && uri.hasScheme) {
                            unawaited(
                              launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + padding.bottom),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: AppGlassButton(
                  title: '我知道了',
                  symbol: 'checkmark',
                  style: AppGlassButtonStyle.prominent,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDate(DateTime value) {
  final minute = value.minute.toString().padLeft(2, '0');
  final hour = value.hour.toString().padLeft(2, '0');
  return '${value.year}年${value.month}月${value.day}日 $hour:$minute';
}
