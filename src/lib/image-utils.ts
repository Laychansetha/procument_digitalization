/**
 * Utility functions to format image/PDF document URLs and Base64 strings safely.
 */
export function isPdfDocumentUrl(src?: string | null): boolean {
  if (!src || !src.trim()) return false;
  const trimmed = src.trim().toLowerCase();
  if (trimmed.startsWith('data:application/pdf')) return true;
  const cleanPath = trimmed.split('?')[0].split('#')[0];
  return cleanPath.endsWith('.pdf');
}

export function formatImageSrc(src?: string | null): string {
  if (!src || !src.trim()) return '';
  const trimmed = src.trim();

  // Standard web URLs, relative uploads path, or Image/PDF Data URIs
  if (
    trimmed.startsWith('data:image/') ||
    trimmed.startsWith('data:application/pdf') ||
    trimmed.startsWith('http://') ||
    trimmed.startsWith('https://') ||
    trimmed.startsWith('/')
  ) {
    // Exclude invalid local phone/PC cache filepaths that were saved by mistake
    if (
      trimmed.startsWith('/data/user/') ||
      trimmed.startsWith('/storage/emulated/') ||
      trimmed.startsWith('file://') ||
      trimmed.includes(':\\')
    ) {
      return '';
    }
    return trimmed;
  }

  // Exclude Windows or local file paths
  if (trimmed.includes(':\\') || trimmed.startsWith('C:') || trimmed.startsWith('D:')) {
    return '';
  }

  // Raw Base64 string from Flutter signature canvas
  return `data:image/png;base64,${trimmed}`;
}
