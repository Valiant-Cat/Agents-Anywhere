import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme/app_theme.dart';

/// Native game-style wordmark mirrored from `AAWordmark.swift`.
class AAWordmark extends StatelessWidget {
  const AAWordmark({super.key, this.fontSize = 42, this.color});

  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      'Agents Anywhere\u2009',
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        color: color ?? context.palette.foreground,
        fontFamily: 'Caveat',
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        height: 1,
        letterSpacing: 0,
      ),
    );
  }
}

/// Maps the SF Symbol names used by the Swift client to the same Lucide marks
/// already shipped in the Web client.
class AppSymbol extends StatelessWidget {
  const AppSymbol(this.name, {super.key, this.size = 20, this.color});

  final String name;
  final double size;
  final Color? color;

  static const Map<String, IconData> _icons = <String, IconData>{
    'archivebox': LucideIcons.archive,
    'arrow.clockwise': LucideIcons.refreshCw,
    'arrow.counterclockwise': LucideIcons.rotateCcw,
    'arrow.down': LucideIcons.arrowDown,
    'arrow.down.document': LucideIcons.fileDown,
    'arrow.down.to.line': LucideIcons.download,
    'arrow.left': LucideIcons.arrowLeft,
    'arrow.right': LucideIcons.arrowRight,
    'arrow.triangle.2.circlepath': LucideIcons.refreshCw,
    'arrow.triangle.branch': LucideIcons.gitBranch,
    'arrow.trianglehead.clockwise': LucideIcons.refreshCw,
    'arrow.turn.down.right': LucideIcons.cornerDownRight,
    'arrow.up': LucideIcons.arrowUp,
    'arrow.up.circle': LucideIcons.arrowUp,
    'arrow.up.right': LucideIcons.arrowUpRight,
    'arrow.up.right.square': LucideIcons.externalLink,
    'arrow.uturn.backward': LucideIcons.undo2,
    'bolt': LucideIcons.zap,
    'bolt.horizontal.circle': LucideIcons.unplug,
    'bot': LucideIcons.bot,
    'bubble.left.and.bubble.right': LucideIcons.messagesSquare,
    'camera': LucideIcons.camera,
    'checkmark': LucideIcons.check,
    'checkmark.circle': LucideIcons.circleCheck,
    'checkmark.circle.badge.questionmark': LucideIcons.circleHelp,
    'checkmark.circle.fill': LucideIcons.circleCheck,
    'checkmark.shield': LucideIcons.shieldCheck,
    'checkmark.square': LucideIcons.squareCheck,
    'checkmark.square.fill': LucideIcons.squareCheck,
    'chevron.down': LucideIcons.chevronDown,
    'chevron.left': LucideIcons.chevronLeft,
    'chevron.right': LucideIcons.chevronRight,
    'chevron.up': LucideIcons.chevronUp,
    'circle': LucideIcons.circle,
    'circle.lefthalf.filled': LucideIcons.sunMoon,
    'clock': LucideIcons.clock3,
    'clock.arrow.circlepath': LucideIcons.history,
    'cloud': LucideIcons.cloud,
    'command': LucideIcons.command,
    'curlybraces': LucideIcons.braces,
    'desktopcomputer': LucideIcons.monitor,
    'desktopcomputer.and.arrow.down': LucideIcons.monitorDown,
    'doc': LucideIcons.file,
    'doc.badge.ellipsis': LucideIcons.fileQuestionMark,
    'doc.badge.gearshape': LucideIcons.filePenLine,
    'doc.on.doc': LucideIcons.copy,
    'doc.richtext': LucideIcons.fileText,
    'doc.text': LucideIcons.fileText,
    'doc.text.image': LucideIcons.fileImage,
    'doc.text.magnifyingglass': LucideIcons.fileCode,
    'doc.zipper': LucideIcons.fileArchive,
    'document.on.document': LucideIcons.copy,
    'ellipsis': LucideIcons.ellipsis,
    'ellipsis.circle': LucideIcons.ellipsis,
    'envelope': LucideIcons.mail,
    'exclamationmark.circle': LucideIcons.circleAlert,
    'exclamationmark.shield': LucideIcons.shieldAlert,
    'exclamationmark.triangle': LucideIcons.triangleAlert,
    'eye': LucideIcons.eye,
    'eye.slash': LucideIcons.eyeOff,
    'folder': LucideIcons.folder,
    'folder.badge.plus': LucideIcons.folderPlus,
    'folder.fill': LucideIcons.folderOpen,
    'gearshape': LucideIcons.settings,
    'globe': LucideIcons.globe,
    'hammer': LucideIcons.hammer,
    'hand.raised': LucideIcons.hand,
    'image': LucideIcons.image,
    'info.circle': LucideIcons.info,
    'key': LucideIcons.keyRound,
    'key.horizontal': LucideIcons.keyRound,
    'line.3.horizontal.decrease': LucideIcons.listFilter,
    'link': LucideIcons.link,
    'magnifyingglass': LucideIcons.search,
    'minus.circle': LucideIcons.circleMinus,
    'moon': LucideIcons.moon,
    'music.note': LucideIcons.fileAudio,
    'network': LucideIcons.globe,
    'network.slash': LucideIcons.wifiOff,
    'number': LucideIcons.hash,
    'paperclip': LucideIcons.paperclip,
    'paperplane': LucideIcons.send,
    'pause': LucideIcons.pause,
    'pencil': LucideIcons.pencil,
    'person.2': LucideIcons.bot,
    'person.crop.circle': LucideIcons.circleUser,
    'person.text.rectangle': LucideIcons.contactRound,
    'photo': LucideIcons.image,
    'photo.on.rectangle': LucideIcons.images,
    'pin': LucideIcons.pin,
    'pin.fill': LucideIcons.pin,
    'pin.slash': LucideIcons.pinOff,
    'play': LucideIcons.play,
    'plus': LucideIcons.plus,
    'puzzlepiece.extension': LucideIcons.puzzle,
    'qrcode.viewfinder': LucideIcons.qrCode,
    'rectangle.portrait.and.arrow.forward': LucideIcons.logOut,
    'server.rack': LucideIcons.server,
    'sidebar.left': LucideIcons.panelLeft,
    'slider.horizontal.3': LucideIcons.slidersHorizontal,
    'sparkle': LucideIcons.sparkles,
    'sparkles': LucideIcons.sparkles,
    'square': LucideIcons.square,
    'square.and.arrow.up': LucideIcons.share,
    'square.and.pencil': LucideIcons.squarePen,
    'square.fill': LucideIcons.square,
    'stop.fill': LucideIcons.square,
    'sun.max': LucideIcons.sun,
    'tablecells': LucideIcons.fileSpreadsheet,
    'target': LucideIcons.target,
    'terminal': LucideIcons.squareTerminal,
    'text.bubble': LucideIcons.messageSquareText,
    'trash': LucideIcons.trash2,
    'tray.and.arrow.up': LucideIcons.archiveRestore,
    'tray.full': LucideIcons.inbox,
    'video': LucideIcons.fileVideo,
    'wifi': LucideIcons.wifi,
    'wifi.exclamationmark': LucideIcons.wifiOff,
    'wifi.slash': LucideIcons.wifiOff,
    'xmark': LucideIcons.x,
    'xmark.circle': LucideIcons.circleX,
    'xmark.circle.fill': LucideIcons.circleX,
  };

  @override
  Widget build(BuildContext context) {
    return Icon(
      _icons[name] ?? LucideIcons.circleHelp,
      size: size,
      color: color ?? context.palette.foreground,
    );
  }
}

class SessionAgentIcon extends StatelessWidget {
  const SessionAgentIcon({
    super.key,
    required this.runtime,
    this.runtimeKind,
    this.size = 18,
    this.color,
  });

  final String runtime;
  final String? runtimeKind;
  final double size;
  final Color? color;

  String? get _asset {
    final raw =
        (runtimeKind?.trim().isNotEmpty == true ? runtimeKind! : runtime)
            .toLowerCase()
            .replaceAll(RegExp(r'[\s_-]+'), '');
    return switch (raw) {
      'pi' => 'assets/agents/pi.svg',
      'codex' => 'assets/agents/codex.svg',
      'claude' || 'claudecode' => 'assets/agents/claude_code.svg',
      'dsh' || 'deepseek' || 'deepseekharness' => 'assets/agents/deepseek.svg',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    if (asset == null) {
      return SizedBox(
        width: size,
        height: size,
        child: AppSymbol('bot', size: size, color: color),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        asset,
        width: size,
        height: size,
        colorFilter: color == null
            ? null
            : ColorFilter.mode(color!, BlendMode.srcIn),
      ),
    );
  }
}

class AccountAvatarView extends StatelessWidget {
  const AccountAvatarView({
    super.key,
    required this.displayName,
    this.size = 38,
    this.imageUrl,
  });

  final String displayName;
  final double size;
  final String? imageUrl;

  String get _initial {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: const Color(0xFF1FA862),
      child: Center(
        child: Text(
          _initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: (size * 0.38).clamp(14, 32),
            fontWeight: FontWeight.w600,
            height: 1,
          ),
        ),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: imageUrl?.trim().isNotEmpty == true
            ? Image.network(
                imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }
}

class AppGlassButton extends StatelessWidget {
  const AppGlassButton({
    super.key,
    this.title,
    this.symbol,
    this.style = AppGlassButtonStyle.regular,
    this.isLoading = false,
    this.disabled = false,
    this.maxWidth = double.infinity,
    this.onPressed,
  });

  final String? title;
  final String? symbol;
  final AppGlassButtonStyle style;
  final bool isLoading;
  final bool disabled;
  final double? maxWidth;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final prominent = style == AppGlassButtonStyle.prominent;
    final foreground = prominent
        ? palette.strongForeground
        : palette.foreground;
    final circular = title == null;
    final radius = BorderRadius.circular(circular ? 999 : 999);
    final label = Row(
      mainAxisSize: circular ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (symbol != null) AppSymbol(symbol!, size: 18, color: foreground),
        if (symbol != null && title != null) const SizedBox(width: 10),
        if (title != null)
          Flexible(
            child: Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                height: 1.15,
                letterSpacing: 0,
              ),
            ),
          ),
      ],
    );
    final content = Opacity(
      opacity: isLoading ? 0 : 1,
      child: SizedBox(
        height: 50,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: circular ? 13 : 18,
            vertical: 0,
          ),
          child: label,
        ),
      ),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth ?? double.infinity,
        minWidth: circular ? 50 : 0,
      ),
      child: Opacity(
        opacity: disabled ? 0.45 : 1,
        child: Material(
          color: prominent ? palette.strongFill : palette.groupedFill,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: prominent
                ? BorderSide.none
                : BorderSide(color: palette.stroke),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled || isLoading ? null : onPressed,
            customBorder: RoundedRectangleBorder(borderRadius: radius),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                content,
                if (isLoading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: foreground,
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

enum AppGlassButtonStyle { regular, prominent }

class AppToolbarButton extends StatelessWidget {
  const AppToolbarButton({
    super.key,
    required this.symbol,
    required this.tooltip,
    this.onPressed,
    this.size = 44,
    this.iconSize = 20,
  });

  final String symbol;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: size,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Center(child: AppSymbol(symbol, size: iconSize)),
          ),
        ),
      ),
    );
  }
}

class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key, this.onPressed, this.disabled = false});

  final VoidCallback? onPressed;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    return AppToolbarButton(
      symbol: 'xmark',
      tooltip: '关闭',
      iconSize: 19,
      onPressed: disabled ? null : onPressed,
    );
  }
}
