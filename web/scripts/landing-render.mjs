// Renders stills of the landing's own 3D (the chosen body and the draped gown) on the machine's GPU: the landing engine's loaders,
// lighting and studio, a vite dev server for the modules and headless Chrome on Metal.
//   [MODEL=/path/in/public.glb] node scripts/landing-render.mjs <out dir> [name=width,height,theme,dress,turn,halfW,halfH,centre,cloth ...]
import { chromium } from "@playwright/test";
import { createServer } from "vite";
import { mkdir, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";

const web = fileURLToPath(new URL("../", import.meta.url));
const [, , out, ...jobs] = process.argv;
if (!out || jobs.length === 0) {
  console.error(
    "usage: node scripts/landing-render.mjs <out dir> name=width,height,theme,dress,turn,halfW,halfH,centre,cloth[,clear]",
  );
  process.exit(1);
}
await mkdir(out, { recursive: true });
const server = await createServer({
  configFile: false,
  root: path.join(web, "scripts/landing-render"),
  publicDir: path.join(web, "public"),
  resolve: { alias: { "@": path.join(web, "src") } },
  server: { port: 5719, strictPort: true, fs: { allow: [web] } },
  logLevel: "warn",
});
await server.listen();
const browser = await chromium.launch({
  channel: "chrome",
  args: ["--use-angle=metal", "--ignore-gpu-blocklist"],
});
try {
  const page = await browser.newPage();
  page.on(
    "console",
    (m) => m.type() === "error" && console.error("page:", m.text()),
  );
  page.on("pageerror", (e) => console.error("pageerror:", e.message));
  // MODEL=<path under public/, e.g. /landing/models/chosen-man.glb> draws that body instead of the chosen one
  await page.goto(
    `http://localhost:5719/${process.env.MODEL ? `?model=${encodeURIComponent(process.env.MODEL)}` : ""}`,
  );
  await page.evaluate(() => window.stillReady);
  const gpu = await page.evaluate(() => {
    const gl = document.createElement("canvas").getContext("webgl2");
    const i = gl?.getExtension("WEBGL_debug_renderer_info");
    return i ? gl.getParameter(i.UNMASKED_RENDERER_WEBGL) : "none";
  });
  if (/swiftshader|llvmpipe|software|none/i.test(gpu))
    throw new Error(`no real GPU (${gpu})`);
  console.info("gpu", gpu);
  for (const job of jobs) {
    const [name, spec] = job.split("=");
    const [w, h, theme, dress, turn, halfW, halfH, centre, cloth, clear] =
      spec.split(",");
    const options = {
      width: +w,
      height: +h,
      theme,
      dress: dress === "1",
      turn: +turn,
      halfW: +halfW,
      halfH: +halfH,
      centre: +centre,
      cloth: +cloth,
      clear: clear === "1",
    };
    const url = await page.evaluate((o) => window.renderStill(o), options);
    await writeFile(
      path.join(out, `${name}.png`),
      Buffer.from(url.split(",")[1], "base64"),
    );
    console.info("wrote", name);
  }
} finally {
  await browser.close();
  await server.close();
}
