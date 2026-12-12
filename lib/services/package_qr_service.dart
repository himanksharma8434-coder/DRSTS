import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../protocol/models/relief_package.dart';
import '../ui/theme/app_theme.dart';

class PackageQrException implements Exception {
  final String message;
  const PackageQrException(this.message);

  @override
  String toString() => message;
}

/// Handles live camera QR scanning, gallery QR image decoding, and high-res
/// printable PNG QR label generation for relief packages.
class PackageQrService {
  static const MethodChannel _channel = MethodChannel('com.bitmsg/package_qr');

  final Future<String?> Function()? customCameraScan;
  final Future<String?> Function()? customGalleryScan;

  const PackageQrService({
    this.customCameraScan,
    this.customGalleryScan,
  });

  bool get supportsNativeScanner =>
      customCameraScan != null || (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  Future<String?> scanWithCamera() async {
    if (customCameraScan != null) {
      return await customCameraScan!();
    }
    if (!supportsNativeScanner) {
      throw const PackageQrException(
        'Camera QR scanner is available on Android/iOS phones. Enter a Tracking ID or QR link below.',
      );
    }
    try {
      return await _channel.invokeMethod<String>('scanQrWithCamera');
    } on PlatformException catch (e) {
      throw PackageQrException(e.message ?? 'Camera QR scan failed.');
    }
  }

  Future<String?> scanFromGallery() async {
    if (customGalleryScan != null) {
      return await customGalleryScan!();
    }
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      throw const PackageQrException(
        'Gallery QR decoding is available on Android/iOS phones.',
      );
    }
    try {
      return await _channel.invokeMethod<String>('scanQrFromGallery');
    } on PlatformException catch (e) {
      throw PackageQrException(e.message ?? 'Could not decode QR image.');
    }
  }

  /// Renders a high-contrast 1024x1240 printable/scannable PNG label containing
  /// the self-contained [ReliefPackage.qrScanPayload] plus human-readable routing.
  Future<Uint8List> renderPrintableQrLabelPng(ReliefPackage pkg) async {
    const double width = 1024;
    const double height = 1240;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, width, height),
    );

    // Pure white card background
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, width, height),
      Paint()..color = Colors.white,
    );

    // Outer subtle slate border
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(24, 24, width - 48, height - 48),
        const Radius.circular(36),
      ),
      Paint()
        ..color = const Color(0xFFCBD0D8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );

    // Top slate header banner
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(24, 24, width - 48, 128),
        topLeft: const Radius.circular(36),
        topRight: const Radius.circular(36),
      ),
      Paint()..color = AppTheme.primary,
    );

    _drawCenteredText(
      canvas,
      text: 'BITMSG RELIEF PACKAGE QR',
      y: 54,
      width: width,
      fontSize: 30,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      letterSpacing: 1.5,
    );
    _drawCenteredText(
      canvas,
      text: '${pkg.trackingId}  •  ${pkg.priority.label.toUpperCase()}',
      y: 98,
      width: width,
      fontSize: 28,
      fontWeight: FontWeight.w600,
      color: const Color(0xFFEBF1FF),
    );

    // Paint large scannable QR code in center
    const double qrSize = 720;
    const double qrLeft = (width - qrSize) / 2;
    const double qrTop = 192;

    final qrPainter = QrPainter(
      data: pkg.qrScanPayload,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Color(0xFF151C26),
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Color(0xFF151C26),
      ),
    );
    canvas.save();
    canvas.translate(qrLeft, qrTop);
    qrPainter.paint(canvas, const Size(qrSize, qrSize));
    canvas.restore();

    // Cargo & route summary footer
    _drawCenteredText(
      canvas,
      text: '${pkg.itemName} (${pkg.quantity} ${pkg.unit})',
      y: 952,
      width: width,
      fontSize: 34,
      fontWeight: FontWeight.w700,
      color: AppTheme.onSurface,
    );
    _drawCenteredText(
      canvas,
      text: '${pkg.sourceWarehouse}  ──►  ${pkg.destinationCamp}',
      y: 1012,
      width: width,
      fontSize: 28,
      fontWeight: FontWeight.w600,
      color: AppTheme.secondary,
    );
    _drawCenteredText(
      canvas,
      text: 'Scan with bitmsg camera to verify & auto-add offline',
      y: 1126,
      width: width,
      fontSize: 24,
      fontWeight: FontWeight.w500,
      color: AppTheme.mint,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw const PackageQrException('Failed to encode QR PNG bytes.');
    }
    return byteData.buffer.asUint8List();
  }

  static void _drawCenteredText(
    Canvas canvas, {
    required String text,
    required double y,
    required double width,
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    double letterSpacing = 0,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          letterSpacing: letterSpacing,
        ),
      ),
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '...',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 96);
    tp.paint(canvas, Offset((width - tp.width) / 2, y));
  }

  /// Saves the rendered printable QR PNG label to phone Gallery (`Pictures/BitmsgQR`)
  /// on mobile, or system temp directory on desktop.
  Future<String> savePackageQrPng(ReliefPackage pkg) async {
    final pngBytes = await renderPrintableQrLabelPng(pkg);
    final filename = 'bitmsg_${pkg.trackingId}.png';

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      try {
        final saved = await _channel.invokeMethod<String>(
          'saveQrImageToGallery',
          {
            'pngBytes': pngBytes,
            'filename': filename,
          },
        );
        return saved ?? 'Pictures/BitmsgQR/$filename';
      } on PlatformException catch (e) {
        throw PackageQrException(e.message ?? 'Could not save QR image.');
      }
    }

    final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}$filename');
    await file.writeAsBytes(pngBytes, flush: true);
    return file.path;
  }
}
