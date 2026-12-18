import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Defensive parsing utilities to ensure malformed server responses,
/// captive portals, or legacy SQLite rows never throw uncaught exceptions.
class SafeParse {
  static double toDouble(dynamic value, [double fallback = 0.0]) {
    if (value == null) return fallback;
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite ? d : fallback;
    }
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return fallback;
  }

  static double? toNullableDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) {
      final d = value.toDouble();
      return d.isFinite ? d : null;
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      final parsed = double.tryParse(trimmed);
      return (parsed != null && parsed.isFinite) ? parsed : null;
    }
    return null;
  }

  static int toInt(dynamic value, [int fallback = 0]) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) {
      return value.isFinite ? value.toInt() : fallback;
    }
    if (value is String) {
      final trimmed = value.trim();
      final i = int.tryParse(trimmed);
      if (i != null) return i;
      final d = double.tryParse(trimmed);
      if (d != null && d.isFinite) return d.toInt();
    }
    return fallback;
  }

  static bool toBool(dynamic value, [bool fallback = false]) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return fallback;
  }

  static DateTime toDateTime(dynamic value, [DateTime? fallback]) {
    if (value is DateTime) return value;
    if (value is String && value.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
    return fallback ?? DateTime.now();
  }

  static dynamic tryJsonDecode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (e) {
      debugPrint('⚠️ SafeParse.tryJsonDecode failed: $e');
      return null;
    }
  }

  /// Safely decodes a Base64 image/signature string (either raw Base64 or
  /// `data:image/...;base64,...`). Returns null instead of throwing on invalid
  /// strings, URLs, or truncated payloads.
  static Uint8List? tryDecodeBase64Image(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    // Reject obvious URLs or file paths before attempting base64 decode
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('/uploads/') ||
        trimmed.startsWith('/data/') ||
        trimmed.startsWith('/storage/') ||
        trimmed.startsWith('file://')) {
      return null;
    }
    try {
      String payload = trimmed;
      if (payload.startsWith('data:')) {
        final commaIdx = payload.indexOf(',');
        if (commaIdx == -1 || commaIdx >= payload.length - 1) return null;
        payload = payload.substring(commaIdx + 1);
      }
      final cleaned = payload.replaceAll(RegExp(r'\s+'), '');
      if (cleaned.isEmpty) return null;
      final bytes = base64Decode(cleaned);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Checks whether a URL/path points to a PDF document rather than an image.
  static bool isPdfDocument(String? path) {
    if (path == null || path.isEmpty) return false;
    final lower = path.trim().toLowerCase();
    return lower.startsWith('data:application/pdf') ||
        lower.endsWith('.pdf') ||
        lower.contains('.pdf?');
  }
}

/// Top-level function for `compute()` isolate JSON decoding of large API responses.
dynamic decodeJsonSafelyInIsolate(String body) {
  try {
    return jsonDecode(body);
  } catch (_) {
    return null;
  }
}
