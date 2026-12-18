import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../config/theme.dart';
import '../utils/safe_parse.dart';

/// Memory-safe, crash-proof image/signature widget.
///
/// Prevents Android OOM crashes by:
/// 1. Memoizing decoded Base64 bytes in widget state (never decoding inside build()).
/// 2. Always bounding native image decoding via `cacheWidth` so 12MP-48MP camera
///    photos do not expand into 48MB-192MB RGBA bitmaps in RAM.
/// 3. Handling malformed Base64, missing local files, offline network URLs,
///    relative `/uploads/...` server paths, and PDF attachments without throwing.
class SafeMediaImage extends StatefulWidget {
  final String? source;
  final double? width;
  final double? height;
  final int maxDecodeWidth;
  final BoxFit fit;
  final Widget? fallback;

  const SafeMediaImage({
    super.key,
    required this.source,
    this.width,
    this.height,
    this.maxDecodeWidth = 480,
    this.fit = BoxFit.cover,
    this.fallback,
  });

  @override
  State<SafeMediaImage> createState() => _SafeMediaImageState();
}

class _SafeMediaImageState extends State<SafeMediaImage> {
  Uint8List? _decodedBytes;
  String? _cachedSource;

  @override
  void initState() {
    super.initState();
    _prepareSource();
  }

  @override
  void didUpdateWidget(covariant SafeMediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _prepareSource();
    }
  }

  void _prepareSource() {
    final raw = widget.source?.trim();
    _cachedSource = raw;
    _decodedBytes = null;

    if (raw == null || raw.isEmpty) return;
    if (SafeParse.isPdfDocument(raw)) return;

    final isUrl = raw.startsWith('http://') ||
        raw.startsWith('https://') ||
        raw.startsWith('/uploads/');
    final isLikelyLocalPath = raw.startsWith('/') ||
        raw.startsWith('file://') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(raw);

    if (raw.startsWith('data:image/') || (!isUrl && !isLikelyLocalPath)) {
      _decodedBytes = SafeParse.tryDecodeBase64Image(raw);
    }
  }

  Widget _buildFallback() {
    if (widget.fallback != null) return widget.fallback!;
    return Container(
      width: widget.width,
      height: widget.height,
      color: Colors.white.withOpacity(0.06),
      child: const Center(
        child: Icon(Icons.image_not_supported_outlined, color: AppTheme.textMuted, size: 22),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _cachedSource ?? '';
    if (path.isEmpty) return _buildFallback();

    if (SafeParse.isPdfDocument(path)) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: Colors.white.withOpacity(0.08),
        child: const Center(
          child: Icon(Icons.picture_as_pdf, color: AppTheme.amberGold, size: 24),
        ),
      );
    }

    final safeCacheWidth = widget.maxDecodeWidth.clamp(64, 1280);
    final filterQuality = safeCacheWidth <= 200 ? FilterQuality.low : FilterQuality.medium;

    // 1. Memoized Base64 image / signature
    if (_decodedBytes != null) {
      return Image.memory(
        _decodedBytes!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: safeCacheWidth,
        gaplessPlayback: true,
        filterQuality: filterQuality,
        errorBuilder: (_, __, ___) => _buildFallback(),
      );
    }

    // 2. Full HTTP/HTTPS URL or relative server `/uploads/...` URL
    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('/uploads/')) {
      final serverUrl = AppConfig.baseUrl.replaceAll(RegExp(r'/$'), '');
      final fullUrl = path.startsWith('/uploads/') ? '$serverUrl$path' : path;
      return Image.network(
        fullUrl,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: safeCacheWidth,
        gaplessPlayback: true,
        filterQuality: filterQuality,
        loadingBuilder: (ctx, child, progress) {
          if (progress == null) return child;
          return Container(
            width: widget.width,
            height: widget.height,
            color: Colors.white.withOpacity(0.05),
            child: const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.skyBlue),
              ),
            ),
          );
        },
        errorBuilder: (_, __, ___) => _buildFallback(),
      );
    }

    // 3. Local device file
    if (!kIsWeb) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          return Image.file(
            file,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            cacheWidth: safeCacheWidth,
            gaplessPlayback: true,
            filterQuality: filterQuality,
            errorBuilder: (_, __, ___) => _buildFallback(),
          );
        }
      } catch (_) {
        // Fall through to fallback
      }
    }

    return _buildFallback();
  }
}
