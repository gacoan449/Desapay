export function normalizeLegacyWalletStatus(value: unknown): "active" | "suspended" | "pending" | "closed" {
  if (value === null || value === undefined || value === "") return "active";
  const status = String(value).trim().toLowerCase();
  if (["aktif", "active"].includes(status)) return "active";
  if (["suspended", "nonaktif", "non-aktif", "ditangguhkan", "blocked", "banned"].includes(status)) return "suspended";
  if (["closed", "ditutup"].includes(status)) return "closed";
  if (["pending", "menunggu"].includes(status)) return "pending";
  return "pending";
}
