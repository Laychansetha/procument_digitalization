'use client';

import { useEffect, useState } from 'react';
import { formatImageSrc } from '@/lib/image-utils';

const darkInkCache = new Map<string, string>();
const inFlightConversions = new Map<string, Promise<string>>();

/**
 * Converts a transparent signature PNG (e.g., white ink from Mobile Field App
 * or light emerald ink from Web SignaturePad) into crisp dark ink (#0f172a)
 * and trims empty transparent whitespace around the strokes so the signature
 * fills the printed signature box clearly while preserving its original aspect ratio.
 *
 * Non-transparent (opaque background) images are left untouched.
 */
export function convertSignatureToDarkInk(rawSrc?: string | null): Promise<string> {
  const src = formatImageSrc(rawSrc);
  if (!src) return Promise.resolve('');

  const cached = darkInkCache.get(src);
  if (cached) return Promise.resolve(cached);

  const pending = inFlightConversions.get(src);
  if (pending) return pending;

  if (typeof window === 'undefined' || typeof document === 'undefined') {
    return Promise.resolve(src);
  }

  const promise = new Promise<string>((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';

    const finish = (result: string) => {
      darkInkCache.set(src, result);
      inFlightConversions.delete(src);
      resolve(result);
    };

    const timer = setTimeout(() => finish(src), 4000);

    img.onload = () => {
      clearTimeout(timer);
      try {
        const w = img.naturalWidth || img.width;
        const h = img.naturalHeight || img.height;
        if (!w || !h) {
          finish(src);
          return;
        }

        const canvas = document.createElement('canvas');
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext('2d');
        if (!ctx) {
          finish(src);
          return;
        }

        ctx.drawImage(img, 0, 0, w, h);
        const imageData = ctx.getImageData(0, 0, w, h);
        const data = imageData.data;

        // Safety check: only process transparent-background PNG signatures.
        const cornerOffsets = [
          0,
          (w - 1) * 4,
          (h - 1) * w * 4,
          ((h - 1) * w + (w - 1)) * 4,
        ];
        const hasTransparentBackground = cornerOffsets.some((idx) => data[idx + 3] <= 240);
        if (!hasTransparentBackground) {
          finish(src);
          return;
        }

        // Find tight bounding box of non-transparent signature ink pixels
        let minX = w;
        let minY = h;
        let maxX = -1;
        let maxY = -1;

        for (let y = 0; y < h; y++) {
          const rowOffset = y * w * 4;
          for (let x = 0; x < w; x++) {
            const alpha = data[rowOffset + x * 4 + 3];
            if (alpha > 12) {
              if (x < minX) minX = x;
              if (x > maxX) maxX = x;
              if (y < minY) minY = y;
              if (y > maxY) maxY = y;
            }
          }
        }

        // Recolor all ink strokes to crisp dark ink (#0f172a) preserving anti-aliased alpha
        ctx.globalCompositeOperation = 'source-in';
        ctx.fillStyle = '#0f172a';
        ctx.fillRect(0, 0, w, h);

        // If ink strokes were found, crop tightly around them with a small margin
        if (maxX >= minX && maxY >= minY) {
          const pad = Math.max(4, Math.round(Math.min(w, h) * 0.02));
          const cropX = Math.max(0, minX - pad);
          const cropY = Math.max(0, minY - pad);
          const cropW = Math.min(w - cropX, maxX - minX + 1 + pad * 2);
          const cropH = Math.min(h - cropY, maxY - minY + 1 + pad * 2);

          const trimmedCanvas = document.createElement('canvas');
          trimmedCanvas.width = cropW;
          trimmedCanvas.height = cropH;
          const trimmedCtx = trimmedCanvas.getContext('2d');
          if (trimmedCtx) {
            trimmedCtx.imageSmoothingEnabled = true;
            trimmedCtx.imageSmoothingQuality = 'high';
            trimmedCtx.drawImage(canvas, cropX, cropY, cropW, cropH, 0, 0, cropW, cropH);
            const trimmedDataUrl = trimmedCanvas.toDataURL('image/png');
            finish(trimmedDataUrl || src);
            return;
          }
        }

        const dataUrl = canvas.toDataURL('image/png');
        finish(dataUrl || src);
      } catch {
        // Fallback to original src (CSS brightness-0 still darkens it visually)
        finish(src);
      }
    };

    img.onerror = () => {
      clearTimeout(timer);
      finish(src);
    };

    img.src = src;
  });

  inFlightConversions.set(src, promise);
  return promise;
}

interface PrintableSignatureProps {
  src?: string | null;
  alt: string;
  className?: string;
}

export default function PrintableSignature({
  src,
  alt,
  className = 'max-h-[48px] max-w-[65%] h-full w-auto object-contain mx-auto',
}: PrintableSignatureProps) {
  const formattedSrc = formatImageSrc(src);
  const [resolvedSrc, setResolvedSrc] = useState<string>(() =>
    formattedSrc ? darkInkCache.get(formattedSrc) || '' : ''
  );

  useEffect(() => {
    if (!formattedSrc) return;

    const cached = darkInkCache.get(formattedSrc);
    if (cached) {
      if (resolvedSrc !== cached) {
        queueMicrotask(() => setResolvedSrc(cached));
      }
      return;
    }

    let cancelled = false;
    convertSignatureToDarkInk(formattedSrc).then((converted) => {
      if (!cancelled) {
        setResolvedSrc(converted);
      }
    });

    return () => {
      cancelled = true;
    };
  }, [formattedSrc, resolvedSrc]);

  if (!formattedSrc) return null;

  const isConvertedDataUrl = resolvedSrc.startsWith('data:image/png');
  const displaySrc = resolvedSrc || formattedSrc;

  return (
    <img
      src={displaySrc}
      alt={alt}
      loading="eager"
      decoding="sync"
      className={isConvertedDataUrl ? className : `${className} brightness-0`}
    />
  );
}
