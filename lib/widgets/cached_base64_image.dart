import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../utils/base64_image_cache.dart';

/// Decodes (via [Base64ImageCache]) or loads a network image once, then
/// rasterizes at a device-pixel-aware size to keep scroll jank down.
class CachedBase64Image extends StatelessWidget {
  const CachedBase64Image({
    super.key,
    this.source,
    this.bytes,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.gaplessPlayback = true,
    this.alignment = Alignment.center,
    this.decodeWidth,
    this.decodeHeight,
    this.errorBuilder,
    this.filterQuality = FilterQuality.low,
  });

  final String? source;
  final Uint8List? bytes;
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool gaplessPlayback;
  final AlignmentGeometry alignment;
  /// Logical pixels used when [width]/[height] are unbounded.
  final double? decodeWidth;
  final double? decodeHeight;
  final ImageErrorWidgetBuilder? errorBuilder;
  final FilterQuality filterQuality;

  int? _cachePx(BuildContext context, double? logical, double? fallback) {
    final value = (logical != null && logical.isFinite && logical > 0)
        ? logical
        : fallback;
    if (value == null || !value.isFinite || value <= 0) return null;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return (value * dpr).round().clamp(1, 4096);
  }

  @override
  Widget build(BuildContext context) {
    final fallback = errorBuilder ??
        (ctx, error, stack) => const SizedBox.shrink();

    if (Base64ImageCache.isNetworkUrl(source)) {
      return Image.network(
        source!.trim(),
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: gaplessPlayback,
        filterQuality: filterQuality,
        cacheWidth: _cachePx(context, width, decodeWidth ?? 480),
        cacheHeight: _cachePx(context, height, decodeHeight),
        errorBuilder: fallback,
      );
    }

    final resolvedBytes = bytes ?? Base64ImageCache.decode(source);
    if (resolvedBytes == null || resolvedBytes.isEmpty) {
      return fallback(context, StateError('Missing image bytes'), null);
    }

    return Image.memory(
      resolvedBytes,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      gaplessPlayback: gaplessPlayback,
      filterQuality: filterQuality,
      cacheWidth: _cachePx(context, width, decodeWidth ?? 480),
      cacheHeight: _cachePx(context, height, decodeHeight),
      errorBuilder: fallback,
    );
  }
}
