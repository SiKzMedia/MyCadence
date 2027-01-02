import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/l10n.dart';
import '../models/app_settings.dart';
import '../models/equalizer.dart';
import '../services/android_media.dart';
import '../services/app_storage.dart';
import '../services/audio_analysis.dart';
import '../services/error_log.dart';
import '../state/library_controller.dart';
import '../state/player_controller.dart';
import '../state/playlist_controller.dart';
import '../state/settings_controller.dart';
import '../state/sync_controller.dart';
import 'widgets/audio_pulse_preview.dart';
import 'widgets/controls.dart';
import 'widgets/cover_art.dart';
import 'widgets/youtube_helper_section.dart';

/// Opens the appearance, animation and online settings.
Future<void> showSettingsDialog(BuildContext context) {
  return showMotionDialog<void>(
    context,
    barrierLabel: tr('Close settings', 'Einstellungen schließen'),
    builder: (_) => const SettingsDialog(),
  );
}

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, this.audioCapture});

  /// Override for tests; null uses the platform audio capture.
  final NativeAudioAnalysisSource? audioCapture;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  final GlobalKey _panelKey = GlobalKey();
  Offset _offset = Offset.zero;
  Offset? _dragPointer;

  void _dragStart(DragStartDetails details) {
    _dragPointer = details.globalPosition;
  }

  void _dragEnd(DragEndDetails details) {
    _dragPointer = null;
  }

  /// Moves the dialog with the mouse. The whole window stays on screen with a
  /// small margin, so the header can always be grabbed again. The drag uses
  /// the global pointer position, because the window itself moves away from
  /// the pointer in its own coordinate system while dragging.
  void _drag(DragUpdateDetails details) {
    final last = _dragPointer;
    _dragPointer = details.globalPosition;
    if (last == null) return;
    final delta = details.globalPosition - last;
    final panel = _panelKey.currentContext?.size;
    if (panel == null) return;
    // The render box of the dialog fills the real window; MediaQuery can lag
    // behind in tests and on some platforms.
    final box = context.findRenderObject() as RenderBox?;
    final screen = box?.size ?? MediaQuery.sizeOf(context);
    final baseLeft = (screen.width - panel.width) / 2;
    final baseTop = (screen.height - panel.height) / 2;
    const margin = 8.0;
    final maxLeft = math.max(margin, screen.width - panel.width - margin);
    final maxTop = math.max(margin, screen.height - panel.height - margin);
    final left = (baseLeft + _offset.dx + delta.dx)
        .clamp(margin, maxLeft)
        .toDouble();
    final top = (baseTop + _offset.dy + delta.dy)
        .clamp(margin, maxTop)
        .toDouble();
    setState(() => _offset = Offset(left - baseLeft, top - baseTop));
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final library = context.watch<LibraryController>();
    final maxHeight = math.max(360.0, MediaQuery.sizeOf(context).height - 64.0);
    final panelRadius = BorderRadius.circular(AppLook.panelRadius);

    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // Grab handle: the header below can be dragged with the mouse.
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.line,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
        _Header(
          onClose: () => Navigator.of(context).pop(),
          onDragStart: _dragStart,
          onDrag: _drag,
          onDragEnd: _dragEnd,
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _LanguageSection(settings: settings),
                const SizedBox(height: 12),
                _ColorSection(settings: settings),
                const SizedBox(height: 12),
                _DesignSection(settings: settings),
                const SizedBox(height: 12),
                _CoverShapeSection(settings: settings),
                const SizedBox(height: 12),
                _MotionSection(settings: settings),
                const SizedBox(height: 12),
                _PulseSection(
                  settings: settings,
                  capture: widget.audioCapture ?? defaultAudioAnalysisSource(),
                ),
                const SizedBox(height: 12),
                _EqualizerSection(settings: settings),
                const SizedBox(height: 12),
                _OnlineCoversSection(settings: settings, library: library),
                const SizedBox(height: 12),
                const YoutubeHelperSection(),
                const SizedBox(height: 12),
                const _SyncSection(),
                const SizedBox(height: 12),
                const _BackupSection(),
                const SizedBox(height: 12),
                const _ErrorLogSection(),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
        _Footer(
          onReset: () => unawaited(settings.reset()),
          onDone: () => Navigator.of(context).pop(),
        ),
      ],
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: Transform.translate(
        offset: _offset,
        child: ConstrainedBox(
          key: _panelKey,
          constraints: BoxConstraints(maxWidth: 760, maxHeight: maxHeight),
          child: Container(
            key: const ValueKey<String>('settings-panel'),
            decoration: BoxDecoration(
              color: AppColors.panelTop,
              borderRadius: panelRadius,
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
            clipBehavior: Clip.antiAlias,
            child: panel,
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onClose,
    required this.onDragStart,
    required this.onDrag,
    required this.onDragEnd,
  });

  final VoidCallback onClose;
  final void Function(DragStartDetails details) onDragStart;
  final void Function(DragUpdateDetails details) onDrag;
  final void Function(DragEndDetails details) onDragEnd;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        key: const ValueKey<String>('settings-drag-handle'),
        behavior: HitTestBehavior.opaque,
        onPanStart: onDragStart,
        onPanUpdate: onDrag,
        onPanEnd: onDragEnd,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 12, 18, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(tr('Settings', 'Einstellungen'), style: AppText.title),
                    const SizedBox(height: 5),
                    Text(
                      tr(
                        'Language, colors, design, cover shape, animations, music pulse, sound, online features, sync, backup and the error log.',
                        'Sprache, Farben, Design, Cover-Form, Animationen, Musik-Puls, Klang, Online-Funktionen, Abgleich, Sicherung und Fehlerprotokoll.',
                      ),
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              AppIconButton(
                icon: Icons.close_rounded,
                tooltip: tr('Close settings', 'Einstellungen schließen'),
                size: 34,
                iconSize: 19,
                background: AppColors.surface,
                onPressed: onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.onReset, required this.onDone});

  final VoidCallback onReset;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 12, 24, 18),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.lineSoft)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final reset = TextLink(
            label: tr('Reset to defaults', 'Auf Standard zurücksetzen'),
            onTap: onReset,
          );
          final done = PillButton(
            label: tr('Done', 'Fertig'),
            icon: Icons.check_rounded,
            dense: true,
            onPressed: onDone,
          );
          // Phone widths stack the buttons so the footer cannot overflow.
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Align(alignment: Alignment.centerLeft, child: reset),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: done),
              ],
            );
          }
          return Row(children: <Widget>[reset, const Spacer(), done]);
        },
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, this.subtitle, required this.child});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppLook.minimal
            ? AppColors.surface
            : AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(
          AppLook.minimal ? AppRadii.minimalCard : 18,
        ),
        border: AppLook.minimal ? null : Border.all(color: AppColors.lineSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.1,
                  color: AppColors.text,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 3),
                Text(subtitle!, style: AppText.small.copyWith(fontSize: 11.5)),
              ],
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _LanguageSection extends StatelessWidget {
  const _LanguageSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final systemLabel = tr('System', 'System');
    final systemWithName = '$systemLabel (${settings.systemLanguage.label})';
    final followsSystem = settings.followsSystemLanguage;
    return _SectionCard(
      title: tr('Language', 'Sprache'),
      subtitle: tr(
        'Language of the interface. System uses the device language. Changes apply immediately.',
        'Sprache der Oberfläche. System nutzt die Gerätesprache. Änderungen wirken sofort.',
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          Semantics(
            button: true,
            selected: followsSystem,
            label: trf('Language {name}', 'Sprache {name}', <String, Object?>{
              'name': systemWithName,
            }),
            excludeSemantics: true,
            child: FilterPill(
              key: const ValueKey<String>('language-system'),
              label: systemWithName,
              selected: followsSystem,
              onTap: () => unawaited(settings.useSystemLanguage()),
            ),
          ),
          for (final language in AppLanguage.values)
            Semantics(
              button: true,
              selected: !followsSystem && settings.language == language,
              label: trf('Language {name}', 'Sprache {name}', <String, Object?>{
                'name': language.label,
              }),
              excludeSemantics: true,
              child: FilterPill(
                key: ValueKey<String>('language-${language.name}'),
                label: language.label,
                selected: !followsSystem && settings.language == language,
                onTap: () => unawaited(settings.setLanguage(language)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ColorSection extends StatelessWidget {
  const _ColorSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: tr('Colors', 'Farben'),
      subtitle: tr(
        'Accent color and background apply immediately across the app.',
        'Akzentfarbe und Hintergrund wirken sofort in der ganzen App.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  tr('Accent color', 'Akzentfarbe'),
                  style: AppText.smallStrong,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  settings.accent.label,
                  style: AppText.small,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (final preset in AccentPreset.values)
                _AccentSwatch(
                  preset: preset,
                  selected: settings.accent == preset,
                  onTap: () => unawaited(settings.setAccent(preset)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(tr('Background', 'Hintergrund'), style: AppText.smallStrong),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final preset in BackdropPreset.values)
                FilterPill(
                  label: preset.label,
                  selected: settings.backdrop == preset,
                  onTap: () => unawaited(settings.setBackdrop(preset)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const _LivePreview(),
        ],
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AccentPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.accentFor(preset);
    return Semantics(
      button: true,
      selected: selected,
      label: trf('Accent color {name}', 'Akzentfarbe {name}', <String, Object?>{
        'name': preset.label,
      }),
      child: Tooltip(
        message: preset.label,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: AnimatedContainer(
              duration: AppMotion.duration(140),
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? color : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: Color(0xFF101408),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LivePreview extends StatelessWidget {
  const _LivePreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.tileBase,
        borderRadius: BorderRadius.circular(AppLook.minimal ? 24 : 16),
        border: AppLook.minimal ? null : Border.all(color: AppColors.line),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 54,
            height: 54,
            child: CoverArt(
              seed: 'MyCadence:Vorschau',
              borderRadius: AppLook.circular(14),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('Live preview', 'Live-Vorschau'),
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 3),
                Text(
                  tr(
                    'Colors, cover shape and animations apply immediately.',
                    'Farben, Cover-Form und Animationen gelten sofort.',
                  ),
                  style: AppText.small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              size: 21,
              color: AppColors.accentInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverShapeSection extends StatelessWidget {
  const _CoverShapeSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: tr('Cover shape', 'Cover-Form'),
      subtitle: tr(
        'Sets the shape of covers in albums, tracks and the player.',
        'Bestimmt die Form von Covern in Alben, Titeln und im Player.',
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: <Widget>[
          for (final shape in CoverShape.values)
            _ShapeOption(
              shape: shape,
              selected: settings.coverShape == shape,
              onTap: () => unawaited(settings.setCoverShape(shape)),
            ),
        ],
      ),
    );
  }
}

class _ShapeOption extends StatelessWidget {
  const _ShapeOption({
    required this.shape,
    required this.selected,
    required this.onTap,
  });

  final CoverShape shape;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = switch (shape) {
      CoverShape.rounded => const BorderRadius.all(Radius.circular(12)),
      CoverShape.square => BorderRadius.zero,
      CoverShape.circle => const BorderRadius.all(Radius.circular(999)),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: trf('Cover shape {name}', 'Cover-Form {name}', <String, Object?>{
        'name': shape.label,
      }),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          hoverColor: Colors.white.withValues(alpha: 0.04),
          child: AnimatedContainer(
            duration: AppMotion.duration(140),
            width: 104,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.09)
                  : AppColors.surface.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? AppColors.accent.withValues(alpha: 0.55)
                    : AppColors.lineSoft,
              ),
            ),
            child: Column(
              children: <Widget>[
                ClipRRect(
                  borderRadius: radius,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          AppColors.accent,
                          Color.lerp(AppColors.accent, AppColors.canvas, 0.6)!,
                        ],
                      ),
                    ),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      size: 22,
                      color: AppColors.accentInk.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (selected) ...<Widget>[
                        Icon(
                          Icons.check_circle_rounded,
                          size: 13,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        shape.label,
                        style: TextStyle(
                          fontFamily: AppText.family,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? AppColors.accent
                              : AppColors.textDim,
                        ),
                      ),
                    ],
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

class _DesignSection extends StatelessWidget {
  const _DesignSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: tr('Design', 'Design'),
      subtitle: tr(
        'Minimal is flat and very round with muted colours; Classic keeps the dark panels with thin lines.',
        'Minimal ist flach und sehr rund mit gedeckten Farben; Klassisch behält die dunklen Flächen mit feinen Linien.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              for (final design in UiDesign.values)
                _DesignOption(
                  key: ValueKey<String>('design-${design.name}'),
                  design: design,
                  selected: settings.uiDesign == design,
                  onTap: () => unawaited(settings.setUiDesign(design)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _SettingRow(
            title: tr('Accent glow', 'Akzent-Leuchten'),
            subtitle: tr(
              'Soft glow in the accent color around play and main buttons.',
              'Weicher Schein in der Akzentfarbe um Abspiel- und Hauptknöpfe.',
            ),
            trailing: _Toggle(
              key: const ValueKey<String>('accent-glow-toggle'),
              label: tr('Accent glow', 'Akzent-Leuchten'),
              value: settings.accentGlow,
              onChanged: (value) => unawaited(settings.setAccentGlow(value)),
            ),
          ),
          const SizedBox(height: 4),
          _SettingRow(
            title: tr('Text size', 'Textgröße'),
            subtitle: tr(
              'Scales all text in the app.',
              'Skaliert alle Texte in der App.',
            ),
            trailing: _Segmented<TextSize>(
              values: TextSize.values,
              selected: settings.textSize,
              labelFor: (value) => value.label,
              onSelected: (value) => unawaited(settings.setTextSize(value)),
            ),
          ),
          const SizedBox(height: 4),
          _SettingRow(
            title: tr('List spacing', 'Listenabstand'),
            subtitle: tr(
              'Height of song rows in track and album lists.',
              'Höhe der Titelzeilen in Titel- und Albumlisten.',
            ),
            trailing: _Segmented<ListSpacing>(
              values: ListSpacing.values,
              selected: settings.listSpacing,
              labelFor: (value) => value.label,
              onSelected: (value) => unawaited(settings.setListSpacing(value)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview tile for one of the two interface designs.
class _DesignOption extends StatelessWidget {
  const _DesignOption({
    super.key,
    required this.design,
    required this.selected,
    required this.onTap,
  });

  final UiDesign design;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: trf('Design {name}', 'Design {name}', <String, Object?>{
        'name': design.label,
      }),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppLook.minimal ? 22 : 14),
          onTap: onTap,
          hoverColor: Colors.white.withValues(alpha: 0.04),
          child: AnimatedContainer(
            duration: AppMotion.duration(140),
            width: 150,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.1)
                  : AppColors.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(AppLook.minimal ? 22 : 14),
              border: Border.all(
                color: selected
                    ? AppColors.accent.withValues(alpha: 0.55)
                    : AppColors.lineSoft,
              ),
            ),
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 62,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppLook.minimal ? 18 : 10,
                    ),
                    child: design == UiDesign.minimal
                        ? const _MinimalPreview()
                        : const _ClassicPreview(),
                  ),
                ),
                const SizedBox(height: 9),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (selected) ...<Widget>[
                        Icon(
                          Icons.check_circle_rounded,
                          size: 13,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        design.label,
                        style: TextStyle(
                          fontFamily: AppText.family,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? AppColors.accent
                              : AppColors.textDim,
                        ),
                      ),
                    ],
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

/// Opaque dark pane with thin lines, like the Classic design.
class _ClassicPreview extends StatelessWidget {
  const _ClassicPreview();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0B100D),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF1A211C),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF2C362F)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 46,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  width: 74,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3A463D),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 58,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2C362F),
                    borderRadius: BorderRadius.circular(3),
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

/// Flat, muted preview with very round corners and a single accent dot.
class _MinimalPreview extends StatelessWidget {
  const _MinimalPreview();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0A0A0B),
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF18181A),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD8D8D8),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: 74,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF3C3C40),
                    borderRadius: BorderRadius.circular(3),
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

class _Toggle extends StatelessWidget {
  const _Toggle({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: value,
      label: label,
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => onChanged(!value),
          child: AnimatedContainer(
            duration: AppMotion.duration(140),
            width: 46,
            height: 26,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: value ? AppColors.accent : AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: value
                    ? AppColors.accent
                    : AppColors.line.withValues(alpha: 0.8),
              ),
            ),
            child: AnimatedAlign(
              duration: AppMotion.duration(140),
              curve: Curves.easeOut,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: value ? AppColors.accentInk : AppColors.textDim,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.dimmed = false,
    this.trailingWidth,
  });

  final String title;
  final String subtitle;
  final Widget trailing;
  final bool dimmed;

  /// Fixed width of a wide control such as a slider on desktop widths. On
  /// phone widths the control fills the row below its label.
  final double? trailingWidth;

  @override
  Widget build(BuildContext context) {
    final label = Opacity(
      opacity: dimmed ? 0.45 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontFamily: AppText.family,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: AppText.small.copyWith(fontSize: 11.5)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On phone widths the control moves below its label, so wide
          // segmented buttons keep their full size.
          if (constraints.maxWidth < 380) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                label,
                const SizedBox(height: 8),
                if (trailingWidth != null)
                  SizedBox(width: double.infinity, child: trailing)
                else
                  trailing,
              ],
            );
          }
          return Row(
            children: <Widget>[
              Expanded(child: label),
              const SizedBox(width: 12),
              if (trailingWidth != null)
                SizedBox(width: trailingWidth, child: trailing)
              else
                trailing,
            ],
          );
        },
      ),
    );
  }
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.values,
    required this.selected,
    required this.labelFor,
    required this.onSelected,
    this.enabled = true,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelFor;
  final ValueChanged<T> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.lineSoft),
      ),
      // Wrap instead of Row so the segments also fit on phone widths.
      child: Wrap(
        children: <Widget>[
          for (final value in values)
            KeyedSubtree(
              key: ValueKey<String>('segment-$value'),
              child: Material(
                color: Colors.transparent,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: enabled ? () => onSelected(value) : null,
                  child: AnimatedContainer(
                    duration: AppMotion.duration(140),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: value == selected
                          ? AppColors.accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      labelFor(value),
                      style: TextStyle(
                        fontFamily: AppText.family,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: value == selected
                            ? AppColors.accentInk
                            : AppColors.textDim,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (enabled) return content;
    return Opacity(opacity: 0.45, child: IgnorePointer(child: content));
  }
}

class _MotionSection extends StatelessWidget {
  const _MotionSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final animationsOn = settings.animationsEnabled;
    return _SectionCard(
      title: tr('Animations', 'Animationen'),
      subtitle: tr(
        'Reduce motion or adjust the speed.',
        'Bewegung reduzieren oder das Tempo anpassen.',
      ),
      child: Column(
        children: <Widget>[
          _SettingRow(
            title: tr('Animations', 'Animationen'),
            subtitle: tr(
              'Transitions, hover effects and page changes.',
              'Überblendungen, Hover-Effekte und Seitenwechsel.',
            ),
            trailing: _Toggle(
              label: tr('Animations', 'Animationen'),
              value: animationsOn,
              onChanged: (value) =>
                  unawaited(settings.setAnimationsEnabled(value)),
            ),
          ),
          const SizedBox(height: 4),
          _SettingRow(
            title: tr('Speed', 'Tempo'),
            subtitle: tr(
              'Calm is softer, fast is more direct.',
              'Ruhig ist weicher, schnell ist direkter.',
            ),
            dimmed: !animationsOn,
            trailing: _Segmented<MotionPace>(
              values: MotionPace.values,
              selected: settings.motionPace,
              labelFor: (value) => value.label,
              enabled: animationsOn,
              onSelected: (value) => unawaited(settings.setMotionPace(value)),
            ),
          ),
        ],
      ),
    );
  }
}

class _PulseSection extends StatelessWidget {
  const _PulseSection({required this.settings, this.capture});

  final SettingsController settings;
  final NativeAudioAnalysisSource? capture;

  String _percent(double value) {
    final safe = AudioPulseTuning.clampUnit(value);
    return '${(safe * 100).round()} %';
  }

  @override
  Widget build(BuildContext context) {
    final enabled = settings.audioReactive;
    Widget sliderRow({
      required String key,
      required String title,
      required String subtitle,
      required double value,
      required ValueChanged<double> onChanged,
    }) {
      return _SettingRow(
        title: title,
        subtitle: subtitle,
        dimmed: !enabled,
        trailingWidth: 240,
        trailing: _PulseSlider(
          sliderKey: ValueKey<String>(key),
          value: value,
          valueLabel: _percent(value),
          dimmed: !enabled,
          onChanged: onChanged,
        ),
      );
    }

    return _SectionCard(
      title: tr('Music pulse', 'Musik-Puls'),
      subtitle: tr(
        'Adjust how the pulse in Now Playing reacts to music.',
        'Passe an, wie der Puls in „Jetzt läuft“ auf Musik reagiert.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AudioPulsePreview(
            tuning: AudioPulseValues(
              reactive: settings.audioReactive,
              strength: settings.audioPulseStrength,
              smoothness: settings.audioPulseSmoothness,
              beatSensitivity: settings.audioPulseBeatSensitivity,
            ),
          ),
          const SizedBox(height: 12),
          _PulseStatus(
            capture: capture,
            reactive: settings.audioReactive,
            strength: settings.audioPulseStrength,
          ),
          const SizedBox(height: 10),
          _SettingRow(
            title: tr('React to music', 'Auf Musik reagieren'),
            subtitle: tr(
              'Follows the analysed audio output. Off: calm breathing in the cover colours.',
              'Folgt der analysierten Audio-Ausgabe. Aus: ruhiges Atmen in den Cover-Farben.',
            ),
            trailing: _Toggle(
              key: const ValueKey<String>('audio-pulse-toggle'),
              label: tr('React to music', 'Auf Musik reagieren'),
              value: enabled,
              onChanged: (value) => unawaited(settings.setAudioReactive(value)),
            ),
          ),
          const SizedBox(height: 4),
          sliderRow(
            key: 'audio-pulse-strength',
            title: tr('Strength', 'Stärke'),
            subtitle: tr(
              'How strongly level, bass and beats show in the glow. At 0 % the pulse breathes calmly.',
              'Wie stark Pegel, Bass und Beats im Leuchten wirken. Bei 0 % atmet der Puls ruhig.',
            ),
            value: settings.audioPulseStrength,
            onChanged: (value) =>
                unawaited(settings.setAudioPulseStrength(value)),
          ),
          sliderRow(
            key: 'audio-pulse-smoothness',
            title: tr('Smoothness', 'Glättung'),
            subtitle: tr(
              'Higher values let the glow change more slowly and softly.',
              'Höhere Werte lassen das Leuchten langsamer und weicher reagieren.',
            ),
            value: settings.audioPulseSmoothness,
            onChanged: (value) =>
                unawaited(settings.setAudioPulseSmoothness(value)),
          ),
          sliderRow(
            key: 'audio-pulse-beats',
            title: tr('Beat sensitivity', 'Beat-Empfindlichkeit'),
            subtitle: tr(
              'How easily soft or short beats trigger a flash.',
              'Wie leicht leise oder kurze Beats einen Blitz auslösen.',
            ),
            value: settings.audioPulseBeatSensitivity,
            onChanged: (value) =>
                unawaited(settings.setAudioPulseBeatSensitivity(value)),
          ),
        ],
      ),
    );
  }
}

/// Shows whether the pulse follows this device's audio output or breathes
/// calmly, with a retry button after a denied Android audio access.
class _PulseStatus extends StatefulWidget {
  const _PulseStatus({
    required this.capture,
    required this.reactive,
    required this.strength,
  });

  final NativeAudioAnalysisSource? capture;
  final bool reactive;
  final double strength;

  @override
  State<_PulseStatus> createState() => _PulseStatusState();
}

class _PulseStatusState extends State<_PulseStatus> {
  @override
  void initState() {
    super.initState();
    widget.capture?.addListener(_captureChanged);
    unawaited(widget.capture?.refreshAccess());
  }

  @override
  void didUpdateWidget(covariant _PulseStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.capture != widget.capture) {
      oldWidget.capture?.removeListener(_captureChanged);
      widget.capture?.addListener(_captureChanged);
      unawaited(widget.capture?.refreshAccess());
    }
  }

  @override
  void dispose() {
    widget.capture?.removeListener(_captureChanged);
    super.dispose();
  }

  void _captureChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final strength = AudioPulseTuning.clampUnit(
      widget.strength,
      fallback: AudioPulseTuning.defaultStrength,
    );
    final access = widget.capture?.access ?? AudioCaptureAccess.unavailable;
    final bool listening;
    var showRetry = false;
    var showOpenSettings = false;
    final String detail;
    if (!widget.reactive) {
      listening = false;
      detail = tr(
        'Reaction to music is off.',
        'Die Reaktion auf Musik ist aus.',
      );
    } else if (strength <= 0) {
      listening = false;
      detail = tr('Strength is at 0 %.', 'Die Stärke ist 0 %.');
    } else {
      switch (access) {
        case AudioCaptureAccess.listening:
        case AudioCaptureAccess.ready:
          listening = true;
          detail = tr(
            'The pulse follows the audio this device plays.',
            'Der Puls folgt der Audio-Ausgabe dieses Geräts.',
          );
        case AudioCaptureAccess.needsAccess:
          listening = false;
          detail = tr(
            'Android asks for audio access when music starts.',
            'Android fragt nach dem Audiozugriff, sobald Musik läuft.',
          );
        case AudioCaptureAccess.needsConsent:
          listening = false;
          detail = tr(
            'Android asks for screen capture when music starts.',
            'Android fragt nach der Bildschirmaufnahme, sobald Musik läuft.',
          );
        case AudioCaptureAccess.denied:
          listening = false;
          showRetry = widget.capture != null;
          detail = tr(
            'Audio access was denied.',
            'Der Audiozugriff wurde abgelehnt.',
          );
        case AudioCaptureAccess.deniedPermanently:
          listening = false;
          showOpenSettings = widget.capture != null;
          detail = tr(
            'Microphone access is off. Allow it in the app settings.',
            'Der Mikrofonzugriff ist aus. Erlaube ihn in den App-Einstellungen.',
          );
        case AudioCaptureAccess.unavailable:
          listening = false;
          detail = tr(
            'Audio capture is not available on this device.',
            'Die Audioaufnahme ist auf diesem Gerät nicht verfügbar.',
          );
      }
    }
    final title = listening
        ? tr('Listening to this device', 'Lauscht diesem Gerät')
        : tr('Calm breathing', 'Ruhiges Atmen');
    final info = Row(
      children: <Widget>[
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: listening ? AppColors.accent : AppColors.muted,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                key: const ValueKey<String>('audio-pulse-status-title'),
                style: const TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                key: const ValueKey<String>('audio-pulse-status-detail'),
                style: AppText.small.copyWith(fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
    final Widget? action;
    if (showRetry) {
      action = PillButton(
        key: const ValueKey<String>('audio-pulse-retry'),
        label: tr('Try again', 'Erneut versuchen'),
        icon: Icons.refresh_rounded,
        dense: true,
        primary: false,
        onPressed: () => unawaited(widget.capture!.retryAccess()),
      );
    } else if (showOpenSettings) {
      action = PillButton(
        key: const ValueKey<String>('audio-pulse-open-settings'),
        label: tr('Open settings', 'Einstellungen öffnen'),
        icon: Icons.settings_rounded,
        dense: true,
        primary: false,
        onPressed: () => unawaited(AndroidMedia().openAppSettings()),
      );
    } else {
      action = null;
    }
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey<String>('audio-pulse-status'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.canvas.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(
            AppLook.minimal ? AppRadii.minimalCard : 12,
          ),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (action == null) return info;
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[info, const SizedBox(height: 10), action],
              );
            }
            return Row(
              children: <Widget>[
                Expanded(child: info),
                const SizedBox(width: 12),
                action,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PulseSlider extends StatelessWidget {
  const _PulseSlider({
    required this.sliderKey,
    required this.value,
    required this.valueLabel,
    required this.onChanged,
    this.dimmed = false,
  });

  final Key sliderKey;
  final double value;
  final String valueLabel;
  final ValueChanged<double> onChanged;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final safe = AudioPulseTuning.clampUnit(value);
    return Row(
      children: <Widget>[
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              activeTrackColor: AppColors.accent,
              inactiveTrackColor: AppColors.line,
              thumbColor: AppColors.accent,
              overlayColor: AppColors.accent.withValues(alpha: 0.16),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              disabledActiveTrackColor: AppColors.muted,
              disabledInactiveTrackColor: AppColors.lineSoft,
              disabledThumbColor: AppColors.muted,
            ),
            child: Slider(
              key: sliderKey,
              value: safe * 100,
              min: 0,
              max: 100,
              divisions: 20,
              onChanged: dimmed ? null : (raw) => onChanged(raw.round() / 100),
              semanticFormatterCallback: (raw) => '${raw.round()} %',
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 42,
          child: Text(
            valueLabel,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: dimmed ? AppColors.muted : AppColors.accent,
            ),
          ),
        ),
      ],
    );
  }
}

class _EqualizerSection extends StatelessWidget {
  const _EqualizerSection({required this.settings});

  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final enabled = settings.equalizerEnabled;
    final bands = settings.equalizerBands;
    final preset = settings.equalizerPreset;
    final presets = EqualizerPreset.values
        .where((item) => item.bands != null)
        .toList(growable: false);
    final isFlat = bands.every((gain) => gain.abs() < 0.05);
    final presetLabel = !enabled
        ? tr('Off', 'Aus')
        : preset == EqualizerPreset.custom
        ? tr('Custom', 'Eigene Einstellung')
        : preset.label;

    return _SectionCard(
      title: tr('Sound', 'Klang'),
      subtitle: tr(
        'Ten-band equalizer. It applies immediately to local tracks and YouTube.',
        'Equalizer mit zehn Bändern. Er wirkt sofort auf lokale Titel und YouTube.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SettingRow(
            title: 'Equalizer',
            subtitle: tr(
              'Adjust bass, mids and treble or pick a sound profile.',
              'Bass, Mitten und Höhen anpassen oder ein Klangbild wählen.',
            ),
            trailing: _Toggle(
              key: const ValueKey<String>('equalizer-toggle'),
              label: 'Equalizer',
              value: enabled,
              onChanged: (value) =>
                  unawaited(settings.setEqualizerEnabled(value)),
            ),
          ),
          const SizedBox(height: 4),
          Divider(height: 1, color: AppColors.lineSoft),
          const SizedBox(height: 4),
          _SettingRow(
            title: tr('Volume leveling', 'Lautstärke angleichen'),
            subtitle: tr(
              'ReplayGain: brings tracks with ReplayGain tags to the same loudness. Tracks without tags stay unchanged.',
              'ReplayGain: Titel mit ReplayGain-Tags werden auf gleiche Lautstärke gebracht. Titel ohne Tags bleiben unverändert.',
            ),
            trailing: _Toggle(
              key: const ValueKey<String>('normalize-volume-toggle'),
              label: tr('Volume leveling', 'Lautstärke angleichen'),
              value: settings.normalizeVolume,
              onChanged: (value) =>
                  unawaited(settings.setNormalizeVolume(value)),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  tr('Sound profile', 'Klangbild'),
                  style: AppText.smallStrong,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  presetLabel,
                  style: AppText.small,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final item in presets)
                Semantics(
                  button: true,
                  selected: enabled && preset == item,
                  label: trf(
                    'Sound profile {name}',
                    'Klangbild {name}',
                    <String, Object?>{'name': item.label},
                  ),
                  onTap: () => unawaited(settings.setEqualizerPreset(item)),
                  excludeSemantics: true,
                  child: FilterPill(
                    label: item.label,
                    selected: enabled && preset == item,
                    onTap: () => unawaited(settings.setEqualizerPreset(item)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
            decoration: BoxDecoration(
              color: AppColors.tileBase,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.lineSoft),
            ),
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var i = 0; i < kEqualizerBandCount; i++)
                    Expanded(
                      child: _EqualizerBand(
                        index: i,
                        gain: bands[i],
                        enabled: enabled,
                        onChanged: (value) =>
                            unawaited(settings.setEqualizerBand(i, value)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final hint = Text(
                enabled
                    ? tr(
                        'Moving a slider up boosts a band by up to 12 dB, moving it down lowers it.',
                        'Regler nach oben hebt ein Band um bis zu 12 dB an, nach unten senkt es ab.',
                      )
                    : tr(
                        'Pick a sound profile or switch the equalizer on to use the sliders.',
                        'Wähle ein Klangbild oder schalte den Equalizer ein, um die Regler zu nutzen.',
                      ),
                style: AppText.small.copyWith(fontSize: 11.5),
              );
              final reset = Opacity(
                opacity: isFlat ? 0.4 : 1,
                child: IgnorePointer(
                  ignoring: isFlat,
                  child: TextLink(
                    label: tr('Reset equalizer', 'Equalizer zurücksetzen'),
                    onTap: () => unawaited(settings.resetEqualizer()),
                  ),
                ),
              );
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    hint,
                    const SizedBox(height: 6),
                    Align(alignment: Alignment.centerRight, child: reset),
                  ],
                );
              }
              return Row(
                children: <Widget>[
                  Expanded(child: hint),
                  const SizedBox(width: 8),
                  reset,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EqualizerBand extends StatelessWidget {
  const _EqualizerBand({
    required this.index,
    required this.gain,
    required this.enabled,
    required this.onChanged,
  });

  final int index;
  final double gain;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final shortLabel = kEqualizerLabels[index];
    final frequencyLabel = kEqualizerFrequencyLabels[index];
    final gainLabel = formatEqualizerGain(gain);
    return Semantics(
      label: 'Equalizer $frequencyLabel',
      value: '$gainLabel dB',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            gainLabel,
            style: TextStyle(
              fontFamily: AppText.family,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              color: gain.abs() < 0.05 ? AppColors.muted : AppColors.accent,
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 124,
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  activeTrackColor: AppColors.accent,
                  inactiveTrackColor: AppColors.line,
                  thumbColor: AppColors.accent,
                  overlayColor: AppColors.accent.withValues(alpha: 0.16),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                  disabledActiveTrackColor: AppColors.muted,
                  disabledInactiveTrackColor: AppColors.lineSoft,
                  disabledThumbColor: AppColors.muted,
                ),
                child: Slider(
                  value: gain
                      .clamp(kEqualizerMinGain, kEqualizerMaxGain)
                      .toDouble(),
                  min: kEqualizerMinGain,
                  max: kEqualizerMaxGain,
                  divisions: 24,
                  onChanged: enabled ? onChanged : null,
                  semanticFormatterCallback: (value) => trf(
                    '{gain} decibels',
                    '{gain} Dezibel',
                    <String, Object?>{'gain': formatEqualizerGain(value)},
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            shortLabel,
            style: const TextStyle(
              fontFamily: AppText.family,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textDim,
            ),
          ),
        ],
      ),
    );
  }
}

class _OnlineCoversSection extends StatelessWidget {
  const _OnlineCoversSection({required this.settings, required this.library});

  final SettingsController settings;
  final LibraryController library;

  @override
  Widget build(BuildContext context) {
    final missing = library.missingCoverCount;
    final statusText = missing == 0
        ? tr(
            'All albums and single tracks have a cover.',
            'Alle Alben und Einzeltitel haben ein Cover.',
          )
        : trPlural(
            missing,
            '{count} entry is still missing a cover.',
            '{count} entries are still missing a cover.',
            '{count} Eintrag hat noch kein Cover.',
            '{count} Einträge haben noch kein Cover.',
            <String, Object?>{'count': missing},
          );
    final canSearch =
        settings.onlineCovers && !library.isFetchingCovers && missing > 0;

    return _SectionCard(
      title: tr('Online covers', 'Online-Cover'),
      subtitle: tr(
        'Automatically fill in missing covers for albums and single tracks.',
        'Fehlende Cover von Alben und Einzeltiteln automatisch ergänzen.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _SettingRow(
            title: tr(
              'Search missing covers online',
              'Fehlende Cover online suchen',
            ),
            subtitle: tr(
              'MyCadence asks iTunes and Deezer for matching covers, downloads them and stores them in the app folder. This needs an internet connection.',
              'MyCadence fragt iTunes und Deezer nach passenden Covern, lädt sie herunter und speichert sie im App-Ordner. Dafür braucht MyCadence Internet.',
            ),
            trailing: _Toggle(
              label: tr(
                'Search missing covers online',
                'Fehlende Cover online suchen',
              ),
              value: settings.onlineCovers,
              onChanged: (value) => unawaited(settings.setOnlineCovers(value)),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.lineSoft),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final status = Row(
                  children: <Widget>[
                    if (library.isFetchingCovers) ...<Widget>[
                      SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 9),
                    ] else ...<Widget>[
                      Icon(
                        settings.onlineCovers
                            ? Icons.image_search_rounded
                            : Icons.cloud_off_rounded,
                        size: 17,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        library.isFetchingCovers
                            ? trf(
                                'Searching for covers… {count} found',
                                'Cover werden gesucht … {count} gefunden',
                                <String, Object?>{
                                  'count': library.fetchedCoverCount,
                                },
                              )
                            : settings.onlineCovers
                            ? statusText
                            : tr(
                                'Automatic cover search is switched off.',
                                'Automatische Cover-Suche ist ausgeschaltet.',
                              ),
                        style: AppText.small.copyWith(color: AppColors.textDim),
                      ),
                    ),
                  ],
                );
                final search = PillButton(
                  label: library.isFetchingCovers
                      ? tr('Working…', 'Läuft …')
                      : tr('Search now', 'Jetzt suchen'),
                  icon: Icons.refresh_rounded,
                  dense: true,
                  primary: false,
                  onPressed: canSearch
                      ? () => unawaited(
                          library.fetchMissingCovers(retryMisses: true),
                        )
                      : null,
                );
                // Phone widths place the button below the status text.
                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      status,
                      const SizedBox(height: 8),
                      search,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: status),
                    const SizedBox(width: 8),
                    search,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupSection extends StatefulWidget {
  const _BackupSection();

  @override
  State<_BackupSection> createState() => _BackupSectionState();
}

/// Exports and restores favourites, history, playlists and settings.
class _BackupSectionState extends State<_BackupSection> {
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  /// Shows a result directly in the section; the settings dialog covers the
  /// scaffold, so a snackbar underneath would not be visible.
  void _setStatus(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusIsError = error;
    });
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final raw = await AppStorage().exportUserBackup();
      final uri = await FilePicker.saveFile(
        fileName: tr('mycadence-backup.json', 'mycadence-sicherung.json'),
        bytes: utf8.encoder.convert(raw),
        mimeType: 'application/json',
        dialogTitle: tr('Save backup', 'Sicherung speichern'),
      );
      if (uri != null) {
        _setStatus(tr('Backup saved.', 'Sicherung gespeichert.'));
      }
    } catch (_) {
      _setStatus(
        tr(
          'The backup could not be saved.',
          'Die Sicherung konnte nicht gespeichert werden.',
        ),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: tr('Choose backup', 'Sicherung auswählen'),
        type: FileType.custom,
        allowedExtensions: <String>['json'],
      );
      if (file == null || !mounted) return;
      final path =
          file.path ??
          (file.uri.scheme == 'file' ? file.uri.toFilePath() : null);
      if (path == null || path.trim().isEmpty) {
        _setStatus(
          tr(
            'The backup could not be opened.',
            'Die Sicherung konnte nicht geöffnet werden.',
          ),
          error: true,
        );
        return;
      }
      final raw = await File(path).readAsString();
      if (!mounted) return;
      final result = await AppStorage().importUserBackup(raw);
      if (!mounted) return;
      final library = context.read<LibraryController>();
      final settings = context.read<SettingsController>();
      final player = context.read<PlayerController>();
      final playlists = Provider.of<PlaylistController?>(
        context,
        listen: false,
      );
      await library.reloadUserData();
      await settings.initialize();
      await player.reloadStoredSettings();
      await playlists?.reload();
      _setStatus(
        trf(
          'Backup restored: {favorites} favorites, {playlists} playlists, {recent} history entries.',
          'Sicherung wiederhergestellt: {favorites} Favoriten, {playlists} Wiedergabelisten, {recent} Verlaufseinträge.',
          <String, Object?>{
            'favorites': result.favorites,
            'playlists': result.playlists,
            'recent': result.recent,
          },
        ),
      );
    } on FormatException catch (error) {
      _setStatus(error.message, error: true);
    } catch (_) {
      _setStatus(
        tr(
          'The backup could not be read.',
          'Die Sicherung konnte nicht gelesen werden.',
        ),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: tr('Backup', 'Sicherung'),
      subtitle: tr(
        'Back up favorites, history, playlists and settings.',
        'Favoriten, Verlauf, Wiedergabelisten und Einstellungen sichern.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            tr(
              'The backup is a JSON file. Folders and tracks stay on the drive and are not part of the file. Restoring replaces the current list of favorites, the history and the playlists; settings are applied.',
              'Die Sicherung ist eine JSON-Datei. Ordner und Titel bleiben auf dem Laufwerk und sind nicht Teil der Datei. Beim Wiederherstellen wird die aktuelle Liste der Favoriten, der Verlauf und die Wiedergabelisten ersetzt; Einstellungen werden übernommen.',
            ),
            style: AppText.small.copyWith(fontSize: 11.5, height: 1.45),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              PillButton(
                key: const ValueKey<String>('backup-export'),
                label: tr('Save backup', 'Sicherung speichern'),
                icon: Icons.save_alt_rounded,
                dense: true,
                onPressed: _busy ? null : () => unawaited(_export()),
              ),
              PillButton(
                key: const ValueKey<String>('backup-import'),
                label: tr('Load backup', 'Sicherung laden'),
                icon: Icons.settings_backup_restore_rounded,
                dense: true,
                primary: false,
                onPressed: _busy ? null : () => unawaited(_import()),
              ),
            ],
          ),
          if (_status != null) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    _statusIsError
                        ? Icons.error_outline_rounded
                        : Icons.info_outline_rounded,
                    size: 15,
                    color: _statusIsError ? AppColors.danger : AppColors.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _status!,
                    style: AppText.small.copyWith(
                      fontSize: 11.5,
                      color: _statusIsError
                          ? AppColors.danger
                          : AppColors.textDim,
                    ),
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

/// Shows the local problem log and lets the user copy or clear it.
class _ErrorLogSection extends StatefulWidget {
  const _ErrorLogSection();

  @override
  State<_ErrorLogSection> createState() => _ErrorLogSectionState();
}

class _ErrorLogSectionState extends State<_ErrorLogSection> {
  String? _status;
  bool _statusIsError = false;

  void _setStatus(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusIsError = error;
    });
  }

  Future<void> _copy(ErrorLog log) async {
    try {
      await Clipboard.setData(ClipboardData(text: log.exportText()));
      _setStatus(
        tr(
          'Error log copied to the clipboard.',
          'Fehlerprotokoll in die Zwischenablage kopiert.',
        ),
      );
    } catch (_) {
      _setStatus(
        tr(
          'The error log could not be copied.',
          'Das Fehlerprotokoll konnte nicht kopiert werden.',
        ),
        error: true,
      );
    }
  }

  Future<void> _clear(ErrorLog log) async {
    await log.clear();
    _setStatus(tr('Error log cleared.', 'Fehlerprotokoll gelöscht.'));
  }

  @override
  Widget build(BuildContext context) {
    final log = ErrorLog.instance;
    return ListenableBuilder(
      listenable: log,
      builder: (context, _) {
        final entries = log.entries;
        return _SectionCard(
          title: tr('Error log', 'Fehlerprotokoll'),
          subtitle: tr(
            'Problems with audio, effects and YouTube, stored only on this device.',
            'Probleme mit Audio, Effekten und YouTube, nur auf diesem Gerät gespeichert.',
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                trf(
                  'MyCadence keeps the last {count} problems. Copy the list to send it with a problem report. The log is not part of a backup.',
                  'MyCadence merkt sich die letzten {count} Probleme. Kopiere die Liste, um sie mit einer Fehlermeldung zu schicken. Das Protokoll ist nicht Teil einer Sicherung.',
                  <String, Object?>{'count': ErrorLog.maxEntries},
                ),
                style: AppText.small.copyWith(fontSize: 11.5, height: 1.45),
              ),
              const SizedBox(height: 12),
              Container(
                key: const ValueKey<String>('error-log-panel'),
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.lineSoft),
                ),
                child: entries.isEmpty
                    ? Row(
                        children: <Widget>[
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 17,
                            color: AppColors.muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(
                                'No problems recorded.',
                                'Keine Probleme aufgezeichnet.',
                              ),
                              key: const ValueKey<String>('error-log-empty'),
                              style: AppText.small.copyWith(
                                color: AppColors.textDim,
                              ),
                            ),
                          ),
                        ],
                      )
                    : SingleChildScrollView(
                        primary: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            for (final entry in entries)
                              _ErrorLogRow(entry: entry),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  PillButton(
                    key: const ValueKey<String>('error-log-copy'),
                    label: tr('Copy log', 'Protokoll kopieren'),
                    icon: Icons.copy_rounded,
                    dense: true,
                    onPressed: entries.isEmpty
                        ? null
                        : () => unawaited(_copy(log)),
                  ),
                  PillButton(
                    key: const ValueKey<String>('error-log-clear'),
                    label: tr('Clear', 'Leeren'),
                    icon: Icons.delete_outline_rounded,
                    dense: true,
                    primary: false,
                    onPressed: entries.isEmpty
                        ? null
                        : () => unawaited(_clear(log)),
                  ),
                ],
              ),
              if (_status != null)
                _NoteRow(text: _status!, error: _statusIsError),
            ],
          ),
        );
      },
    );
  }
}

/// One entry of the error log: category and time above the message.
class _ErrorLogRow extends StatelessWidget {
  const _ErrorLogRow({required this.entry});

  final ErrorLogEntry entry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                entry.category.label,
                style: TextStyle(
                  fontFamily: AppText.family,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatErrorLogTime(entry.time),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.small.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            entry.message,
            style: AppText.small.copyWith(
              fontSize: 11.5,
              height: 1.4,
              color: AppColors.textDim,
            ),
          ),
        ],
      ),
    );
  }
}

/// One-line note below a settings row (info or error).
class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              size: 15,
              color: error ? AppColors.danger : AppColors.accent,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppText.small.copyWith(
                fontSize: 11.5,
                color: error ? AppColors.danger : AppColors.textDim,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared folder sync between Windows and Android.
class _SyncSection extends StatefulWidget {
  const _SyncSection();

  @override
  State<_SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends State<_SyncSection> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncController?>();
    // Dialogs shown without the app providers (tests, previews) skip this
    // optional section.
    if (sync == null) return const SizedBox.shrink();
    final busy = _busy || sync.busy;
    final last = sync.lastSyncAt;
    return _SectionCard(
      title: tr('Sync', 'Abgleich'),
      subtitle: tr(
        'Share favorites, playlists, history and play counts between Windows and Android.',
        'Favoriten, Wiedergabelisten, Verlauf und Wiedergabezähler zwischen Windows und Android teilen.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            tr(
              'Choose the same folder on both devices, for example a cloud or Syncthing folder. MyCadence merges both sides there (file mycadence-abgleich.json) and replaces nothing.',
              'Wähle auf beiden Geräten denselben Ordner, zum Beispiel einen Cloud- oder Syncthing-Ordner. MyCadence führt dort beide Stände zusammen (Datei mycadence-abgleich.json) und ersetzt nichts.',
            ),
            style: AppText.small.copyWith(fontSize: 11.5, height: 1.45),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.lineSoft),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  sync.configured
                      ? Icons.folder_open_rounded
                      : Icons.folder_off_outlined,
                  size: 17,
                  color: AppColors.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    sync.configured
                        ? trf(
                            last != null
                                ? 'Folder: {folder} · last {time}'
                                : 'Folder: {folder}',
                            last != null
                                ? 'Ordner: {folder} · zuletzt {time}'
                                : 'Ordner: {folder}',
                            <String, Object?>{
                              'folder': sync.folderLabel,
                              if (last != null) 'time': formatDateTime(last),
                            },
                          )
                        : tr(
                            'No folder chosen yet.',
                            'Noch kein Ordner gewählt.',
                          ),
                    style: AppText.small.copyWith(color: AppColors.textDim),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              PillButton(
                key: const ValueKey<String>('sync-choose'),
                label: sync.configured
                    ? tr('Change folder', 'Ordner ändern')
                    : tr('Choose folder', 'Ordner wählen'),
                icon: Icons.folder_open_rounded,
                dense: true,
                onPressed: busy
                    ? null
                    : () => unawaited(_run(sync.chooseFolder)),
              ),
              if (sync.configured)
                PillButton(
                  key: const ValueKey<String>('sync-now'),
                  label: sync.busy
                      ? tr('Syncing…', 'Gleiche ab …')
                      : tr('Sync now', 'Jetzt abgleichen'),
                  icon: Icons.sync_rounded,
                  dense: true,
                  primary: false,
                  onPressed: busy
                      ? null
                      : () => unawaited(_run(() => sync.syncNow(manual: true))),
                ),
              if (sync.configured)
                PillButton(
                  key: const ValueKey<String>('sync-clear'),
                  label: tr('Remove', 'Entfernen'),
                  icon: Icons.link_off_rounded,
                  dense: true,
                  primary: false,
                  onPressed: busy ? null : () => unawaited(sync.clearFolder()),
                ),
            ],
          ),
          if (sync.error != null) _NoteRow(text: sync.error!, error: true),
          if (sync.message != null) _NoteRow(text: sync.message!),
        ],
      ),
    );
  }
}
