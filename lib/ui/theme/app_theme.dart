import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Light Field Design System for bitmsg (`#F6F7F9` void / `#FFFFFF` cards).
class AppTheme {
  // Light Field Backdrop Canvas
  static const Color bgTop = Color(0xFFF6F7F9);
  static const Color bgMid = Color(0xFFF6F7F9);
  static const Color bgBottom = Color(0xFFF0F2F5);

  // Surface Hierarchy & Borders
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color surfaceCardAlt = Color(0xFFF0F2F5);
  static const Color surfaceElevated = Color(0xFFE5E7EB);
  static const Color borderSubtle = Color(0xFFE2E4E9);
  static const Color borderStrong = Color(0xFFCBD0D8);

  // Legacy Glow & Glass Token Aliases (mapped cleanly to Light Field Design System)
  static const Color glowCyan = Color(0xFF0369A1);
  static const Color glowViolet = Color(0xFF475569);
  static const Color glowPink = Color(0xFFB91C1C);

  static const Color glassBase = surfaceCard;
  static const Color glassBorder = borderSubtle;
  static const Color glassTopHighlight = Color(0xFFFFFFFF);
  static const Color glassPinkReflection = Color(0x00000000);
  static const Color glassDropShadow = Color(0x0D151C26);
  static const double glassBlurSigma = 12.0;
  static const double glassSaturation = 1.05;

  // Elevated Surface & Input Defaults
  static const Color sheetSurface = surfaceCard;
  static const Color surfaceInput = surfaceCardAlt;

  // Foreground Ink
  static const Color onSurface = Color(0xFF151C26);
  static const Color onSurfaceMuted = Color(0xFF575F6B);

  // Semantic Accents
  static const Color primary = Color(0xFF1E293B);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color primaryContainer = Color(0xFFEBF1FF);
  static const Color onPrimaryContainer = Color(0xFF151C26);

  static const Color secondary = Color(0xFF475569);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color secondaryContainer = Color(0xFFEFF0F7);
  static const Color onSecondaryContainer = Color(0xFF2E3035);

  static const Color mint = Color(0xFF047857);
  static const Color onMint = Color(0xFFFFFFFF);
  static const Color mintContainer = Color(0xFFECFDF5);
  static const Color onMintContainer = Color(0xFF064E3B);

  static const Color amber = Color(0xFF92400E);
  static const Color onAmber = Color(0xFFFFFFFF);
  static const Color amberContainer = Color(0xFFFFFBEB);
  static const Color onAmberContainer = Color(0xFF78350F);

  static const Color sosRed = Color(0xFFB91C1C);
  static const Color onSosRed = Color(0xFFFFFFFF);
  static const Color sosOrange = Color(0xFFC2410C);
  static const Color sosContainer = Color(0xFFFEF2F2);
  static const Color onSosContainer = Color(0xFF7F1D1D);

  static const Color infoBlue = Color(0xFF0369A1);
  static const Color onInfoBlue = Color(0xFFF0F9FF);
  static const Color neonPink = Color(0xFFB91C1C);

  // Radii & Spacing
  static const double radiusXs = 6.0;
  static const double radiusSm = 10.0;
  static const double radiusDefault = 14.0;
  static const double radiusMd = 16.0;
  static const double radiusCard = 20.0;
  static const double radiusCardLg = 24.0;
  static const double radiusPill = 100.0;

  // Gradients
  static const LinearGradient backdropGradient = LinearGradient(
    colors: [bgTop, bgMid, bgBottom],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, secondary],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient sosGradient = LinearGradient(
    colors: [sosRed, sosOrange],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  // Typography Scale
  static const TextStyle displayLgMobile = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 34 / 28,
    letterSpacing: -0.4,
    color: onSurface,
  );

  static const TextStyle headlineMd = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 24 / 18,
    letterSpacing: -0.15,
    color: onSurface,
  );

  static const TextStyle titleSm = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 20 / 15,
    letterSpacing: 0,
    color: onSurface,
  );

  static const TextStyle bodyMd = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 20 / 14,
    letterSpacing: 0,
    color: onSurface,
  );

  static const TextStyle bodySm = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 16 / 12,
    letterSpacing: 0.1,
    color: onSurfaceMuted,
  );

  static const TextStyle labelLg = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 18 / 14,
    letterSpacing: 0.1,
    color: onSurface,
  );

  static const TextStyle labelMd = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    height: 16 / 12,
    letterSpacing: 0.2,
    color: onSurface,
  );

  static const TextStyle microLabel = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    height: 14 / 10,
    letterSpacing: 0.8,
    color: onSurfaceMuted,
  );

  static const TextStyle monoMd = TextStyle(
    fontFamily: 'monospace',
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 16 / 12,
    fontFeatures: [FontFeature.tabularFigures()],
    color: onSurface,
  );

  static const TextStyle monoSm = TextStyle(
    fontFamily: 'monospace',
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 14 / 11,
    fontFeatures: [FontFeature.tabularFigures()],
    color: onSurfaceMuted,
  );

  static Route<T> smoothRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.05, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bgTop,
      primaryColor: primary,
      canvasColor: surfaceCard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: const ColorScheme.light(
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: onPrimaryContainer,
        secondary: secondary,
        onSecondary: onSecondary,
        secondaryContainer: secondaryContainer,
        onSecondaryContainer: onSecondaryContainer,
        tertiary: mint,
        onTertiary: onMint,
        surface: surfaceCard,
        onSurface: onSurface,
        surfaceContainerHighest: surfaceElevated,
        error: sosRed,
        onError: onSosRed,
        outline: borderSubtle,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: headlineMd,
        iconTheme: IconThemeData(color: onSurface),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceCardAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        hintStyle: bodyMd.copyWith(color: onSurfaceMuted),
        labelStyle: labelMd.copyWith(color: onSurfaceMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusDefault),
          borderSide: const BorderSide(color: borderSubtle, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusDefault),
          borderSide: const BorderSide(color: borderSubtle, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusDefault),
          borderSide: const BorderSide(color: primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusDefault),
          borderSide: const BorderSide(color: sosRed, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceCard,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCardLg),
          side: const BorderSide(color: borderSubtle, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: primary,
        contentTextStyle: labelMd.copyWith(color: onPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusPill),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: const DividerThemeData(
        color: borderSubtle,
        thickness: 1,
        space: 16,
      ),
    );
  }

  /// Compatibility alias pointing to [lightTheme].
  static ThemeData get darkTheme => lightTheme;
}

/// Smooth bouncing scroll physics & multi-device pointer dragging across the app.
class MeshScrollBehavior extends MaterialScrollBehavior {
  const MeshScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
}
