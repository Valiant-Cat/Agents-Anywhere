import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/models.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/workspace_path.dart';
import '../../widgets/app_symbol.dart';

class WorkspaceFilePreviewSheet extends StatefulWidget {
  const WorkspaceFilePreviewSheet({
    super.key,
    required this.api,
    required this.connectorId,
    required this.root,
    required this.path,
    this.canRead = true,
  });

  final ApiClient api;
  final String connectorId;
  final String root;
  final String path;
  final bool canRead;

  @override
  State<WorkspaceFilePreviewSheet> createState() =>
      _WorkspaceFilePreviewSheetState();
}

class _WorkspaceFilePreviewSheetState extends State<WorkspaceFilePreviewSheet> {
  late final WorkspaceFileReference _reference;
  WebViewController? _controller;
  Uri? _url;
  String? _error;
  bool _loading = true;
  bool _openingBrowser = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _reference = WorkspaceFileReference.parse(widget.path);
    unawaited(_loadPreview());
  }

  Future<Uri> _preparePreviewUri() async {
    final token = await widget.api.workspacePreviewToken(
      connectorId: widget.connectorId,
      root: widget.root,
      path: _reference.path,
    );
    final previewToken = stringValue(token['previewToken']);
    if (previewToken == null || previewToken.isEmpty) {
      throw const AppException('预览令牌无效');
    }
    return widget.api.workspacePreviewUri(
      previewToken: previewToken,
      name: workspaceName(_reference.path),
      line: _reference.line,
      column: _reference.column,
    );
  }

  Future<void> _loadPreview() async {
    if (!widget.canRead) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
          _controller = null;
          _url = null;
        });
      }
      return;
    }
    final attempt = ++_attempt;
    setState(() {
      _loading = true;
      _error = null;
      _url = null;
      _controller = null;
    });
    try {
      final url = await _preparePreviewUri();
      if (!mounted || attempt != _attempt) return;
      final palette = context.palette;
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(palette.background)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (url) {
              if (!mounted || attempt != _attempt) return;
              setState(() {
                _loading = true;
                _error = null;
              });
            },
            onPageFinished: (url) {
              if (!mounted || attempt != _attempt) return;
              setState(() => _loading = false);
            },
            onWebResourceError: (error) {
              if (!mounted ||
                  attempt != _attempt ||
                  error.isForMainFrame == false) {
                return;
              }
              setState(() {
                _loading = false;
                _error = error.description;
              });
            },
            onNavigationRequest: (request) {
              final target = Uri.tryParse(request.url);
              if (target == null) return NavigationDecision.prevent;
              final scheme = target.scheme.toLowerCase();
              if (const <String>{'about', 'blob', 'data'}.contains(scheme)) {
                return NavigationDecision.navigate;
              }
              if (scheme != 'http' && scheme != 'https') {
                return NavigationDecision.prevent;
              }
              final base = Uri.parse(widget.api.serverUrl);
              final sameOrigin =
                  target.scheme == base.scheme &&
                  target.host == base.host &&
                  target.port == base.port;
              if (sameOrigin) return NavigationDecision.navigate;
              if (request.isMainFrame) {
                unawaited(
                  launchUrl(target, mode: LaunchMode.externalApplication),
                );
                return NavigationDecision.prevent;
              }
              return NavigationDecision.prevent;
            },
          ),
        )
        ..loadRequest(url);
      setState(() {
        _url = url;
        _controller = controller;
      });
    } on AppException catch (error) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _openInBrowser() async {
    if (!widget.canRead || _openingBrowser) return;
    setState(() => _openingBrowser = true);
    try {
      final url = await _preparePreviewUri();
      if (!mounted) return;
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showNotice('无法打开浏览器，请重试。');
      }
    } on AppException catch (error) {
      if (mounted) _showNotice(error.message);
    } catch (error) {
      if (mounted) _showNotice('无法打开浏览器：$error');
    } finally {
      if (mounted) setState(() => _openingBrowser = false);
    }
  }

  void _showNotice(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = workspaceName(_reference.path);
    return Material(
      color: palette.background,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 52,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 92,
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: Tooltip(
                          message: '关闭',
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(context).pop(),
                            child: const Center(
                              child: AppSymbol('xmark', size: 19),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: Tooltip(
                          message: '重新加载',
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: widget.canRead && !_loading
                                ? () => unawaited(_loadPreview())
                                : null,
                            child: Center(
                              child: AppSymbol(
                                'arrow.clockwise',
                                size: 17,
                                color: widget.canRead && !_loading
                                    ? palette.foreground
                                    : palette.secondaryText.withValues(
                                        alpha: 0.42,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Text(
                    name.isEmpty ? '文件预览' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Tooltip(
                        message: '在浏览器中打开',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: widget.canRead && !_openingBrowser
                              ? () => unawaited(_openInBrowser())
                              : null,
                          child: Center(
                            child: _openingBrowser
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                    ),
                                  )
                                : AppSymbol(
                                    'arrow.up.right.square',
                                    size: 18,
                                    color: widget.canRead
                                        ? palette.foreground
                                        : palette.secondaryText.withValues(
                                            alpha: 0.42,
                                          ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 0.7, color: palette.stroke),
          Expanded(
            child: Stack(
              children: <Widget>[
                if (_controller != null && _url != null)
                  Positioned.fill(
                    child: WebViewWidget(
                      key: ValueKey<String>(_url.toString()),
                      controller: _controller!,
                    ),
                  ),
                if (_error != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: palette.background,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                AppSymbol(
                                  'doc',
                                  size: 30,
                                  color: palette.secondaryText,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  '无法预览文件',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.secondaryText,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                OutlinedButton(
                                  onPressed: widget.canRead
                                      ? () => unawaited(_loadPreview())
                                      : null,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_loading && _error == null)
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.elevatedFill.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.stroke, width: 0.7),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.7,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Text(
                              '加载预览…',
                              style: TextStyle(fontSize: 13.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (!widget.canRead)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ColoredBox(
                      color: palette.elevatedFill,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            '设备或网络已离线，恢复连接后可重新加载。',
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showWorkspaceFilePreview(
  BuildContext context, {
  required ApiClient api,
  required String connectorId,
  required String root,
  required String path,
  bool canRead = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: WorkspaceFilePreviewSheet(
          api: api,
          connectorId: connectorId,
          root: root,
          path: path,
          canRead: canRead,
        ),
      );
    },
  );
}
