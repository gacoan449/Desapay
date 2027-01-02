export type ImageRequest = {
  prompt: string;
  summary: string;
  width: number;
  height: number;
};

export const GENERATE_IMAGE_TOOL = {
  name: "generate_image",
  description: "Panggil tool ini HANYA ketika pengguna secara eksplisit meminta membuat, menggambar, mengubah, mengedit, atau memvariasikan visual baru. Termasuk permintaan lanjutan seperti \"kamu aja yang buatkan\", \"variasikan lebih mewah\", atau \"ubah jadi lebih gelap\" jika konteksnya adalah visual yang sedang dibuat. DILARANG memanggil tool ini untuk pertanyaan meta atau teknis seperti \"pakai apa?\", \"manggil API Cloudflare kah?\", \"gimana cara kerjanya?\", atau \"kamu bisa gambar?\"; jawab pertanyaan tersebut dengan teks biasa.",
  parameters: {
    type: "OBJECT",
    properties: {
      prompt: { type: "STRING", description: "Prompt visual yang jelas, minimal 8 karakter, maksimal 900 karakter." },
      summary: { type: "STRING", description: "Ringkasan konsep visual dalam bahasa pengguna, maksimal 300 karakter." },
      aspect: { type: "STRING", enum: ["square", "landscape", "portrait"], description: "Rasio visual." },
    },
    required: ["prompt", "summary"],
  },
};

export const IMAGE_TOOL_RULES = [
  "Gunakan generate_image hanya untuk permintaan eksplisit membuat atau mengubah visual baru.",
  "Permintaan revisi seperti 'variasikan lebih mewah' dan 'ubah jadi lebih gelap' boleh memanggil tool bila merujuk pada visual yang sedang dibuat.",
  "Pertanyaan meta/teknis tentang kemampuan, API, atau cara kerja harus dijawab dengan teks tanpa memanggil tool.",
  "Jangan mengklaim gambar berhasil dibuat sebelum render Cloudflare Workers AI berhasil.",
].join(" ");

export function parseImageCall(calls: unknown): ImageRequest | null {
  if (!Array.isArray(calls)) return null;
  for (const item of calls) {
    if (!item || typeof item !== "object") continue;
    const call = item as Record<string, unknown>;
    if (call.name !== "generate_image") continue;
    const raw = call.args && typeof call.args === "object"
      ? call.args as Record<string, unknown>
      : call.arguments && typeof call.arguments === "object"
      ? call.arguments as Record<string, unknown>
      : null;
    if (!raw) return null;
    const prompt = typeof raw.prompt === "string" ? raw.prompt.trim().slice(0, 900) : "";
    const summary = typeof raw.summary === "string" ? raw.summary.trim().slice(0, 300) : "";
    if (prompt.length < 8 || !summary) return null;
    const aspect = raw.aspect === "landscape" || raw.aspect === "portrait" ? raw.aspect : "square";
    const [width, height] = aspect === "landscape" ? [1600, 900]
      : aspect === "portrait" ? [900, 1600] : [1024, 1024];
    return { prompt, summary, width, height };
  }
  return null;
}

export function imageReplyText(request: ImageRequest): string {
  return "Ini gambar yang kamu minta.\n\nKonsep visual: " + request.summary;
}
