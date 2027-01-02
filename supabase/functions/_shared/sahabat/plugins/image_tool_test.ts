import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { GENERATE_IMAGE_TOOL, imageReplyText, parseImageCall } from "./image_tool.ts";

Deno.test("image parser rejects empty calls, other tools, and empty prompts", () => {
  assertEquals(parseImageCall([]), null);
  assertEquals(parseImageCall([{ name: "web_search", args: { prompt: "a long enough prompt" } }]), null);
  assertEquals(parseImageCall([{ name: "generate_image", args: { prompt: " ", summary: "x" } }]), null);
});

Deno.test("image parser accepts args and arguments formats with dimensions", () => {
  const args = parseImageCall([{ name: "generate_image", args: { prompt: "A detailed city skyline", summary: "Kota modern", aspect: "landscape" } }]);
  assertEquals(args?.width, 1600);
  assertEquals(args?.height, 900);
  assertStringIncludes(imageReplyText(args!), "Konsep visual:");

  const argumentsCall = parseImageCall([{ name: "generate_image", arguments: { prompt: "A detailed mountain scene", summary: "Pegunungan", aspect: "landscape" } }]);
  assertEquals(argumentsCall?.width, 1600);
  assertEquals(argumentsCall?.height, 900);
});

Deno.test("tool description separates visual commands from meta questions", () => {
  assertStringIncludes(GENERATE_IMAGE_TOOL.description, "kamu aja yang buatkan");
  assertStringIncludes(GENERATE_IMAGE_TOOL.description, "variasikan lebih mewah");
  assertStringIncludes(GENERATE_IMAGE_TOOL.description, "DILARANG");
  assertStringIncludes(GENERATE_IMAGE_TOOL.description, "manggil API Cloudflare kah?");
});
