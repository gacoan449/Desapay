export function formatRupiah(amount: number): string {
  const safe = Number.isFinite(amount) ? Math.round(amount) : 0;
  const formatted = Math.abs(safe)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, '.');
  return safe < 0 ? `-Rp ${formatted}` : `Rp ${formatted}`;
}

export function formatDateTime(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return new Intl.DateTimeFormat('id-ID', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date);
}

export function formatShortDate(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return new Intl.DateTimeFormat('id-ID', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  }).format(date);
}

/**
 * Normalizes Indonesian phone numbers consistently (fixes the auth_service.dart +812 bug).
 * e.g. "081234567890" -> "+6281234567890", "81234567890" -> "+6281234567890"
 */
export function normalizePhoneID(raw: string): string {
  const cleaned = raw.replace(/[\s\-()]/g, '');
  if (!cleaned) return '';
  if (cleaned.startsWith('+62')) return cleaned;
  if (cleaned.startsWith('62')) return `+${cleaned}`;
  if (cleaned.startsWith('0')) return `+62${cleaned.slice(1)}`;
  if (cleaned.startsWith('8')) return `+62${cleaned}`;
  return cleaned;
}

/**
 * Neutralizes spreadsheet formula injection and uses standard CRLF line endings.
 */
function escapeCsvCell(value: unknown): string {
  const raw = String(value ?? '');
  const safe = /^[=+\-@\t\r]/.test(raw) ? `'${raw}` : raw;
  return `"${safe.replace(/"/g, '""')}"`;
}

export function buildSafeCsv(headers: string[], rows: unknown[][]): string {
  const headerLine = headers.map(escapeCsvCell).join(',');
  const bodyLines = rows.map((row) => row.map(escapeCsvCell).join(','));
  return [headerLine, ...bodyLines].join('\r\n');
}

export function downloadCsvFile(filename: string, csvContent: string): void {
  const blob = new Blob([`\uFEFF${csvContent}`], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.setAttribute('download', filename);
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);
}

export function roleLabel(role: string): string {
  switch (role) {
    case 'super_admin':
      return 'Super Admin';
    case 'finance':
      return 'Finance';
    case 'cs':
      return 'Customer Service';
    case 'marketing':
      return 'Marketing';
    case 'ops':
      return 'Operasional';
    case 'courier':
      return 'Kurir';
    default:
      return 'Pengguna';
  }
}

export function orderStatusLabel(status: string): string {
  switch (status) {
    case 'MENUNGGU':
      return 'Menunggu Konfirmasi';
    case 'DIPROSES':
      return 'Diproses';
    case 'ASSIGNED':
      return 'Ditugaskan ke Kurir';
    case 'ACCEPTED':
      return 'Diterima Kurir';
    case 'PICKED_UP':
      return 'Diambil dari Toko';
    case 'ON_DELIVERY':
      return 'Dalam Pengantaran';
    case 'DELIVERED':
      return 'Selesai Diantar';
    case 'DIBATALKAN':
      return 'Dibatalkan';
    default:
      return status;
  }
}
