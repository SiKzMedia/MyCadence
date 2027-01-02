import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/l10n.dart';
import '../../state/player_controller.dart';
import 'controls.dart';

/// Opens the sleep timer dialog.
Future<void> showSleepTimerDialog(BuildContext context) {
  return showMotionDialog<void>(
    context,
    barrierLabel: tr('Close sleep timer', 'Sleep-Timer schließen'),
    builder: (_) => const SleepTimerDialog(),
  );
}

/// Lets the user stop playback after a time or after the current track.
class SleepTimerDialog extends StatelessWidget {
  const SleepTimerDialog({super.key});

  static const List<int> minuteOptions = <int>[5, 10, 15, 30, 45, 60];

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final remaining = player.sleepTimerRemaining;
    final atTrackEnd = player.sleepAtTrackEnd;
    final nothingActive = !atTrackEnd && remaining == null;
    final status = atTrackEnd
        ? tr(
            'Stops after the current track.',
            'Stoppt nach dem aktuellen Titel.',
          )
        : remaining != null
        ? trf('{time} left.', 'Noch {time}.', <String, Object?>{
            'time': _remainingLabel(remaining),
          })
        : tr('No sleep timer active.', 'Kein Sleep-Timer aktiv.');

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.panelTop,
              borderRadius: BorderRadius.circular(AppLook.panelRadius),
              border: AppLook.minimal
                  ? null
                  : Border.all(color: AppColors.line),
              boxShadow: AppLook.minimal
                  ? null
                  : <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.55),
                        blurRadius: 60,
                        offset: const Offset(0, 24),
                      ),
                    ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 18, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              tr('Sleep timer', 'Sleep-Timer'),
                              style: AppText.title,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              tr(
                                'Stop playback automatically.',
                                'Wiedergabe automatisch stoppen.',
                              ),
                              style: AppText.small,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      AppIconButton(
                        icon: Icons.close_rounded,
                        tooltip: tr(
                          'Close sleep timer',
                          'Sleep-Timer schließen',
                        ),
                        size: 34,
                        iconSize: 19,
                        background: AppColors.surface,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(
                        alpha: nothingActive ? 0.05 : 0.1,
                      ),
                      borderRadius: BorderRadius.circular(
                        AppLook.minimal ? 18 : 12,
                      ),
                      border: Border.all(
                        color: nothingActive
                            ? AppColors.lineSoft
                            : AppColors.accent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          nothingActive
                              ? Icons.bedtime_outlined
                              : Icons.bedtime_rounded,
                          size: 17,
                          color: nothingActive
                              ? AppColors.muted
                              : AppColors.accent,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            status,
                            style: AppText.smallStrong.copyWith(
                              color: nothingActive
                                  ? AppColors.textDim
                                  : AppColors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('After a time', 'Nach Zeit'),
                    style: AppText.smallStrong,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      _SleepOption(
                        label: tr('Off', 'Aus'),
                        selected: nothingActive,
                        onTap: () => _apply(
                          context,
                          player,
                          minutes: null,
                          atTrackEnd: false,
                        ),
                      ),
                      for (final minutes in minuteOptions)
                        _SleepOption(
                          label: trf(
                            '{count} minutes',
                            '{count} Minuten',
                            <String, Object?>{'count': minutes},
                          ),
                          selected:
                              remaining != null &&
                              remaining > Duration(minutes: minutes - 5) &&
                              remaining <= Duration(minutes: minutes),
                          onTap: () => _apply(
                            context,
                            player,
                            minutes: minutes,
                            atTrackEnd: false,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('After the track', 'Nach dem Titel'),
                    style: AppText.smallStrong,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _SleepOption(
                      label: tr('After this track', 'Nach diesem Titel'),
                      selected: atTrackEnd,
                      onTap: () => _apply(
                        context,
                        player,
                        minutes: null,
                        atTrackEnd: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr(
                      'Timed options fade out gently over the last 10 seconds.',
                      'Zeitoptionen blenden in den letzten 10 Sekunden sanft aus.',
                    ),
                    style: AppText.small.copyWith(fontSize: 11.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'The timer applies to this session only.',
                      'Der Timer gilt nur für diese Sitzung.',
                    ),
                    style: AppText.small.copyWith(fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _remainingLabel(Duration remaining) {
    final seconds = remaining.inSeconds;
    if (seconds >= 60) {
      final minutes = (seconds / 60).ceil();
      return trf('{minutes} min', '{minutes} Min.', <String, Object?>{
        'minutes': minutes,
      });
    }
    return trf('{seconds} sec', '{seconds} Sek.', <String, Object?>{
      'seconds': seconds < 0 ? 0 : seconds,
    });
  }

  void _apply(
    BuildContext context,
    PlayerController player, {
    required int? minutes,
    required bool atTrackEnd,
  }) {
    if (atTrackEnd) {
      player.setSleepTimer(null);
      player.setSleepAtTrackEnd(true);
    } else if (minutes == null) {
      player.setSleepTimer(null);
      player.setSleepAtTrackEnd(false);
    } else {
      player.setSleepAtTrackEnd(false);
      player.setSleepTimer(Duration(minutes: minutes));
    }
    Navigator.of(context).pop();
  }
}

class _SleepOption extends StatelessWidget {
  const _SleepOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: trf(
        'Sleep timer {label}',
        'Sleep-Timer {label}',
        <String, Object?>{'label': label},
      ),
      excludeSemantics: true,
      child: FilterPill(label: label, selected: selected, onTap: onTap),
    );
  }
}
