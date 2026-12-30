import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';

/// Builds a widget and rebuilds it when the mouse enters or leaves.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(context, _hovered),
    );
  }
}

/// Shows an animated modal dialog that respects the motion settings.
Future<T?> showMotionDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? barrierLabel,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel ?? tr('Close', 'Schließen'),
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: AppMotion.dialog,
    pageBuilder: (dialogContext, _, _) => builder(dialogContext),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Round icon button with tooltip, hover and keyboard focus support.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.size = 38,
    this.iconSize = 20,
    this.active = false,
    this.activeColor,
    this.color = AppColors.textDim,
    this.background,
    this.hoverBackground,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool active;
  final Color? activeColor;
  final Color color;
  final Color? background;
  final Color? hoverBackground;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground = !enabled
        ? AppColors.faint.withValues(alpha: 0.7)
        : active
        ? (activeColor ?? AppColors.accent)
        : color;
    final button = Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: Material(
          color: background ?? Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            hoverColor: background == null
                ? Colors.white.withValues(alpha: 0.07)
                : (hoverBackground ?? AppColors.surfaceHigh),
            splashColor: Colors.white.withValues(alpha: 0.08),
            focusColor: Colors.white.withValues(alpha: 0.1),
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, size: iconSize, color: foreground),
            ),
          ),
        ),
      ),
    );
    return button;
  }
}

/// Accent-filled round play or pause button.
class PlayCircleButton extends StatelessWidget {
  const PlayCircleButton({
    super.key,
    required this.playing,
    required this.onPressed,
    this.size = 46,
    this.tooltip,
    this.icon,
    this.busy = false,
  });

  final bool playing;
  final VoidCallback? onPressed;
  final double size;
  final String? tooltip;
  final IconData? icon;

  /// Shows a spinner instead of the icon while a stream is being resolved.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final resolvedTooltip =
        tooltip ?? (playing ? 'Pause' : tr('Play', 'Abspielen'));
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: resolvedTooltip,
      child: HoverBuilder(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        builder: (context, hovered) {
          final background = !enabled && !busy
              ? AppColors.accent.withValues(alpha: 0.28)
              : hovered
              ? AppColors.accentHover
              : AppColors.accent;
          return AnimatedScale(
            scale: hovered && enabled ? 1.05 : 1,
            duration: AppMotion.duration(140),
            curve: Curves.easeOut,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // Soft accent halo when "Accent glow" is on.
                boxShadow: AppLook.accentGlow && enabled
                    ? <BoxShadow>[
                        BoxShadow(
                          color: AppColors.accent.withValues(
                            alpha: hovered ? 0.5 : 0.34,
                          ),
                          blurRadius: hovered ? 28 : 20,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Material(
                color: background,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? onPressed : null,
                  splashColor: Colors.black.withValues(alpha: 0.12),
                  highlightColor: Colors.black.withValues(alpha: 0.08),
                  focusColor: Colors.black.withValues(alpha: 0.12),
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: busy
                        ? Center(
                            child: SizedBox(
                              width: size * 0.4,
                              height: size * 0.4,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: AppColors.accentInk,
                              ),
                            ),
                          )
                        : Icon(
                            icon ??
                                (playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded),
                            size: size * 0.54,
                            color: enabled
                                ? AppColors.accentInk
                                : AppColors.accentInk.withValues(alpha: 0.5),
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Rounded text button in the primary or secondary style.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = true,
    this.dense = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final height = dense ? 38.0 : 46.0;
    final padding = dense
        ? const EdgeInsets.symmetric(horizontal: 16)
        : const EdgeInsets.symmetric(horizontal: 22);
    final text = Text(
      label,
      style: TextStyle(
        fontFamily: AppText.family,
        fontSize: dense ? 13 : 14,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.1,
        color: primary
            ? AppColors.accentInk
            : onPressed == null
            ? AppColors.faint
            : AppColors.text,
      ),
    );
    final iconWidget = Icon(
      icon,
      size: dense ? 17 : 19,
      color: primary
          ? AppColors.accentInk
          : onPressed == null
          ? AppColors.faint
          : AppColors.text,
    );
    if (primary) {
      final button = FilledButton.icon(
        onPressed: onPressed,
        icon: iconWidget,
        label: text,
        style: FilledButton.styleFrom(
          minimumSize: Size(0, height),
          padding: padding,
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.accentInk,
          disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.25),
          disabledForegroundColor: AppColors.accentInk.withValues(alpha: 0.45),
          shape: const StadiumBorder(),
          elevation: 0,
        ),
      );
      if (!AppLook.accentGlow || onPressed == null) return button;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(height),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: AppColors.accent.withValues(alpha: 0.3),
              blurRadius: 20,
              spreadRadius: 1,
            ),
          ],
        ),
        child: button,
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: iconWidget,
      label: text,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, height),
        padding: padding,
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.faint,
        side: BorderSide(color: AppColors.line),
        shape: const StadiumBorder(),
        elevation: 0,
      ),
    );
  }
}

/// Small selectable pill used for filters.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.text : AppColors.surface,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: selected
            ? Colors.black.withValues(alpha: 0.06)
            : AppColors.surfaceHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.accentInk : AppColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet inline text link with an arrow-free label.
class TextLink extends StatelessWidget {
  const TextLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: AppText.family,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Section title with an optional action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.subtitle,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: AppText.section),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 3),
                Text(subtitle!, style: AppText.small),
              ],
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextLink(label: actionLabel!, onTap: onAction!),
      ],
    );
  }
}

/// Page heading with a title and optional summary.
class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: AppText.display),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(subtitle!, style: AppText.body),
              ],
            ],
          ),
        ),
        if (trailing != null) ...<Widget>[const SizedBox(width: 16), trailing!],
      ],
    );
  }
}

/// Shows a styled snackbar above the player bar.
void showAppSnack(
  BuildContext context,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final hasAction = actionLabel != null && onAction != null;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.menu,
        elevation: 8,
        duration: Duration(seconds: hasAction ? 6 : 3),
        action: hasAction
            ? SnackBarAction(
                label: actionLabel,
                textColor: AppColors.accent,
                onPressed: onAction,
              )
            : null,
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 106),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: error
                ? AppColors.danger.withValues(alpha: 0.45)
                : AppColors.line,
          ),
        ),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              size: 18,
              color: error ? AppColors.danger : AppColors.accent,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                message,
                style: const TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
}

/// Small uppercase-free metadata pill.
class MetaBadge extends StatelessWidget {
  const MetaBadge({
    super.key,
    required this.label,
    this.icon,
    this.foreground = AppColors.textDim,
    this.background,
  });

  final String label;
  final IconData? icon;
  final Color foreground;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background ?? AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.line.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 6),
          ],
          // Long labels such as album names shorten with an ellipsis instead
          // of overflowing the row on narrow screens.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppText.family,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
