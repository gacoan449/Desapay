import { buildComplaintReport } from "./core.ts";

Deno.test("complaint report preserves category counts, completed count and response average", () => {
  const report = buildComplaintReport([
    { kategori: "Pulsa", status: "Selesai", waktuMasuk: "2026-12-22T00:00:00.000Z", firstReplyAt: "2026-12-22T00:30:00.000Z" },
    { kategori: "Pulsa", status: "Diproses", waktuMasuk: "2026-12-22T01:00:00.000Z", firstReplyAt: "2026-12-22T01:10:00.000Z" },
    { kategori: "", status: "Ditolak", waktuMasuk: "bad", firstReplyAt: "bad" },
  ]);
  if (report.sampleSize !== 3 || report.categories.Pulsa !== 2 ||
      report.categories.lainnya !== 1 || report.completed !== 1 ||
      report.completionRate !== 1 / 3 || report.averageResponseMinutes !== 20 ||
      report.limited) throw new Error("complaint report values mismatch");
});

Deno.test("complaint report marks exactly the 500-row window as limited", () => {
  const rows = Array.from({ length: 500 }, () => ({ status: "Pending" }));
  const report = buildComplaintReport(rows);
  if (report.sampleSize !== 500 || !report.limited || report.averageResponseMinutes !== null) {
    throw new Error("complaint report limit marker mismatch");
  }
});
