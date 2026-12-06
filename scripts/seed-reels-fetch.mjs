// usage: node scripts/seed-reels-fetch.mjs <reel_sources.json> <destination dir>
// Downloads each stock clip in the manifest, cuts it to 9:16 at 720x1280 and at most 20 s
// (start_s and crop_x place the cut), writes <destination>/<reel key>.mp4 and deletes the original.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// The footage has no model releases: it only ever feeds the local stack.
const deployed = ['K_SERVICE', 'K_REVISION', 'KUBERNETES_SERVICE_HOST', 'CI', 'GITHUB_ACTIONS'].filter((v) => process.env[v]);
if ((process.env.SEED_TARGET ?? 'local') !== 'local' || deployed.length > 0) {
  console.error(`seed-reels-fetch: refusing to run for SEED_TARGET=${process.env.SEED_TARGET ?? 'local'} ${deployed.join(' ')} (local seed only, never shipped)`);
  process.exit(2);
}

const [manifestPath, dest] = process.argv.slice(2);
if (!manifestPath || !dest) {
  console.error('usage: seed-reels-fetch.mjs <reel_sources.json> <destination dir>');
  process.exit(2);
}
const { clips } = JSON.parse(readFileSync(manifestPath, 'utf8'));
mkdirSync(dest, { recursive: true });
const tmp = mkdtempSync(join(tmpdir(), 'seed-reels-'));
let built = 0;
try {
  for (const c of clips) {
    if (!c.download_url) continue;
    const out = join(dest, `${c.key}.mp4`);
    if (existsSync(out)) continue;
    const res = await fetch(c.download_url);
    if (!res.ok) throw new Error(`${c.key}: download ${res.status}`);
    const original = join(tmp, 'original.mp4');
    writeFileSync(original, Buffer.from(await res.arrayBuffer()));
    const cx = c.crop_x ?? 0.5;
    const vf = `scale=720:1280:force_original_aspect_ratio=increase,crop=720:1280:(iw-720)*${cx}:(ih-1280)*0.5,setsar=1,fps=30`;
    execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-ss', String(c.start_s ?? 0), '-i', original, '-t', String(Math.min(c.length_s ?? 20, 20)),
      '-vf', vf, '-an', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p', out]);
    rmSync(original);
    built++;
  }
} finally {
  rmSync(tmp, { recursive: true, force: true });
}
console.log(`seed-reels-fetch: cut ${built} clips into ${dest}`);
