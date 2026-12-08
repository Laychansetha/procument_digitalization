/**
 * Excel-safe CSV utilities for financial and operational exports.
 *
 * Wrapping long numeric identifiers (such as 16-digit Wing Bank accounts,
 * leading-zero ACLEDA accounts, and Cambodian phone numbers) as `="..."`
 * prevents Microsoft Excel from converting them to 15-digit floating-point
 * numbers (which rounds the 16th digit to 0, strips leading zeros, or displays
 * scientific notation / `.00` decimals).
 */

export function formatExcelTextCell(value: unknown, fallback = 'N/A'): string {
  const clean = String(value ?? '').trim();
  if (!clean || clean === 'N/A' || clean === '—' || clean === '-') {
    return fallback;
  }
  return `="${clean.replace(/"/g, '""')}"`;
}

export function escapeCsvCell(value: unknown): string {
  const str = String(value ?? '');
  return `"${str.replace(/"/g, '""')}"`;
}

export function buildCsvString(rows: unknown[][]): string {
  return rows.map((row) => row.map((cell) => escapeCsvCell(cell)).join(',')).join('\r\n');
}

export function downloadCsvFile(rows: unknown[][], filename: string): void {
  const csvBody = buildCsvString(rows);
  const blob = new Blob(['\uFEFF' + csvBody], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.setAttribute('href', url);
  link.setAttribute('download', filename);
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
