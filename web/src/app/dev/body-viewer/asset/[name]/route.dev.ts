import { readFile } from "node:fs/promises";
import path from "node:path";

// Dev-only asset route for the body viewer sample (web/dev-assets, kept out
// of public/ so the production image never carries it).
const TYPES: Record<string, string> = {
  ".glb": "model/gltf-binary",
  ".hdr": "image/vnd.radiance",
};

export async function GET(
  _request: Request,
  { params }: { params: Promise<{ name: string }> },
) {
  const { name } = await params;
  const ext = path.extname(name);
  if (!/^[a-z0-9_-]+\.[a-z]+$/.test(name) || !TYPES[ext]) {
    return new Response("Not found", { status: 404 });
  }
  try {
    const data = await readFile(path.join(process.cwd(), "dev-assets", name));
    return new Response(new Uint8Array(data), {
      headers: { "content-type": TYPES[ext], "cache-control": "no-store" },
    });
  } catch {
    return new Response("Not found", { status: 404 });
  }
}
