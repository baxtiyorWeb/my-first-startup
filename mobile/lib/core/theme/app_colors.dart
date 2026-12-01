import 'package:material_ui/material_ui.dart';

/// Geters unified borderless Emerald-Teal color system (Light + Dark).
///
/// Calibrated to the official Geters Light (`#FFFFFF` canvas, `#F4F6F8` elevated
/// pills, `#0E967D` emerald accent, `#EAF7F4` soft emerald tint) and Dark
/// (`#091112` obsidian-teal canvas, `#131F21`/`#1A292B` elevated surfaces,
/// `#14B89A`/`#2CD4B4` emerald accents, `#102A28` soft emerald tint) themes.
abstract class AppColors {
  // Brand & Interactive Accents
  static const Color primary = Color(0xFF14B89A); // Signature emerald-teal FAB & dark CTAs
  static const Color primaryHover = Color(0xFF10A388);
  static const Color primaryActive = Color(0xFF0E967D); // High-contrast emerald for light UI
  static const Color primaryLight = Color(0xFF2CD4B4); // Mint-emerald for dark links/tags
  static const Color primaryDark = Color(0xFF0B7D68);
  static const Color slateAccent = Color(0xFF0F172A); // Deep slate ink & light send button
  static const Color slateAccentHover = Color(0xFF1E293B);
  static const Color primarySurface = Color(0xFFEAF7F4); // Light soft emerald pill fill
  static const Color primarySurfaceDark = Color(0xFF102A28); // Dark deep emerald pill fill

  // Light Mode Surfaces
  static const Color backgroundLight = Color(0xFFFFFFFF);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceLightElevated = Color(0xFFF4F6F8);
  static const Color surfaceLightSubtle = Color(0xFFEBEEF2);
  static const Color borderLight = Color(0xFFEAEFF3);

  // Dark Mode Surfaces (Obsidian-teal charcoal + slate-teal surfaces)
  static const Color backgroundDark = Color(0xFF091112);
  static const Color sidebarDark = Color(0xFF0E191B);
  static const Color surfaceDark = Color(0xFF091112);
  static const Color surfaceDarkElevated = Color(0xFF131F21);
  static const Color surfaceDarkSubtle = Color(0xFF1A292B);
  static const Color borderDark = Color(0xFF1A282A);
  static const Color borderDarkElevated = Color(0xFF243538);

  // Typography Hierarchy
  static const Color textPrimaryLight = Color(0xFF0F172A);
  static const Color textSecondaryLight = Color(0xFF475569);
  static const Color textMutedLight = Color(0xFF7B8A99);

  static const Color textPrimaryDark = Color(0xFFF1F5F9);
  static const Color textSecondaryDark = Color(0xFFB8C7CA);
  static const Color textMutedDark = Color(0xFF7B9095);
  static const Color textSubMutedDark = Color(0xFF556A6F);

  // Semantic Status
  static const Color success = Color(0xFF10B981);
  static const Color danger = Color(0xFFEF4444);
  static const Color warning = Color(0xFFF59E0B);
  static const Color like = Color(0xFFF43F5E);
  static const Color onPrimary = Color(0xFFFFFFFF);

  // Foregrounds for saturated status surfaces (WCAG AA checked)
  static const Color onSuccess = Color(0xFFFFFFFF);
  static const Color dangerSurface = Color(0xFFDC2626);
  static const Color successTextLight = Color(0xFF047857);
  static const Color warningTextLight = Color(0xFF92400E);

  static const Color verified = Color(0xFF14B89A);
  static const Color purple = Color(0xFF7C3AED);
  static const Color info = Color(0xFF14B89A);

  // Code & Terminal Surfaces (distinct from elevated card surfaces)
  static const Color codeSurfaceDark = Color(0xFF0E1719);
  static const Color codeSurfaceLight = Color(0xFFF1F5F7);
  static const Color codeText = Color(0xFFE2ECEE);
  static const Color codeAccent = Color(0xFF2CD4B4);

  /// High-contrast emerald accent for text, icons, and links in the active theme.
  static Color accent(bool isDark) => isDark ? primaryLight : primaryActive;

  /// Soft emerald pill background in the active theme.
  static Color accentSurface(bool isDark) =>
      isDark ? primarySurfaceDark : primarySurface;

  /// Ultra-subtle hairline divider color for structural separation.
  static Color hairline(bool isDark) => isDark ? borderDark : borderLight;

  /// Borderless elevated card/panel background distinct from canvas.
  static Color cardSurface(bool isDark) =>
      isDark ? surfaceDarkElevated : surfaceLightElevated;

  /// Borderless pill/input/action-circle surface.
  static Color inputSurface(bool isDark) =>
      isDark ? surfaceDarkSubtle : surfaceLightElevated;
}
