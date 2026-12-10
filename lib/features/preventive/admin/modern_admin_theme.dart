import 'package:flutter/material.dart';

import 'admin_location_picker.dart' show ModernAdminPalette;

EdgeInsets modernAdminPagePadding(BuildContext context) =>
    EdgeInsets.all(MediaQuery.sizeOf(context).width >= 1000 ? 32 : 16);

ThemeData buildModernAdminTheme(ThemeData base) {
  const paletteBorder = BorderSide(color: ModernAdminPalette.border);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  final panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(18),
    side: paletteBorder,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: paletteBorder,
  );
  const buttonText = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
  final colors = base.colorScheme.copyWith(
    primary: ModernAdminPalette.indigo,
    onPrimary: Colors.white,
    primaryContainer: ModernAdminPalette.indigoSoft,
    onPrimaryContainer: ModernAdminPalette.indigoDark,
    secondary: ModernAdminPalette.indigoDark,
    secondaryContainer: ModernAdminPalette.indigoSoft,
    onSecondaryContainer: ModernAdminPalette.indigoDark,
    surface: ModernAdminPalette.surface,
    onSurface: ModernAdminPalette.ink,
    onSurfaceVariant: ModernAdminPalette.inkMuted,
    surfaceContainerHighest: ModernAdminPalette.subtle,
    outline: ModernAdminPalette.borderStrong,
    outlineVariant: ModernAdminPalette.border,
    error: ModernAdminPalette.roseDark,
    errorContainer: ModernAdminPalette.roseSoft,
  );
  final text = base.textTheme.apply(
    bodyColor: ModernAdminPalette.ink,
    displayColor: ModernAdminPalette.ink,
  );
  return base.copyWith(
    colorScheme: colors,
    scaffoldBackgroundColor: ModernAdminPalette.canvas,
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: ModernAdminPalette.canvas,
      foregroundColor: ModernAdminPalette.ink,
    ),
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -.6,
      ),
    ),
    cardTheme: CardThemeData(
      color: ModernAdminPalette.surface,
      elevation: 1,
      shadowColor: ModernAdminPalette.ink.withValues(alpha: .16),
      shape: panelShape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ModernAdminPalette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ModernAdminPalette.subtle,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(
          color: ModernAdminPalette.indigo,
          width: 1.5,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ModernAdminPalette.inkSecondary,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        shape: buttonShape,
        side: const BorderSide(color: ModernAdminPalette.borderStrong),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: buttonShape, textStyle: buttonText),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: const WidgetStatePropertyAll(ModernAdminPalette.subtle),
      headingTextStyle: text.labelMedium?.copyWith(
        color: ModernAdminPalette.inkSecondary,
        fontWeight: FontWeight.w700,
        letterSpacing: .4,
      ),
      dataRowColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? ModernAdminPalette.indigoSoft
            : null,
      ),
      dividerThickness: 1,
    ),
    dividerColor: ModernAdminPalette.border,
  );
}
