import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../utils/safe_parse.dart';
import 'safe_media_image.dart';

class BankDocumentPreview extends StatelessWidget {
  final String? imagePath;
  final double size;
  final bool enableZoomOnClick;
  final BorderRadius? borderRadius;

  /// When true (recommended for dense list rows), remote server URLs (`/uploads/...`
  /// or `http(s)://`) and Base64 blobs render a lightweight attachment badge instead of
  /// firing dozens/hundreds of simultaneous network image downloads while scrolling or
  /// starting up. Tapping still opens the full zoom preview dialog on demand.
  final bool deferRemoteLoad;

  const BankDocumentPreview({
    super.key,
    required this.imagePath,
    this.size = 48.0,
    this.enableZoomOnClick = true,
    this.borderRadius,
    this.deferRemoteLoad = false,
  });

  static bool _isRemoteOrBase64(String path) {
    return path.startsWith('/uploads/') ||
        path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('data:');
  }

  void _showZoomDialog(BuildContext context) {
    if (imagePath == null || imagePath!.trim().isEmpty) return;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppTheme.cardBackground,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderLight),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 20, offset: Offset(0, 10)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Dialog Header
                  Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.account_balance, color: AppTheme.skyBlue, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'Bank Passbook / Document',
                              style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.textWhite, fontSize: 14),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: AppTheme.textMuted, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppTheme.borderLight),

                  // Image Container (bounded decode width prevents OOM on high-res photos)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.65,
                      maxWidth: MediaQuery.of(context).size.width * 0.9,
                    ),
                    child: InteractiveViewer(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
                        child: SafeMediaImage(
                          source: imagePath,
                          width: 400,
                          height: 400,
                          maxDecodeWidth: 1080,
                          fit: BoxFit.contain,
                          fallback: _buildErrorFallback(400),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget content = _buildPreviewContent(context);

    if (borderRadius != null) {
      content = ClipRRect(borderRadius: borderRadius!, child: content);
    }

    if (enableZoomOnClick && imagePath != null && imagePath!.trim().isNotEmpty) {
      return GestureDetector(
        onTap: () => _showZoomDialog(context),
        child: content,
      );
    }

    return content;
  }

  Widget _buildPreviewContent(BuildContext context) {
    final path = imagePath?.trim() ?? '';

    if (path.isEmpty) {
      return Container(
        width: size,
        height: size,
        color: Colors.white.withOpacity(0.05),
        child: Icon(Icons.camera_alt, color: AppTheme.skyBlue, size: size * 0.5),
      );
    }

    if (SafeParse.isPdfDocument(path)) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppTheme.amberGold.withOpacity(0.15),
          border: Border.all(color: AppTheme.amberGold.withOpacity(0.4)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.picture_as_pdf, color: AppTheme.amberGold, size: size * 0.5),
      );
    }

    // In dense history lists, avoid blasting the network & image decoder with
    // dozens/hundreds of full-resolution remote photos at once.
    if (deferRemoteLoad && _isRemoteOrBase64(path)) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppTheme.emeraldPrimary.withOpacity(0.16),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.emeraldPrimary.withOpacity(0.55)),
        ),
        child: Tooltip(
          message: 'Tap to view bank passbook photo',
          child: Icon(Icons.photo_library_outlined, color: AppTheme.emeraldLight, size: size * 0.52),
        ),
      );
    }

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final int decodeWidth = size <= 80
        ? (size * dpr).round().clamp(64, 192)
        : (size <= 240 ? 480 : 1080);

    return SafeMediaImage(
      source: path,
      width: size,
      height: size,
      maxDecodeWidth: decodeWidth,
      fit: BoxFit.cover,
      fallback: _buildErrorFallback(size),
    );
  }

  Widget _buildErrorFallback(double boxSize) {
    return Container(
      width: boxSize,
      height: boxSize,
      color: Colors.white.withOpacity(0.08),
      child: Center(
        child: Icon(Icons.account_balance, color: AppTheme.skyBlue, size: (boxSize * 0.45).clamp(18.0, 64.0)),
      ),
    );
  }
}
