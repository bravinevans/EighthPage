import 'package:material_ui/material_ui.dart';

abstract final class EighthPageColors {
  static const Color deskVoid = Color(0xFF09090B);
  static const Color panelSurface = Color(0xFF121215);
  static const Color elevatedSurface = Color(0xFF18181B);
  static const Color border = Color(0xFF27272A);
  static const Color focusedBorder = Color(0xFF3F3F46);

  static const Color primaryText = Color(0xFFFAFAFA);
  static const Color secondaryText = Color(0xFFA1A1AA);
  static const Color mutedText = Color(0xFF71717A);

  static const Color paperLight = Color(0xFFFFFFFF);
  static const Color inkLight = Color(0xFF111111);
  static const Color paperNight = Color(0xFF141417);
  static const Color inkNight = Color(0xFFE4E4E7);
}

abstract final class EighthPageTheme {
  static const String screenplayFontFamily = 'CourierPrime';

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: EighthPageColors.primaryText,
      onPrimary: EighthPageColors.deskVoid,
      secondary: EighthPageColors.secondaryText,
      onSecondary: EighthPageColors.deskVoid,
      surface: EighthPageColors.panelSurface,
      onSurface: EighthPageColors.primaryText,
      outline: EighthPageColors.border,
      outlineVariant: EighthPageColors.focusedBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: EighthPageColors.deskVoid,
      canvasColor: EighthPageColors.panelSurface,
      cardColor: EighthPageColors.elevatedSurface,
      dividerColor: EighthPageColors.border,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: EighthPageColors.elevatedSurface,
      focusColor: EighthPageColors.elevatedSurface,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: EighthPageColors.primaryText,
        selectionColor: const Color(0xFF3B82F6).withValues(alpha: 0.35),
        selectionHandleColor: const Color(0xFF3B82F6),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: EighthPageColors.panelSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: EighthPageColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: EighthPageColors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: EighthPageColors.elevatedSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        hintStyle: const TextStyle(
          color: EighthPageColors.mutedText,
          fontSize: 12.5,
        ),
        labelStyle: const TextStyle(
          color: EighthPageColors.secondaryText,
          fontSize: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: EighthPageColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(
            color: EighthPageColors.focusedBorder,
            width: 1,
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        textStyle: const TextStyle(
          color: EighthPageColors.primaryText,
          fontSize: 11.5,
        ),
      ),
    );
  }

  static TextStyle screenplayTextStyle({
    required bool nightMode,
    double zoom = 1.0,
    bool bold = false,
    bool italic = false,
  }) {
    return TextStyle(
      fontFamily: screenplayFontFamily,
      fontSize: 12.0 * zoom,
      height: 1.0,
      letterSpacing: 0.0,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      color: nightMode ? EighthPageColors.inkNight : EighthPageColors.inkLight,
    );
  }
}
