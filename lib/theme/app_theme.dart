import 'package:material_ui/material_ui.dart';

abstract final class DraftLineColors {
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

abstract final class DraftLineTheme {
  static const String screenplayFontFamily = 'CourierPrime';

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: DraftLineColors.primaryText,
      onPrimary: DraftLineColors.deskVoid,
      secondary: DraftLineColors.secondaryText,
      onSecondary: DraftLineColors.deskVoid,
      surface: DraftLineColors.panelSurface,
      onSurface: DraftLineColors.primaryText,
      outline: DraftLineColors.border,
      outlineVariant: DraftLineColors.focusedBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: DraftLineColors.deskVoid,
      canvasColor: DraftLineColors.panelSurface,
      cardColor: DraftLineColors.elevatedSurface,
      dividerColor: DraftLineColors.border,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: DraftLineColors.elevatedSurface,
      focusColor: DraftLineColors.elevatedSurface,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: const Color(0xFF3B82F6),
        selectionColor: const Color(0xFF3B82F6).withValues(alpha: 0.35),
        selectionHandleColor: const Color(0xFF3B82F6),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: DraftLineColors.panelSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: DraftLineColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: DraftLineColors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DraftLineColors.elevatedSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        hintStyle: const TextStyle(
          color: DraftLineColors.mutedText,
          fontSize: 12.5,
        ),
        labelStyle: const TextStyle(
          color: DraftLineColors.secondaryText,
          fontSize: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: DraftLineColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(
            color: DraftLineColors.focusedBorder,
            width: 1,
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: DraftLineColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: DraftLineColors.border, width: 1),
        ),
        textStyle: const TextStyle(
          color: DraftLineColors.primaryText,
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
      color: nightMode ? DraftLineColors.inkNight : DraftLineColors.inkLight,
    );
  }
}
