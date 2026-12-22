export function buildComplaintReport(rows: Array<Record<string, unknown>>): {
  sampleSize: number;
  categories: Record<string, number>;
  completed: number;
  completionRate: number;
  averageResponseMinutes: number | null;
  limited: boolean;
} {
  const categories: Record<string, number> = {};
  let completed = 0;
  let responseTotal = 0;
  let responseCount = 0;
  for (const data of rows) {
    const category = typeof data.kategori === "string" && data.kategori.trim()
      ? data.kategori.trim().slice(0, 100) : "lainnya";
    categories[category] = (categories[category] || 0) + 1;
    if (data.status === "Selesai") completed++;
    const created = Date.parse(String(data.waktuMasuk || ""));
    const replied = Date.parse(String(data.firstReplyAt || ""));
    if (Number.isFinite(created) && Number.isFinite(replied) && replied >= created) {
      responseTotal += replied - created;
      responseCount++;
    }
  }
  return {
    sampleSize: rows.length,
    categories,
    completed,
    completionRate: rows.length ? completed / rows.length : 0,
    averageResponseMinutes: responseCount ? Math.round(responseTotal / responseCount / 60_000) : null,
    limited: rows.length === 500,
  };
}
