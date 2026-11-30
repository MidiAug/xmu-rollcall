import 'package:flutter/material.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// Subtle domain tint for service symbols; keeps low saturation in light mode
/// and luminous depth in dark mode without loud neon blocks.
enum AppServiceTone { primary, emerald, amber, indigo, teal }

/// A single symbol family at a common optical size, separate from its hit area.
class AppServiceSymbol extends StatelessWidget {
  const AppServiceSymbol({
    super.key,
    this.icon,
    this.child,
    this.size = 40,
    this.iconSize,
    this.tone = AppServiceTone.primary,
  }) : assert(icon != null || child != null);

  final IconData? icon;
  final Widget? child;
  final double size;
  final double? iconSize;
  final AppServiceTone tone;

  ({List<Color> fill, Color rim, Color fg}) _resolveTone(AppPalette p) {
    final dark = p.isDark;
    return switch (tone) {
      AppServiceTone.primary => (
        fill: p.iconWellColors,
        rim: p.iconWellRim,
        fg: p.primary,
      ),
      AppServiceTone.emerald => (
        fill: dark
            ? const [Color(0xFF1D3A31), Color(0xFF183129)]
            : const [Color(0xFFEEFBF4), Color(0xFFE0F5EA)],
        rim: dark ? const Color(0xFF2F5E4E) : const Color(0xFFC4EAD5),
        fg: p.success,
      ),
      AppServiceTone.amber => (
        fill: dark
            ? const [Color(0xFF3D311E), Color(0xFF332818)]
            : const [Color(0xFFFFF8EB), Color(0xFFFEF0D6)],
        rim: dark ? const Color(0xFF634E2E) : const Color(0xFFF5DFB3),
        fg: p.warning,
      ),
      AppServiceTone.indigo => (
        fill: dark
            ? const [Color(0xFF2D2E4B), Color(0xFF252640)]
            : const [Color(0xFFF3F4FF), Color(0xFFE8EAFF)],
        rim: dark ? const Color(0xFF474975) : const Color(0xFFD5D9FA),
        fg: dark ? const Color(0xFFA0A8FF) : const Color(0xFF4B55D6),
      ),
      AppServiceTone.teal => (
        fill: dark
            ? const [Color(0xFF1B3840), Color(0xFF162F36)]
            : const [Color(0xFFEEF9FB), Color(0xFFDEF3F7)],
        rim: dark ? const Color(0xFF2E5C69) : const Color(0xFFC1E7EF),
        fg: dark ? const Color(0xFF6CD3E6) : const Color(0xFF0A7A91),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final resolved = _resolveTone(p);
    final fg = highContrast ? p.primary : resolved.fg;
    final effectiveIconSize = iconSize ?? (size <= 32 ? 16.0 : size * .54);
    final radius = size <= 32
        ? 9.0
        : size >= 38
        ? AppRadii.subWell
        : AppRadii.input;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: highContrast ? p.surface : null,
          gradient: highContrast
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: resolved.fill,
                ),
          border: Border.all(color: highContrast ? p.primary : resolved.rim),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child != null
            ? IconTheme.merge(
                data: IconThemeData(color: fg, size: effectiveIconSize),
                child: Center(child: child!),
              )
            : Icon(icon, size: effectiveIconSize, color: fg),
      ),
    );
  }
}
