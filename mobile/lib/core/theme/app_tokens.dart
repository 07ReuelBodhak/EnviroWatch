import 'package:flutter/material.dart';

/// Canonical spacing scale (8-point rhythm) from DESIGN_TOKENS.md.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// Canonical component radii and heights from DESIGN_TOKENS.md.
abstract final class AppRadii {
  static const double badge = 8;
  static const double segment = 8;
  static const double input = 12;
  static const double button = 12;
  static const double card = 16;
  static const double sheet = 20;
}

abstract final class AppSizes {
  static const double buttonHeight = 48;
  static const double inputHeight = 48;
  static const double segmentHeight = 44;
  static const double maxContentWidth = 480;
}

/// Theme-aware color tokens from DESIGN_TOKENS.md.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surfaceCard,
    required this.surfaceSubtle,
    required this.surfaceElevated,
    required this.primary,
    required this.onPrimary,
    required this.primaryAccent,
    required this.secondaryFill,
    required this.onSecondary,
    required this.onSurface,
    required this.onSurfaceMuted,
    required this.hintText,
    required this.borderInteractive,
    required this.borderSubtle,
    required this.lowFill,
    required this.lowText,
    required this.moderateFill,
    required this.moderateText,
    required this.highFill,
    required this.highText,
    required this.infoFill,
    required this.infoText,
    required this.errorFill,
    required this.errorText,
  });

  final Color background;
  final Color surfaceCard;
  final Color surfaceSubtle;
  final Color surfaceElevated;
  final Color primary;
  final Color onPrimary;
  final Color primaryAccent;
  final Color secondaryFill;
  final Color onSecondary;
  final Color onSurface;
  final Color onSurfaceMuted;
  final Color hintText;
  final Color borderInteractive;
  final Color borderSubtle;
  final Color lowFill;
  final Color lowText;
  final Color moderateFill;
  final Color moderateText;
  final Color highFill;
  final Color highText;
  final Color infoFill;
  final Color infoText;
  final Color errorFill;
  final Color errorText;

  static const AppColors light = AppColors(
    background: Color(0xFFFFF9EF),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFFAF3E7),
    surfaceElevated: Color(0xFFF4EDE1),
    primary: Color(0xFF546B41),
    onPrimary: Color(0xFFFFFFFF),
    primaryAccent: Color(0xFF3D532B),
    secondaryFill: Color(0xFFD5EAB2),
    onSecondary: Color(0xFF3B4C23),
    onSurface: Color(0xFF1E1B14),
    onSurfaceMuted: Color(0xFF44483F),
    hintText: Color(0xFF6B7065),
    borderInteractive: Color(0xFF74796E),
    borderSubtle: Color(0xFFC4C8BB),
    lowFill: Color(0xFFEFF0DD),
    lowText: Color(0xFF546B41),
    moderateFill: Color(0xFFFFF4E0),
    moderateText: Color(0xFF8A5A00),
    highFill: Color(0xFFFCECE9),
    highText: Color(0xFF9E382B),
    infoFill: Color(0xFFEBF2F5),
    infoText: Color(0xFF3B5F6E),
    errorFill: Color(0xFFFFDAD6),
    errorText: Color(0xFFBA1A1A),
  );

  static const AppColors dark = AppColors(
    background: Color(0xFF121511),
    surfaceCard: Color(0xFF1C211A),
    surfaceSubtle: Color(0xFF232920),
    surfaceElevated: Color(0xFF2D342A),
    primary: Color(0xFF5E7848),
    onPrimary: Color(0xFFFFFFFF),
    primaryAccent: Color(0xFF99AD7A),
    secondaryFill: Color(0xFF2A3325),
    onSecondary: Color(0xFFD0EBB7),
    onSurface: Color(0xFFF2F0E6),
    onSurfaceMuted: Color(0xFFA3AD9E),
    hintText: Color(0xFF8E9889),
    borderInteractive: Color(0xFF8E9889),
    borderSubtle: Color(0xFF343D30),
    lowFill: Color(0xFF232E1E),
    lowText: Color(0xFF99AD7A),
    moderateFill: Color(0xFF332814),
    moderateText: Color(0xFFE8B25C),
    highFill: Color(0xFF381E1B),
    highText: Color(0xFFF29A8E),
    infoFill: Color(0xFF1C2B31),
    infoText: Color(0xFF8AB4C4),
    errorFill: Color(0xFF3B1817),
    errorText: Color(0xFFF2B8B5),
  );

  static AppColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AppColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  AppColors copyWith({
    Color? background,
    Color? surfaceCard,
    Color? surfaceSubtle,
    Color? surfaceElevated,
    Color? primary,
    Color? onPrimary,
    Color? primaryAccent,
    Color? secondaryFill,
    Color? onSecondary,
    Color? onSurface,
    Color? onSurfaceMuted,
    Color? hintText,
    Color? borderInteractive,
    Color? borderSubtle,
    Color? lowFill,
    Color? lowText,
    Color? moderateFill,
    Color? moderateText,
    Color? highFill,
    Color? highText,
    Color? infoFill,
    Color? infoText,
    Color? errorFill,
    Color? errorText,
  }) {
    return AppColors(
      background: background ?? this.background,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryAccent: primaryAccent ?? this.primaryAccent,
      secondaryFill: secondaryFill ?? this.secondaryFill,
      onSecondary: onSecondary ?? this.onSecondary,
      onSurface: onSurface ?? this.onSurface,
      onSurfaceMuted: onSurfaceMuted ?? this.onSurfaceMuted,
      hintText: hintText ?? this.hintText,
      borderInteractive: borderInteractive ?? this.borderInteractive,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      lowFill: lowFill ?? this.lowFill,
      lowText: lowText ?? this.lowText,
      moderateFill: moderateFill ?? this.moderateFill,
      moderateText: moderateText ?? this.moderateText,
      highFill: highFill ?? this.highFill,
      highText: highText ?? this.highText,
      infoFill: infoFill ?? this.infoFill,
      infoText: infoText ?? this.infoText,
      errorFill: errorFill ?? this.errorFill,
      errorText: errorText ?? this.errorText,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryAccent: Color.lerp(primaryAccent, other.primaryAccent, t)!,
      secondaryFill: Color.lerp(secondaryFill, other.secondaryFill, t)!,
      onSecondary: Color.lerp(onSecondary, other.onSecondary, t)!,
      onSurface: Color.lerp(onSurface, other.onSurface, t)!,
      onSurfaceMuted: Color.lerp(onSurfaceMuted, other.onSurfaceMuted, t)!,
      hintText: Color.lerp(hintText, other.hintText, t)!,
      borderInteractive: Color.lerp(
        borderInteractive,
        other.borderInteractive,
        t,
      )!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      lowFill: Color.lerp(lowFill, other.lowFill, t)!,
      lowText: Color.lerp(lowText, other.lowText, t)!,
      moderateFill: Color.lerp(moderateFill, other.moderateFill, t)!,
      moderateText: Color.lerp(moderateText, other.moderateText, t)!,
      highFill: Color.lerp(highFill, other.highFill, t)!,
      highText: Color.lerp(highText, other.highText, t)!,
      infoFill: Color.lerp(infoFill, other.infoFill, t)!,
      infoText: Color.lerp(infoText, other.infoText, t)!,
      errorFill: Color.lerp(errorFill, other.errorFill, t)!,
      errorText: Color.lerp(errorText, other.errorText, t)!,
    );
  }
}
