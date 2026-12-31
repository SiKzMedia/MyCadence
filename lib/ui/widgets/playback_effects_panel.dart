import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../models/playback_effects.dart';
import '../../state/player_controller.dart';
import 'controls.dart';

/// Icon button for the player bar that opens the movable pitch and BPM panel.
class EffectsButton extends StatefulWidget {
  const EffectsButton({super.key, required this.player, this.compact = false});

  final PlayerController player;

  /// Smaller variant for the compact player bar.
  final bool compact;

  @override
  State<EffectsButton> createState() => _EffectsButtonState();
}

class _EffectsButtonState extends State<EffectsButton> {
  OverlayEntry? _entry;

  void _close() {
    final entry = _entry;
    _entry = null;
    if (entry != null && entry.mounted) entry.remove();
  }

  void _toggle() {
    if (_entry != null) {
      _close();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) =>
          PlaybackEffectsPanel(player: widget.player, onClose: _close),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.player.effectsActive;
    return AppIconButton(
      key: const Key('effects-button'),
      icon: Icons.tune_rounded,
      tooltip: tr('Pitch & BPM', 'Tonhöhe & BPM'),
      size: widget.compact ? 36 : 38,
      iconSize: widget.compact ? 19 : 21,
      active: active,
      background: active
          ? AppColors.accent.withValues(alpha: 0.12)
          : AppColors.surface,
      onPressed: _toggle,
    );
  }
}

/// Floating panel with live sliders for pitch and BPM (tempo).
///
/// The panel floats over the app above the player bar. Its header can be
/// dragged with the mouse to any place on the screen; a tap outside closes
/// it. All changes apply to the running playback at once.
class PlaybackEffectsPanel extends StatefulWidget {
  const PlaybackEffectsPanel({
    super.key,
    required this.player,
    required this.onClose,
  });

  final PlayerController player;
  final VoidCallback onClose;

  @override
  State<PlaybackEffectsPanel> createState() => _PlaybackEffectsPanelState();
}

class _PlaybackEffectsPanelState extends State<PlaybackEffectsPanel> {
  final GlobalKey _panelKey = GlobalKey();
  Offset _offset = Offset.zero;
  Offset? _topLeft;
  Offset? _dragPointer;

  /// Screen position of the panel before any drag, anchored above the player
  /// bar on the right side.
  static const double _edge = 24;
  static const double _barGap = 112;
  static const double _margin = 8;

  void _dragStart(DragStartDetails details) {
    _dragPointer = details.globalPosition;
  }

  void _dragEnd(DragEndDetails details) {
    _dragPointer = null;
  }

  void _drag(DragUpdateDetails details) {
    // Use the global pointer position: the panel moves with the pointer, so
    // its local deltas would shrink while dragging.
    final last = _dragPointer;
    _dragPointer = details.globalPosition;
    if (last == null) return;
    final box = _panelKey.currentContext?.size;
    if (box == null) return;
    // The root stack of the overlay fills the real window.
    final overlayBox = context.findRenderObject() as RenderBox?;
    final screen = overlayBox?.size ?? MediaQuery.sizeOf(context);
    final baseLeft = screen.width - _edge - box.width;
    final baseTop = screen.height - _barGap - box.height;
    final current = _topLeft ?? Offset(baseLeft, baseTop);
    var next = current + (details.globalPosition - last);
    final maxLeft = math.max(_margin, screen.width - box.width - _margin);
    final maxTop = math.max(_margin, screen.height - box.height - _margin);
    next = Offset(
      next.dx.clamp(_margin, maxLeft).toDouble(),
      next.dy.clamp(_margin, maxTop).toDouble(),
    );
    setState(() {
      _topLeft = next;
      _offset = next - Offset(baseLeft, baseTop);
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(348.0, math.max(260.0, screen.width - 32));
    return Stack(
      children: <Widget>[
        // Tapping outside the panel closes it.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onClose,
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),
        Positioned.fill(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.only(right: _edge, bottom: _barGap),
              child: Transform.translate(
                offset: _offset,
                child: ListenableBuilder(
                  listenable: widget.player,
                  builder: (context, _) {
                    final player = widget.player;
                    final radius = BorderRadius.circular(AppLook.cardRadius);
                    return Container(
                      key: _panelKey,
                      width: width,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppColors.panelTop,
                        borderRadius: radius,
                        border: Border.all(
                          color: AppLook.minimal
                              ? AppColors.lineSoft
                              : AppColors.line,
                        ),
                        boxShadow: AppLook.minimal
                            ? null
                            : <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.5),
                                  blurRadius: 42,
                                  offset: const Offset(0, 16),
                                ),
                              ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _buildHeader(context),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  IgnorePointer(
                                    ignoring: !player.effectsSupported,
                                    child: Opacity(
                                      opacity: player.effectsSupported
                                          ? 1
                                          : 0.45,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: <Widget>[
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: <Widget>[
                                              for (final preset
                                                  in PlaybackEffectPreset
                                                      .values)
                                                FilterPill(
                                                  key: ValueKey<String>(
                                                    'effect-preset-${preset.name}',
                                                  ),
                                                  label: preset.label,
                                                  selected: preset.matches(
                                                    pitchSemitones:
                                                        player.pitchSemitones,
                                                    tempo: player.tempo,
                                                  ),
                                                  onTap: () => unawaited(
                                                    player.applyEffectPreset(
                                                      preset,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 14),
                                          _EffectSlider(
                                            sliderKey: const Key(
                                              'effects-pitch',
                                            ),
                                            icon: Icons.music_note_rounded,
                                            label: tr('Pitch', 'Tonhöhe'),
                                            valueLabel:
                                                '${formatPitchSemitones(player.pitchSemitones)} '
                                                '${tr('st', 'HT')}',
                                            value: player.pitchSemitones,
                                            min: kMinPitchSemitones,
                                            max: kMaxPitchSemitones,
                                            divisions: 48,
                                            active:
                                                player.pitchSemitones.abs() >
                                                0.001,
                                            onChanged: (value) => unawaited(
                                              player.setPitch(value),
                                            ),
                                            semanticValue: (value) => trf(
                                              '{pitch} semitones',
                                              '{pitch} Halbtöne',
                                              <String, Object?>{
                                                'pitch': formatPitchSemitones(
                                                  value,
                                                ),
                                              },
                                            ),
                                          ),
                                          _EffectSlider(
                                            sliderKey: const Key('effects-bpm'),
                                            icon: Icons.speed_rounded,
                                            label: 'BPM',
                                            valueLabel: formatTempo(
                                              player.tempo,
                                            ),
                                            value: player.tempo,
                                            min: kMinTempo,
                                            max: kMaxTempo,
                                            divisions: 100,
                                            active:
                                                (player.tempo - kDefaultTempo)
                                                    .abs() >
                                                0.001,
                                            onChanged: (value) => unawaited(
                                              player.setTempo(value),
                                            ),
                                            semanticValue: (value) => trf(
                                              'BPM factor {factor}',
                                              'BPM-Faktor {factor}',
                                              <String, Object?>{
                                                'factor': formatTempo(value),
                                              },
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          _BeatGrid(
                                            tempo: player.tempo,
                                            onStep:
                                                (
                                                  double stepPercent, {
                                                  required bool increase,
                                                }) => unawaited(
                                                  player.setTempo(
                                                    stepTempo(
                                                      player.tempo,
                                                      stepPercent: stepPercent,
                                                      increase: increase,
                                                    ),
                                                  ),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    player.effectsSupported
                                        ? tr(
                                            'Applies live during playback. Changes last for this session.',
                                            'Wirkt sofort während der Wiedergabe. Änderungen gelten für diese Sitzung.',
                                          )
                                        : tr(
                                            'Pitch and BPM do not affect YouTube tracks on Android (they play in the web player).',
                                            'Tonhöhe und BPM wirken auf Android nicht bei YouTube-Titeln (sie laufen im Web-Player).',
                                          ),
                                    style: AppText.small.copyWith(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Draggable header: a grip icon, the title and the close button.
  Widget _buildHeader(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: _dragStart,
        onPanUpdate: _drag,
        onPanEnd: _dragEnd,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
          child: Row(
            children: <Widget>[
              Icon(Icons.tune_rounded, size: 18, color: AppColors.accent),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  tr('Pitch & BPM', 'Tonhöhe & BPM'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
              ),
              Tooltip(
                message: tr('Drag to move', 'Zum Verschieben ziehen'),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 18,
                    color: AppColors.faint,
                  ),
                ),
              ),
              AppIconButton(
                icon: Icons.close_rounded,
                tooltip: tr('Close pitch & BPM', 'Tonhöhe & BPM schließen'),
                size: 30,
                iconSize: 17,
                background: AppColors.surface,
                onPressed: widget.onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grid of BPM step buttons in different sizes.
///
/// The upper row lowers the BPM, the lower row raises it. Each column is one
/// step level, from fine (1 %) to coarse (10 %), in percent of the original
/// BPM. The pitch stays unchanged.
class _BeatGrid extends StatelessWidget {
  const _BeatGrid({required this.tempo, required this.onStep});

  final double tempo;
  final void Function(double stepPercent, {required bool increase}) onStep;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(Icons.grid_on_rounded, size: 15, color: AppColors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                tr('Beat grid', 'Beatgrid'),
                style: AppText.smallStrong,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              tr('in % of original BPM', 'in % des Original-BPM'),
              style: AppText.small.copyWith(
                fontSize: 10.5,
                color: AppColors.faint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final increase in <bool>[false, true]) ...<Widget>[
          if (increase) const SizedBox(height: 6),
          Row(
            children: <Widget>[
              for (
                var i = 0;
                i < kBeatGridStepPercents.length;
                i++
              ) ...<Widget>[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _stepButton(
                    kBeatGridStepPercents[i],
                    increase: increase,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _stepButton(double step, {required bool increase}) {
    final next = stepTempo(tempo, stepPercent: step, increase: increase);
    final enabled = (next - tempo).abs() >= 0.0005;
    final percent = step.round();
    final semanticLabel = trf(
      increase ? 'Increase BPM by {percent}%' : 'Decrease BPM by {percent}%',
      increase ? 'BPM um {percent} % erhöhen' : 'BPM um {percent} % senken',
      <String, Object?>{'percent': percent},
    );
    final onTap = enabled ? () => onStep(step, increase: increase) : null;
    return Semantics(
      key: ValueKey<String>(
        'beatgrid-${increase ? 'increase' : 'decrease'}-$percent',
      ),
      button: true,
      enabled: enabled,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: semanticLabel,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: AppColors.lineSoft),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              hoverColor: AppColors.surfaceHigh,
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    '${increase ? '+' : '-'}$percent%',
                    style: TextStyle(
                      fontFamily: AppText.family,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                      color: increase ? AppColors.text : AppColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One labelled slider of the effects panel with a value on the right.
class _EffectSlider extends StatelessWidget {
  const _EffectSlider({
    required this.sliderKey,
    required this.icon,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.active,
    required this.onChanged,
    required this.semanticValue,
  });

  final Key sliderKey;
  final IconData icon;
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final bool active;
  final ValueChanged<double> onChanged;
  final String Function(double value) semanticValue;

  @override
  Widget build(BuildContext context) {
    final safe = value.clamp(min, max).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 15, color: AppColors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                style: AppText.smallStrong,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueLabel,
              style: TextStyle(
                fontFamily: AppText.family,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                color: active ? AppColors.accent : AppColors.textDim,
              ),
            ),
          ],
        ),
        SizedBox(
          height: 30,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 4,
              activeTrackColor: AppColors.accent,
              inactiveTrackColor: AppColors.lineSoft,
              thumbColor: AppColors.text,
              overlayColor: AppColors.accent.withValues(alpha: 0.14),
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 6.5,
                elevation: 0,
                pressedElevation: 0,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              key: sliderKey,
              value: safe,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              semanticFormatterCallback: semanticValue,
            ),
          ),
        ),
      ],
    );
  }
}
