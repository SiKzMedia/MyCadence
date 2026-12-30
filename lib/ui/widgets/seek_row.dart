import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/l10n.dart';

/// Progress slider with time labels. Dragging shows the target time at once.
class SeekRow extends StatefulWidget {
  const SeekRow({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.enabled = true,
    this.large = false,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final bool enabled;
  final bool large;

  @override
  State<SeekRow> createState() => _SeekRowState();
}

class _SeekRowState extends State<SeekRow> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant SeekRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) _dragValue = null;
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final enabled = widget.enabled && durationMs > 0;
    final actual = durationMs <= 0
        ? 0.0
        : (widget.position.inMilliseconds / durationMs).clamp(0.0, 1.0);
    final shown = (_dragValue ?? actual).clamp(0.0, 1.0);
    final shownPosition = Duration(milliseconds: (shown * durationMs).round());
    final timeStyle = AppText.time.copyWith(
      fontSize: widget.large ? 12.5 : 11.5,
    );
    // Wide enough for long mixes such as "6:10:58" without wrapping.
    final sideWidth = widget.large ? 58.0 : 50.0;
    // Screen reader steps of five percent, like the Material slider.
    const step = 0.05;
    Duration at(double fraction) =>
        Duration(milliseconds: (fraction.clamp(0.0, 1.0) * durationMs).round());

    return Row(
      children: <Widget>[
        SizedBox(
          width: sideWidth,
          child: Text(
            formatClock(shownPosition),
            textAlign: TextAlign.right,
            maxLines: 1,
            softWrap: false,
            style: timeStyle,
          ),
        ),
        Expanded(
          // The slider's own semantics node is replaced by an equivalent one
          // that speaks clock times: a Material slider that switches its
          // enabled state on a page behind an open dialog trips a Flutter
          // semantics assertion, while this node updates cleanly.
          child: Semantics(
            container: true,
            slider: true,
            enabled: enabled,
            focusable: enabled,
            label: tr('Playback position', 'Wiedergabeposition'),
            value: formatClock(shownPosition),
            increasedValue: formatClock(at(shown + step)),
            decreasedValue: formatClock(at(shown - step)),
            onIncrease: enabled ? () => widget.onSeek(at(shown + step)) : null,
            onDecrease: enabled ? () => widget.onSeek(at(shown - step)) : null,
            child: ExcludeSemantics(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: widget.large ? 5 : 4,
                  activeTrackColor: enabled ? AppColors.accent : AppColors.line,
                  inactiveTrackColor: AppColors.surfaceHigh,
                  disabledActiveTrackColor: AppColors.line,
                  disabledInactiveTrackColor: AppColors.lineSoft,
                  thumbColor: AppColors.text,
                  disabledThumbColor: Colors.transparent,
                  overlayColor: AppColors.accent.withValues(alpha: 0.14),
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: widget.large ? 6 : 5.5,
                    disabledThumbRadius: 0,
                    elevation: 0,
                    pressedElevation: 0,
                  ),
                  overlayShape: RoundSliderOverlayShape(
                    overlayRadius: widget.large ? 16 : 13,
                  ),
                  trackShape: const RoundedRectSliderTrackShape(),
                ),
                child: Slider(
                  value: shown,
                  onChanged: enabled
                      ? (value) => setState(() => _dragValue = value)
                      : null,
                  onChangeEnd: enabled
                      ? (value) {
                          setState(() => _dragValue = null);
                          widget.onSeek(
                            Duration(
                              milliseconds: (value * durationMs).round(),
                            ),
                          );
                        }
                      : null,
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: sideWidth,
          child: Text(
            formatClock(widget.duration),
            maxLines: 1,
            softWrap: false,
            style: timeStyle,
          ),
        ),
      ],
    );
  }
}
