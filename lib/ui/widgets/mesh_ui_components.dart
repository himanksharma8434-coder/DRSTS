import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Light Field canvas matching Stitch `#F6F7F9` void background.
class LiquidMeshBackground extends StatelessWidget {
  final Widget child;

  const LiquidMeshBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppTheme.backdropGradient),
      child: child,
    );
  }
}

/// Light Field elevated/tinted surface container with optional backdrop blur
/// for sticky overlays and responsive tactile press scaling.
class LiquidGlass extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final Color? borderColor;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final List<BoxShadow>? extraShadows;
  final bool frosted;

  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = AppTheme.radiusPill,
    this.padding,
    this.tintColor,
    this.borderColor,
    this.gradient,
    this.onTap,
    this.extraShadows,
    this.frosted = false,
  });

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    final baseColor = widget.tintColor ?? AppTheme.surfaceCard;
    final hasExplicitBorder = widget.borderColor != null || widget.gradient == null;
    final outerBorderColor = widget.borderColor ?? AppTheme.borderSubtle;

    Widget inner = Container(
      decoration: BoxDecoration(
        color: widget.gradient == null ? baseColor : null,
        gradient: widget.gradient,
        borderRadius: radius,
        border: hasExplicitBorder
            ? Border.all(color: outerBorderColor, width: 1.0)
            : null,
      ),
      padding: widget.padding,
      child: widget.child,
    );

    if (widget.frosted) {
      inner = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: AppTheme.glassBlurSigma,
          sigmaY: AppTheme.glassBlurSigma,
        ),
        child: inner,
      );
    }

    if (widget.onTap != null) {
      inner = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          splashColor: AppTheme.primary.withValues(alpha: 0.08),
          highlightColor: AppTheme.primary.withValues(alpha: 0.04),
          onHighlightChanged: _setPressed,
          onTap: widget.onTap,
          child: inner,
        ),
      );
    }

    Widget shell = RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            const BoxShadow(
              color: AppTheme.glassDropShadow,
              blurRadius: 10,
              offset: Offset(0, 2),
            ),
            ...?widget.extraShadows,
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: inner,
        ),
      ),
    );

    if (widget.onTap != null) {
      shell = AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: shell,
      );
    }

    return shell;
  }
}

/// Brand emblem matching the Light Field Stitch logo box.
class MeshBrandMark extends StatelessWidget {
  final double size;
  final double iconSize;

  const MeshBrandMark({
    super.key,
    this.size = 40,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    final outerRadius = size >= 56 ? AppTheme.radiusCard : AppTheme.radiusDefault;
    final innerRadius = size >= 56 ? AppTheme.radiusMd : AppTheme.radiusSm;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size >= 56 ? 3.0 : 1.5),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(outerRadius),
        boxShadow: const [
          BoxShadow(
            color: AppTheme.glassDropShadow,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(innerRadius),
        ),
        child: Icon(
          Icons.hub_rounded,
          color: AppTheme.primary,
          size: iconSize,
        ),
      ),
    );
  }
}

/// Circular elevated Light Field icon button (`border-radius: 100px`).
class MeshCircleIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final Color? tintColor;
  final Color? borderColor;
  final Color iconColor;
  final int? badgeCount;

  const MeshCircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.tintColor,
    this.borderColor,
    this.iconColor = AppTheme.onSurface,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final hasBadge = badgeCount != null && badgeCount! > 0;
    return Tooltip(
      message: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          LiquidGlass(
            borderRadius: AppTheme.radiusPill,
            tintColor: tintColor ?? AppTheme.surfaceElevated,
            borderColor: borderColor ?? AppTheme.borderSubtle,
            onTap: () {
              HapticFeedback.selectionClick();
              onPressed();
            },
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, size: size * 0.48, color: iconColor),
            ),
          ),
          if (hasBadge)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                height: 20,
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: AppTheme.sosRed,
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(color: AppTheme.surfaceCard, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$badgeCount',
                  style: AppTheme.microLabel.copyWith(
                    color: AppTheme.onSosRed,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Copyable monospace Device ID pill matching Light Field Stitch design.
class MeshDeviceIdRow extends StatelessWidget {
  final String deviceId;
  final bool showFingerprintIcon;
  final Color textColor;

  const MeshDeviceIdRow({
    super.key,
    required this.deviceId,
    this.showFingerprintIcon = true,
    this.textColor = AppTheme.onSurface,
  });

  void _copyId(BuildContext context) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: deviceId));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Device ID copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusPill,
      tintColor: AppTheme.surfaceCardAlt,
      borderColor: AppTheme.borderSubtle,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          if (showFingerprintIcon) ...[
            const Icon(
              Icons.fingerprint_rounded,
              size: 18,
              color: AppTheme.primary,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              deviceId,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.monoSm.copyWith(color: textColor),
            ),
          ),
          const SizedBox(width: 8),
          LiquidGlass(
            borderRadius: AppTheme.radiusPill,
            tintColor: AppTheme.surfaceElevated,
            borderColor: AppTheme.borderSubtle,
            onTap: () => _copyId(context),
            child: const SizedBox(
              width: 32,
              height: 32,
              child: Icon(
                Icons.content_copy_rounded,
                size: 15,
                color: AppTheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Builds deterministic initials for peer avatar circles.
String peerInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final word = parts.first;
    return word.length >= 2
        ? word.substring(0, 2).toUpperCase()
        : word.toUpperCase();
  }
  return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
}

/// Returns up to the first 4 characters of an ID safely.
String shortIdPrefix(String id) => id.length >= 4 ? id.substring(0, 4) : id;
