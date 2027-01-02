import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';

/// Colour tokens for MyCadence's quiet, dark interface.
///
/// Accent and backdrop tokens are mutable so the appearance settings can
/// repaint the whole app without rebuilding every widget manually. Text
/// colours stay constant because every backdrop is dark.
abstract final class AppColors {
  static const Color text = Color(0xFFF3F1EA);
  static const Color textDim = Color(0xFFC8CDC6);
  static const Color muted = Color(0xFF929E96);
  static const Color faint = Color(0xFF69756D);
  static const Color rose = Color(0xFFFF9182);
  static const Color danger = Color(0xFFFF8E7B);

  static Color canvas = const Color(0xFF080B09);
  static Color sidebar = const Color(0xFF080B09);
  static Color panelTop = const Color(0xFF121815);
  static Color panelBottom = const Color(0xFF0D120F);
  static Color surface = const Color(0xFF181F1B);
  static Color surfaceHigh = const Color(0xFF222B25);
  static Color surfaceHover = const Color(0xFF2B352E);
  static Color line = const Color(0xFF2A342D);
  static Color lineSoft = const Color(0xFF1D2620);
  static Color navSelected = const Color(0xFF1A221D);
  static Color tileBase = const Color(0xFF171E1A);
  static Color heroShade = const Color(0xFF0B100D);

  /// Opaque fill for menus and snackbars.
  static Color menu = const Color(0xFF222B25);

  static Color accent = const Color(0xFFC5F26B);
  static Color accentSoft = const Color(0xFF9BC94A);
  static Color accentHover = const Color(0xFFD6FA8D);
  static Color accentInk = const Color(0xFF101805);

  /// Base colours of the accent presets shown in the settings.
  static const Map<AccentPreset, Color> accentPresets = <AccentPreset, Color>{
    AccentPreset.lime: Color(0xFFC5F26B),
    AccentPreset.mint: Color(0xFF7FE7C4),
    AccentPreset.sky: Color(0xFF8EC5FF),
    AccentPreset.amber: Color(0xFFFFC56E),
    AccentPreset.coral: Color(0xFFFF9C8D),
    AccentPreset.lilac: Color(0xFFC6A8FF),
  };

  static Color accentFor(AccentPreset preset) =>
      accentPresets[preset] ?? accentPresets[AccentPreset.lime]!;

  /// Applies an accent, backdrop and design preset to the live colour tokens.
  ///
  /// The Minimal design uses muted, almost grey surfaces that keep only a
  /// slight hint of the backdrop tint; the accent is the one strong colour.
  /// The Classic design keeps the full backdrop colours.
  static void apply({
    AccentPreset accentPreset = AccentPreset.lime,
    BackdropPreset backdrop = BackdropPreset.forest,
    UiDesign design = UiDesign.minimal,
  }) {
    final base = accentFor(accentPreset);
    accent = base;
    accentHover = Color.lerp(base, Colors.white, 0.22)!;
    accentSoft = Color.lerp(base, Colors.black, 0.22)!;
    accentInk = base.computeLuminance() > 0.35
        ? const Color(0xFF101408)
        : const Color(0xFFFFFFFF);

    final source = _backdropPalette(backdrop);
    final palette = design == UiDesign.minimal ? _mutedPalette(source) : source;
    menu = palette.surfaceHigh;
    canvas = palette.canvas;
    sidebar = palette.sidebar;
    panelTop = palette.panelTop;
    panelBottom = palette.panelBottom;
    surface = palette.surface;
    surfaceHigh = palette.surfaceHigh;
    surfaceHover = palette.surfaceHover;
    line = palette.line;
    lineSoft = palette.lineSoft;
    navSelected = palette.navSelected;
    tileBase = palette.tileBase;
    heroShade = palette.heroShade;
  }

  /// Pulls every colour of a palette most of the way to its own grey, so the
  /// surfaces stay neutral and only keep a hint of the backdrop tone.
  static _BackdropPalette _mutedPalette(_BackdropPalette base) {
    Color mute(Color color) {
      final tone = color.r * 0.299 + color.g * 0.587 + color.b * 0.114;
      final grey = Color.from(
        alpha: color.a,
        red: tone,
        green: tone,
        blue: tone,
      );
      return Color.lerp(color, grey, 0.86)!;
    }

    return _BackdropPalette(
      canvas: mute(base.canvas),
      sidebar: mute(base.sidebar),
      panelTop: mute(base.panelTop),
      panelBottom: mute(base.panelBottom),
      surface: mute(base.surface),
      surfaceHigh: mute(base.surfaceHigh),
      surfaceHover: mute(base.surfaceHover),
      line: mute(base.line),
      lineSoft: mute(base.lineSoft),
      navSelected: mute(base.navSelected),
      tileBase: mute(base.tileBase),
      heroShade: mute(base.heroShade),
    );
  }

  static _BackdropPalette _backdropPalette(BackdropPreset preset) {
    return switch (preset) {
      BackdropPreset.forest => const _BackdropPalette(
        canvas: Color(0xFF080B09),
        sidebar: Color(0xFF080B09),
        panelTop: Color(0xFF121815),
        panelBottom: Color(0xFF0D120F),
        surface: Color(0xFF181F1B),
        surfaceHigh: Color(0xFF222B25),
        surfaceHover: Color(0xFF2B352E),
        line: Color(0xFF2A342D),
        lineSoft: Color(0xFF1D2620),
        navSelected: Color(0xFF1A221D),
        tileBase: Color(0xFF171E1A),
        heroShade: Color(0xFF0B100D),
      ),
      BackdropPreset.midnight => const _BackdropPalette(
        canvas: Color(0xFF070A10),
        sidebar: Color(0xFF070A10),
        panelTop: Color(0xFF101723),
        panelBottom: Color(0xFF0B111A),
        surface: Color(0xFF161F2D),
        surfaceHigh: Color(0xFF212D3F),
        surfaceHover: Color(0xFF2A394E),
        line: Color(0xFF293648),
        lineSoft: Color(0xFF1C2535),
        navSelected: Color(0xFF1A2637),
        tileBase: Color(0xFF161F2C),
        heroShade: Color(0xFF0A111A),
      ),
      BackdropPreset.graphite => const _BackdropPalette(
        canvas: Color(0xFF080808),
        sidebar: Color(0xFF080808),
        panelTop: Color(0xFF121212),
        panelBottom: Color(0xFF0D0D0D),
        surface: Color(0xFF1A1A1A),
        surfaceHigh: Color(0xFF242424),
        surfaceHover: Color(0xFF2E2E2E),
        line: Color(0xFF2D2D2D),
        lineSoft: Color(0xFF1F1F1F),
        navSelected: Color(0xFF212121),
        tileBase: Color(0xFF1B1B1B),
        heroShade: Color(0xFF101010),
      ),
      BackdropPreset.sand => const _BackdropPalette(
        canvas: Color(0xFF0B0907),
        sidebar: Color(0xFF0B0907),
        panelTop: Color(0xFF17130F),
        panelBottom: Color(0xFF100D0A),
        surface: Color(0xFF1F1A15),
        surfaceHigh: Color(0xFF2A231C),
        surfaceHover: Color(0xFF352D24),
        line: Color(0xFF382F25),
        lineSoft: Color(0xFF251F18),
        navSelected: Color(0xFF261F18),
        tileBase: Color(0xFF1E1914),
        heroShade: Color(0xFF120E0A),
      ),
    };
  }
}

/// Raw colour values of one backdrop preset.
class _BackdropPalette {
  const _BackdropPalette({
    required this.canvas,
    required this.sidebar,
    required this.panelTop,
    required this.panelBottom,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHover,
    required this.line,
    required this.lineSoft,
    required this.navSelected,
    required this.tileBase,
    required this.heroShade,
  });

  final Color canvas;
  final Color sidebar;
  final Color panelTop;
  final Color panelBottom;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceHover;
  final Color line;
  final Color lineSoft;
  final Color navSelected;
  final Color tileBase;
  final Color heroShade;
}

/// Animation switches and durations controlled by the settings.
abstract final class AppMotion {
  static bool enabled = true;
  static double pace = 1.0;

  /// Scales [milliseconds] with the chosen pace and turns it off when
  /// animations are disabled.
  static Duration duration(int milliseconds) {
    if (!enabled) return Duration.zero;
    return Duration(milliseconds: (milliseconds * pace).round());
  }

  static Duration get dialog => duration(260);
  static Duration get short => duration(150);
}

/// Design, shape and spacing chosen in the settings.
abstract final class AppLook {
  static CoverShape coverShape = CoverShape.rounded;
  static UiDesign design = UiDesign.minimal;
  static bool accentGlow = false;
  static TextSize textSize = TextSize.standard;
  static ListSpacing listSpacing = ListSpacing.comfortable;

  /// Music pulse reaction settings: master switch, strength from 0 to 1,
  /// smoothness from 0 (direct) to 1 (soft) and beat sensitivity from 0
  /// (strict) to 1 (eager).
  static bool audioReactive = AudioPulseTuning.defaultReactive;
  static double audioPulseStrength = AudioPulseTuning.defaultStrength;
  static double audioPulseSmoothness = AudioPulseTuning.defaultSmoothness;
  static double audioPulseBeatSensitivity =
      AudioPulseTuning.defaultBeatSensitivity;

  /// True while the very round, muted Minimal design is active.
  static bool get minimal => design == UiDesign.minimal;

  /// Factor applied to the system text size.
  static double get textScale => textSize.factor;

  /// Height and cover size of track rows.
  static double get rowHeight => listSpacing.rowHeight;
  static double get rowCoverSize => listSpacing.coverSize;

  /// Corner radius of large panels and dialogs.
  static double get panelRadius =>
      minimal ? AppRadii.minimalPanel : AppRadii.panel;

  /// Corner radius of cards and grouped rows inside panels.
  static double get cardRadius =>
      minimal ? AppRadii.minimalCard : AppRadii.card;

  /// Combines [system] with the text size setting. At the standard size the
  /// system setting stays untouched.
  static TextScaler textScalerFor(TextScaler system) {
    final factor = textScale;
    if (factor == 1.0) return system;
    return TextScaler.linear(system.scale(100) / 100 * factor);
  }

  /// Adapts a rounded rectangle to the selected cover shape. In the Minimal
  /// design the rounded corners are noticeably rounder.
  static BorderRadius coverRadius(BorderRadius rounded) {
    return switch (coverShape) {
      CoverShape.rounded =>
        minimal ? BorderRadius.circular(rounded.topLeft.x * 1.5) : rounded,
      CoverShape.square => BorderRadius.zero,
      CoverShape.circle => BorderRadius.circular(9999),
    };
  }

  static BorderRadius circular(double radius) =>
      coverRadius(BorderRadius.circular(radius));
}

abstract final class AppRadii {
  static const double panel = 24;
  static const double card = 14;
  static const double small = 10;
  static const double pill = 999;

  /// Very round corner radii of the Minimal design.
  static const double minimalPanel = 36;
  static const double minimalCard = 24;
}

abstract final class AppText {
  static const String family = 'Manrope';

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 42,
    fontWeight: FontWeight.w800,
    height: 1.05,
    letterSpacing: -1.5,
    color: AppColors.text,
  );

  static const TextStyle displaySmall = TextStyle(
    fontFamily: family,
    fontSize: 32,
    fontWeight: FontWeight.w800,
    height: 1.08,
    letterSpacing: -1.1,
    color: AppColors.text,
  );

  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 22,
    fontWeight: FontWeight.w800,
    height: 1.15,
    letterSpacing: -0.5,
    color: AppColors.text,
  );

  static const TextStyle section = TextStyle(
    fontFamily: family,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    height: 1.2,
    letterSpacing: -0.35,
    color: AppColors.text,
  );

  static const TextStyle cardTitle = TextStyle(
    fontFamily: family,
    fontSize: 14.5,
    fontWeight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.15,
    color: AppColors.text,
  );

  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.45,
    color: AppColors.textDim,
  );

  static const TextStyle bodyStrong = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.35,
    color: AppColors.text,
  );

  static const TextStyle small = TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: AppColors.muted,
  );

  static const TextStyle smallStrong = TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    fontWeight: FontWeight.w700,
    height: 1.35,
    color: AppColors.textDim,
  );

  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.1,
    color: AppColors.muted,
  );

  static const TextStyle time = TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: AppColors.muted,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

ThemeData buildAppTheme() {
  final colorScheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: AppColors.accentInk,
    secondary: AppColors.accent,
    onSecondary: AppColors.accentInk,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: AppColors.danger,
    onError: AppColors.accentInk,
    outline: AppColors.line,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.canvas,
    canvasColor: AppColors.canvas,
    fontFamily: AppText.family,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: const TextTheme(
      bodyMedium: AppText.body,
      bodySmall: AppText.small,
      titleMedium: AppText.cardTitle,
      headlineMedium: AppText.displaySmall,
    ),
    iconTheme: IconThemeData(color: AppColors.textDim, size: 20),
    dividerColor: AppColors.line,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: AppColors.surfaceHover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      textStyle: const TextStyle(
        fontFamily: AppText.family,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(AppColors.line),
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(8),
      crossAxisMargin: 2,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.menu,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: Colors.black54,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.line),
      ),
      textStyle: AppText.bodyStrong,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.accent.withValues(alpha: 0.3);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed)) {
            return AppColors.accentHover;
          }
          return AppColors.accent;
        }),
        foregroundColor: WidgetStateProperty.all(AppColors.accentInk),
        overlayColor: WidgetStateProperty.all(Colors.black12),
        elevation: WidgetStateProperty.all(0),
        minimumSize: WidgetStateProperty.all(const Size(0, 46)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        ),
        shape: WidgetStateProperty.all(const StadiumBorder()),
        textStyle: WidgetStateProperty.all(
          const TextStyle(
            fontFamily: AppText.family,
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.1,
          ),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.all(AppColors.text),
        side: WidgetStatePropertyAll(BorderSide(color: AppColors.line)),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered)) {
            return AppColors.surfaceHigh;
          }
          return AppColors.surface;
        }),
        elevation: WidgetStateProperty.all(0),
        minimumSize: WidgetStateProperty.all(const Size(0, 46)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
        shape: WidgetStateProperty.all(const StadiumBorder()),
        textStyle: WidgetStateProperty.all(
          const TextStyle(
            fontFamily: AppText.family,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}
