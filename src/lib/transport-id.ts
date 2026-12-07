/**
 * Helper utilities for generating, validating, and formatting Transport IDs.
 * Format requirement: Combine truck plate number and dispatch date in DDMMYY format.
 * Example:
 * Truck plate: 3A-8899
 * Dispatch date: 26 October 2026
 * Transport ID: 3A-8899_261026
 */

export const MAX_PLATE_LENGTH = 10;

export function normalizePlateNumber(plateNumber: string): string {
  const trimmed = (plateNumber || '').trim().toUpperCase();
  // Normalize spaces around hyphens ("3A - 2727" -> "3A-2727")
  const hyphenCleaned = trimmed.replace(/\s*-\s*/g, '-');
  // Convert single space between prefix and number ("3A 2727" -> "3A-2727")
  const singleSpaceMatch = hyphenCleaned.match(/^([A-Z0-9]{1,4})\s+([0-9]{3,5})$/);
  if (singleSpaceMatch) {
    return `${singleSpaceMatch[1]}-${singleSpaceMatch[2]}`;
  }
  return hyphenCleaned;
}

export function validatePlateNumber(plateNumber: string): {
  valid: boolean;
  normalized: string;
  error?: string;
} {
  const normalized = normalizePlateNumber(plateNumber);
  if (!normalized) {
    return { valid: false, normalized, error: 'Truck plate number is required.' };
  }
  if (normalized.length > MAX_PLATE_LENGTH) {
    return {
      valid: false,
      normalized,
      error: `Truck plate number is too long (max ${MAX_PLATE_LENGTH} characters). Enter plate number only, e.g. 3A-2727 (do not include village or province name).`,
    };
  }
  if (!/^(?:[A-Z0-9]{1,5}-[A-Z0-9]{1,5}|[A-Z0-9]{3,10})$/.test(normalized)) {
    return {
      valid: false,
      normalized,
      error: 'Invalid truck plate format. Enter plate number only, e.g. 3A-2727 or 2AB-1234 (no spaces, extra hyphens, or village/province names).',
    };
  }
  return { valid: true, normalized };
}

export function generateTransportId(
  plateNumber: string,
  dispatchDate: Date | string = new Date()
): string {
  const d = typeof dispatchDate === 'string' ? new Date(dispatchDate) : dispatchDate;
  const validDate = isNaN(d.getTime()) ? new Date() : d;

  const day = String(validDate.getDate()).padStart(2, '0');
  const month = String(validDate.getMonth() + 1).padStart(2, '0');
  const year = String(validDate.getFullYear()).slice(-2);

  const cleanPlate = normalizePlateNumber(plateNumber).replace(/\s+/g, '-');

  return `${cleanPlate}_${day}${month}${year}`;
}

/**
 * Computes the expected base Transport ID (`PLATE_DDMMYY`) when a TransportRecord is edited,
 * preserving the original `DDMMYY` dispatch date suffix from `existingId` when present.
 * Returns `needsRename: false` if `existingId` already matches `newPlateNumber`.
 */
export function getRegeneratedTransportBaseId(
  existingId: string,
  newPlateNumber: string,
  fallbackDate: Date | string = new Date()
): { baseId: string; needsRename: boolean } {
  const cleanPlate = normalizePlateNumber(newPlateNumber).replace(/\s+/g, '-');
  const dateSuffixMatch = (existingId || '').match(/_(\d{6})(?:_\d+)?$/);
  const baseId = dateSuffixMatch
    ? `${cleanPlate}_${dateSuffixMatch[1]}`
    : generateTransportId(cleanPlate, fallbackDate);

  const escapedBase = baseId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const alreadyMatches = new RegExp(`^${escapedBase}(?:_\\d+)?$`).test(existingId || '');
  return { baseId, needsRename: !alreadyMatches };
}

export function formatTransportId(
  t: {
    id?: string;
    plateNumber?: string;
    createdAt?: string | Date;
    date?: string | Date;
  } | null | undefined
): string {
  if (!t) return '';

  // 1. If t.id is already formatted as PLATE_DDMMYY or contains underscore
  if (t.id && t.id.includes('_') && !t.id.startsWith('offline_')) {
    return t.id;
  }

  // 2. Generate from truck plate number and dispatch date in DDMMYY format
  if (t.plateNumber) {
    const rawDate = t.createdAt || t.date;
    return generateTransportId(t.plateNumber, rawDate || new Date());
  }

  // 3. Fallback for legacy records without plate number
  if (t.id) {
    return `TR-2026-${t.id.slice(-6).toUpperCase()}`;
  }

  return 'TR-UNKNOWN';
}
