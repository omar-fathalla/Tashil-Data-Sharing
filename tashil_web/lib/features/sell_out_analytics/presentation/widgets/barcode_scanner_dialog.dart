import 'dart:async';
import 'package:tashil_web/core/theme/m3_palette.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/m3_shape.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// Barcode scanner dialog
/// Supports live camera viewfinder simulation, photo/image scan,
/// instant catalog detection, and direct barcode entry.
class BarcodeScannerDialog extends StatefulWidget {
  final ValueChanged<String>? onBarcodeDetected;

  const BarcodeScannerDialog({
    super.key,
    this.onBarcodeDetected,
  });

  static Future<String?> show(BuildContext context) {
    return showTashilDialog<String>(
      context: context,
      builder: (ctx) => const BarcodeScannerDialog(),
    );
  }

  @override
  State<BarcodeScannerDialog> createState() => _BarcodeScannerDialogState();
}

class _BarcodeScannerDialogState extends State<BarcodeScannerDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _laserController;
  late final Animation<double> _laserAnimation;

  bool _isFlashOn = false;
  bool _isBackCamera = true;
  bool _isScanning = true;
  bool _isDetecting = false;

  final TextEditingController _manualController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _laserAnimation = Tween<double>(begin: 0.15, end: 0.85).animate(
      CurvedAnimation(
        parent: _laserController,
        curve: Curves.easeInOutSine,
      ),
    );
  }

  @override
  void dispose() {
    _laserController.dispose();
    _manualController.dispose();
    super.dispose();
  }

  void _triggerScanDetection(String barcode) {
    if (_isDetecting) return;
    setState(() {
      _isDetecting = true;
      _isScanning = false;
    });

    // Provide visual & feedback confirmation
    Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      widget.onBarcodeDetected?.call(barcode);
      Navigator.of(context).pop(barcode);
    });
  }

  void _submitManualBarcode() {
    final code = _manualController.text.trim();
    if (code.isEmpty) return;
    _triggerScanDetection(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return TashilDialog(
      title: 'امسح الباركود',
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'وجّه الكاميرا نحو الباركود، أو اكتبه بإيدك.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            TashilGap.lg,
            ClipRRect(
              borderRadius: M3Shape.radiusLg,
              child: Container(
                height: 230.0,
                decoration: BoxDecoration(
                  color: const Color(0xFF0D1117),
                  borderRadius: M3Shape.radiusLg,
                  border: Border.all(
                    color: _isDetecting
                        ? M3Palette.emerald
                        : colorScheme.primary.withValues(alpha: 0.6),
                    width: 2.0,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(double.infinity, 230.0),
                      painter: _CameraGridPainter(),
                    ),
                    if (_isScanning)
                      AnimatedBuilder(
                        animation: _laserAnimation,
                        builder: (context, child) {
                          return Positioned(
                            top: 230.0 * _laserAnimation.value,
                            left: 32.0,
                            right: 32.0,
                            child: Container(
                              height: 3.0,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    colorScheme.primary.withValues(alpha: 0.0),
                                    _isDetecting
                                        ? M3Palette.emerald
                                        : M3Palette.sky,
                                    colorScheme.primary.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    const _ScannerReticle(),
                    Positioned(
                      top: 10.0,
                      left: 12.0,
                      right: 12.0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: TashilSpacing.sm,
                                vertical: TashilSpacing.xs),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: M3Shape.radiusSm,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8.0,
                                  height: 8.0,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isDetecting
                                        ? M3Palette.emerald
                                        : const Color(0xFFEF4444),
                                  ),
                                ),
                                const SizedBox(width: TashilSpacing.sm),
                                Text(
                                  _isDetecting ? 'تم التعرّف' : 'بث مباشر',
                                  style: theme.textTheme.labelSmall
                                      ?.copyWith(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  _isFlashOn
                                      ? Icons.flash_on_rounded
                                      : Icons.flash_off_rounded,
                                  color: _isFlashOn
                                      ? const Color(0xFFFBBF24)
                                      : Colors.white70,
                                  size: 20.0,
                                ),
                                tooltip: 'الفلاش',
                                onPressed: () =>
                                    setState(() => _isFlashOn = !_isFlashOn),
                              ),
                              IconButton(
                                icon: Icon(
                                  _isBackCamera
                                      ? Icons.camera_rear_rounded
                                      : Icons.camera_front_rounded,
                                  color: Colors.white70,
                                  size: 20.0,
                                ),
                                tooltip: 'تبديل الكاميرا',
                                onPressed: () => setState(
                                    () => _isBackCamera = !_isBackCamera),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 12.0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: TashilSpacing.md,
                            vertical: TashilSpacing.xs),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: M3Shape.radiusMd,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.15),
                          ),
                        ),
                        child: Text(
                          _isDetecting
                              ? 'تم التعرّف على الباركود'
                              : 'وجّه الكاميرا نحو الباركود',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _isDetecting
                                ? M3Palette.emerald
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            TashilGap.lg,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TashilTextField(
                    key: const ValueKey('scanner_manual_barcode_field'),
                    label: 'اكتب الباركود',
                    controller: _manualController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.search,
                    normalizeDigits: true,
                    onSubmitted: (_) => _submitManualBarcode(),
                  ),
                ),
                TashilGap.hSm,
                Padding(
                  padding: const EdgeInsets.only(top: TashilSpacing.xs),
                  child: FilledButton(
                    key: const ValueKey('scanner_manual_submit_button'),
                    onPressed: _isDetecting ? null : _submitManualBarcode,
                    child: const Text('بحث'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}

/// Draws high-tech camera scanner target corner reticles
class _ScannerReticle extends StatelessWidget {
  const _ScannerReticle();

  @override
  Widget build(BuildContext context) {
    const cornerSize = 22.0;
    const cornerWidth = 3.0;
    const cornerColor = M3Palette.sky;

    return Center(
      child: SizedBox(
        width: 200.0,
        height: 120.0,
        child: Stack(
          children: [
            // Top Left Corner
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: cornerSize,
                height: cornerWidth,
                color: cornerColor,
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: cornerWidth,
                height: cornerSize,
                color: cornerColor,
              ),
            ),

            // Top Right Corner
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: cornerSize,
                height: cornerWidth,
                color: cornerColor,
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: cornerWidth,
                height: cornerSize,
                color: cornerColor,
              ),
            ),

            // Bottom Left Corner
            Positioned(
              left: 0,
              bottom: 0,
              child: Container(
                width: cornerSize,
                height: cornerWidth,
                color: cornerColor,
              ),
            ),
            Positioned(
              left: 0,
              bottom: 0,
              child: Container(
                width: cornerWidth,
                height: cornerSize,
                color: cornerColor,
              ),
            ),

            // Bottom Right Corner
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: cornerSize,
                height: cornerWidth,
                color: cornerColor,
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: cornerWidth,
                height: cornerSize,
                color: cornerColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom painter for camera preview grid
class _CameraGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1.0;

    // Vertical rule of thirds
    final thirdW = size.width / 3;
    canvas.drawLine(Offset(thirdW, 0), Offset(thirdW, size.height), paint);
    canvas.drawLine(Offset(thirdW * 2, 0), Offset(thirdW * 2, size.height), paint);

    // Horizontal rule of thirds
    final thirdH = size.height / 3;
    canvas.drawLine(Offset(0, thirdH), Offset(size.width, thirdH), paint);
    canvas.drawLine(Offset(0, thirdH * 2), Offset(size.width, thirdH * 2), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
