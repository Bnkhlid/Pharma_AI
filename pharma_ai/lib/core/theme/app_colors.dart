import 'package:material_ui/material_ui.dart';

/// Pharma AI petrol-teal + warm brown + light mint glassmorphism color tokens.
abstract final class AppColors {
  // Primary Petrol / Teal Brand Identity
  static const Color primary = Color(0xFF0A4F63);
  static const Color primaryLight = Color(0xFF14768F);
  static const Color primaryDark = Color(0xFF073B4C);

  static const Color secondaryTeal = Color(0xFF00A896);
  static const Color accentBadge = Color(0xFF00A896);
  static const Color deepTealSurface = Color(0xFF0A4F63);
  static const Color deepTealGradientEnd = Color(0xFF073B4C);


  // Light Mode Gradient & White Glass Surfaces
  static const Color lightGradientStart = Color(0xFFDFF2EA); // Light Mint
  static const Color lightGradientEnd = Color(0xFFFFFFFF); // Pure White
  static const Color creamHeroTint = Color(0xFFDFF2EA);

  static const Color lightBackground = Color(0xFFEEF8F4);
  static const Color lightSurface = Color(0xB8FFFFFF); // White 72%
  static const Color lightSurfaceGlass = Color(0xA6FFFFFF); // White 65%
  static const Color lightSurfaceVariant = Color(0x99DFF2EA); // Soft mint tint
  static const Color lightAppBarGlass = Color(0xBAFFFFFF); // Frosted white 73%
  static const Color lightNavGlass = Color(0xBFFFFFFF); // Frosted white 75%
  static const Color lightBorder = Color(0xD9FFFFFF); // Crisp white border
  static const Color lightHairline = Color(0x240A4F63);
  static const Color lightPrimaryText = Color(0xFF14252B);
  static const Color lightSecondaryText = Color(0xFF536972);

  // Dark Mode Deep Petrol Gradient & Subtle White Glass (8–12% opacity)
  static const Color darkGradientStart = Color(0xFF071826);
  static const Color darkGradientEnd = Color(0xFF0D2C3A);
  static const Color darkBackground = Color(0xFF071826);
  static const Color darkSurface = Color(0x17FFFFFF); // White ~9%
  static const Color darkSurfaceElevated = Color(0x1FFFFFFF); // White ~12%
  static const Color darkAppBarGlass = Color(0x1CFFFFFF); // White ~11%
  static const Color darkNavGlass = Color(0x1FFFFFFF); // White ~12%
  static const Color darkBorder = Color(0x29FFFFFF); // Translucent edge
  static const Color darkAccent = Color(0xFF14C4B2);
  static const Color darkMintText = Color(0xFFBFE8D8);
  static const Color darkPrimaryText = Color(0xFFEAF3F6);
  static const Color darkSecondaryText = Color(0xFFA8C6D0);

  // Semantic Solid Status Colors (always opaque for safety contrast)
  static const Color success = Color(0xFF22A06B);
  static const Color successSoft = Color(0xFFE6F6EE);
  static const Color warning = Color(0xFFF4B740);
  static const Color warningSoft = Color(0xFFFFF7E6);
  static const Color danger = Color(0xFFE05252);
  static const Color dangerSoft = Color(0xFFFDECEC);

  // Semantic Solid Dark Status Surfaces
  static const Color darkSuccessSoft = Color(0xFF10382C);
  static const Color darkWarningSoft = Color(0xFF3A2E14);
  static const Color darkDangerSoft = Color(0xFF3D1A20);
}
