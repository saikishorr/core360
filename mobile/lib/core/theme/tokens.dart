import 'package:material_ui/material_ui.dart';

/// Core360 design tokens. See DESIGN_SYSTEM.md for usage rules.
abstract final class AppColors {
  // Brand
  static const navy = Color(0xFF0B1B3F); // primary – deep navy
  static const navyLight = Color(0xFF1E3A8A); // Core360 (platform) accent
  static const navyDark = Color(0xFF93C5FD); // primary and platform accent on dark surfaces
  static const lifeBlue = Color(0xFF2563EB); // LifeOS – electric blue
  static const financeGreen = Color(0xFF047857); // FinTrack – emerald (700: WCAG AA for white text on filled buttons)
  static const careerPurple = Color(0xFF7C3AED); // CareerOS – royal purple
  static const devTeal = Color(0xFF115E59); // DevDesk – teal (800: WCAG AA for small text on light tints)

  // Dark-mode tints of module accents (higher luminance for contrast on dark surfaces)
  static const lifeBlueDark = Color(0xFF60A5FA);
  static const financeGreenDark = Color(0xFF34D399);
  static const careerPurpleDark = Color(0xFFA78BFA);
  static const devTealDark = Color(0xFF2DD4BF);

  // Semantic
  static const success = Color(0xFF16A34A);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);
  static const info = Color(0xFF0284C7);

  // Neutrals (light)
  static const bgLight = Color(0xFFF6F7FB);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const borderLight = Color(0xFFE3E7EF);
  static const textLight = Color(0xFF0F172A);
  static const mutedLight = Color(0xFF5B6476);

  // Neutrals (dark)
  static const bgDark = Color(0xFF0A0F1C);
  static const surfaceDark = Color(0xFF121A2B);
  static const borderDark = Color(0xFF243049);
  static const textDark = Color(0xFFE7ECF5);
  static const mutedDark = Color(0xFF9AA6BD);
}

abstract final class Spacing {
  static const xxs = 2.0;
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const page = EdgeInsets.symmetric(horizontal: 16, vertical: 12);
}

abstract final class Radii {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const card = BorderRadius.all(Radius.circular(lg));
  static const chip = BorderRadius.all(Radius.circular(sm));
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
  static const curve = Curves.easeOutCubic;
}

/// The four product modules, each with its own accent colour.
enum AppModule {
  life('LifeOS', Icons.self_improvement_rounded),
  finance('FinTrack', Icons.account_balance_wallet_rounded),
  career('CareerOS', Icons.work_rounded),
  dev('DevDesk', Icons.terminal_rounded),
  platform('Core360', Icons.hub_rounded);

  const AppModule(this.label, this.icon);

  final String label;
  final IconData icon;

  Color accent(Brightness b) => switch (this) {
        AppModule.life => b == Brightness.dark ? AppColors.lifeBlueDark : AppColors.lifeBlue,
        AppModule.finance => b == Brightness.dark ? AppColors.financeGreenDark : AppColors.financeGreen,
        AppModule.career => b == Brightness.dark ? AppColors.careerPurpleDark : AppColors.careerPurple,
        AppModule.dev => b == Brightness.dark ? AppColors.devTealDark : AppColors.devTeal,
        AppModule.platform => b == Brightness.dark ? AppColors.navyDark : AppColors.navyLight,
      };

  static AppModule fromName(String? module) => switch (module) {
        'life' => AppModule.life,
        'finance' => AppModule.finance,
        'career' => AppModule.career,
        'dev' => AppModule.dev,
        _ => AppModule.platform,
      };
}

extension ModuleColors on BuildContext {
  Color accentOf(AppModule module) => module.accent(Theme.of(this).brightness);

  /// Danger colour readable as text in both themes (the base red is too dark on dark surfaces).
  Color get dangerText => Theme.of(this).brightness == Brightness.dark ? const Color(0xFFF87171) : AppColors.danger;

  /// Text/icon colour on a filled module-accent surface (dark-mode accents are light, so they need dark text).
  Color get onAccent => Theme.of(this).brightness == Brightness.dark ? const Color(0xFF0B1220) : Colors.white;

  /// [color] made just dark (or, in dark mode, light) enough to be read as text on [on], by default the card surface.
  /// Status colours such as amber are fine for icons and bars, but too weak for small text.
  Color readable(Color color, {Color? on}) {
    final dark = Theme.of(this).brightness == Brightness.dark;
    final back = (on ?? Theme.of(this).colorScheme.surface).computeLuminance();
    var hsl = HSLColor.fromColor(color.withValues(alpha: 1));
    for (var i = 0; i < 40; i++) {
      final own = hsl.toColor().computeLuminance();
      final ratio = own > back ? (own + 0.05) / (back + 0.05) : (back + 0.05) / (own + 0.05);
      // A little above the 4.5 of WCAG AA, because the page behind a card is slightly darker than the card.
      if (ratio >= 4.8) break;
      hsl = hsl.withLightness((hsl.lightness + (dark ? 0.02 : -0.02)).clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }

  Color get mutedText => Theme.of(this).brightness == Brightness.dark ? AppColors.mutedDark : AppColors.mutedLight;

  Color get borderColor => Theme.of(this).brightness == Brightness.dark ? AppColors.borderDark : AppColors.borderLight;
}
