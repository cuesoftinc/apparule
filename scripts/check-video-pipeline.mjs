#!/usr/bin/env node
// usage: check-video-pipeline.mjs <account id>  (a designer on the local stack)
// The clips are flat green: the local gate's fake classifier reads that as fashion.
// Posts a real clip as a Reel and as a story, waits for the HLS ladder, plays the
// playlist and a segment, checks the 20 s cap, an image sent to a Reel ticket and
// the two cover tickets, then a clip with sound that is trimmed and given a chosen
// cover frame and a cover picture, and deletes everything it made. Exits 3 on a
// failed check.
import { createHmac, randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const account = process.argv[2];
if (!account) {
  console.error("usage: check-video-pipeline.mjs <designer account id>");
  process.exit(1);
}
const env = Object.fromEntries(
  readFileSync(new URL("../.env", import.meta.url), "utf8")
    .split("\n")
    .filter((l) => /^[A-Z_]+=/.test(l))
    .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1)]),
);
const API = process.env.API_URL ?? "http://localhost:8080";
const UPLOADS = process.env.UPLOADS_BASE ?? "http://localhost:8082";

const b64 = (o) => Buffer.from(typeof o === "string" ? o : JSON.stringify(o)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = b64({ alg: "HS256", typ: "JWT" });
const body = b64({ sub: account, jti: randomUUID(), iat: now, exp: now + 900, email: "", session_epoch: 0 });
const token = `${head}.${body}.${createHmac("sha256", env.JWT_SECRET).update(`${head}.${body}`).digest("base64url")}`;

const dir = mkdtempSync(join(tmpdir(), "apparule-video-check-"));
let failures = 0;
const checks = [];
const check = (name, ok, detail = "") => {
  checks.push(name);
  if (!ok) failures++;
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${detail ? ` (${detail})` : ""}`);
};

const call = async (method, path, json) => {
  const res = await fetch(`${API}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token}`, ...(json ? { "Content-Type": "application/json" } : {}) },
    body: json ? JSON.stringify(json) : undefined,
  });
  const text = await res.text();
  let data = null;
  try {
    data = JSON.parse(text);
  } catch {}
  return { status: res.status, data, text };
};

const clip = (name, seconds, size = "540x960") => {
  const file = join(dir, name);
  execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", `color=c=0x2e9e4f:size=${size}:rate=24:duration=${seconds}`, "-c:v", "libx264", "-pix_fmt", "yuv420p", file]);
  return file;
};
// Dark green for the first 4 s, bright green for the next 4, with a tone for sound.
const twoPart = (name) => {
  const file = join(dir, name);
  execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=c=0x2e9e4f:size=540x960:rate=24:duration=4", "-f", "lavfi", "-i", "color=c=0x20e060:size=540x960:rate=24:duration=4", "-f", "lavfi", "-i", "sine=frequency=440:duration=8", "-filter_complex", "[0][1]concat=n=2:v=1:a=0[v]", "-map", "[v]", "-map", "2:a", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", file]);
  return file;
};
const coverPicture = () => {
  const file = join(dir, "cover.jpg");
  execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=c=0x0a6020:size=600x800:rate=1:duration=1", "-frames:v", "1", file]);
  return file;
};
// The average colour of a JPEG, as [r, g, b].
const colourOf = (bytes) => {
  const file = join(dir, `probe-${randomUUID()}.jpg`);
  writeFileSync(file, bytes);
  const raw = execFileSync("ffmpeg", ["-v", "error", "-i", file, "-vf", "scale=1:1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]);
  return [...raw];
};
const still = () => {
  const file = join(dir, "still.jpg");
  execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=c=0x2e9e4f:size=600x800:rate=1:duration=1", "-frames:v", "1", file]);
  return file;
};

const upload = async (kind, file, type, { fields = {}, cover } = {}) => {
  const ticket = await call("POST", "/api/v1/media/tickets", { kind, count: 1 });
  if (ticket.status !== 201) return { ticket };
  const { upload: target, id } = ticket.data;
  const form = new FormData();
  for (const [name, value] of Object.entries(fields)) form.append(name, String(value));
  if (cover) form.append("cover", new Blob([readFileSync(cover)], { type: "image/jpeg" }), "cover.jpg");
  form.append(target.fields?.[0] ?? "images", new Blob([readFileSync(file)], { type }), file.split("/").pop());
  const url = target.url.startsWith("http") ? target.url : `${UPLOADS}/uploads`;
  const sent = await fetch(url, { method: "POST", headers: { "Upload-Ticket": target.ticket }, body: form });
  return { ticket, id, sent, sentBody: await sent.text() };
};

const batch = async (id) => {
  for (let i = 0; i < 90; i++) {
    const r = await call("GET", `/api/v1/media/batches/${id}`);
    if (r.data?.status === "ready" || r.data?.status === "refused") return r.data;
    await new Promise((ok) => setTimeout(ok, 1000));
  }
  return null;
};

const made = [];
try {
  // A Reel: clip, ticket, gate, post, ladder.
  const reelClip = clip("reel.mp4", 6, "1080x1920");
  const up = await upload("reel", reelClip, "video/mp4");
  check("reel clip accepted by uploads", up.sent?.ok, `${up.sent?.status} ${up.sentBody ?? ""}`.slice(0, 120));
  const ready = up.id ? await batch(up.id) : null;
  check("reel batch ready", ready?.status === "ready", ready?.status);
  if (ready?.status === "ready") {
    const post = await call("POST", "/api/v1/posts", { kind: "reel", caption: "pipeline check", media: [{ media_id: ready.items[0].id, alt_text: "pipeline check" }] });
    check("reel post created", post.status === 201 || post.status === 202, `${post.status} ${post.text.slice(0, 120)}`);
    const id = post.data?.id;
    if (id) {
      made.push(`/api/v1/posts/${id}`);
      let reel = null;
      for (let i = 0; i < 120; i++) {
        reel = (await call("GET", `/api/v1/posts/${id}`)).data;
        if (reel?.playback?.state && reel.playback.state !== "processing") break;
        await new Promise((ok) => setTimeout(ok, 1000));
      }
      check("reel playback ready", reel?.playback?.state === "ready", JSON.stringify(reel?.playback));
      const prefix = reel?.playback?.manifest_url;
      const master = prefix ?? null;
      check("reel carries a signed manifest url", Boolean(prefix), String(prefix).slice(0, 80));
      if (master) {
        const playlist = await fetch(master);
        const text = await playlist.text();
        const variants = (text.match(/#EXT-X-STREAM-INF/g) ?? []).length;
        check("master playlist serves three rungs", playlist.ok && variants === 3, `${playlist.status} ${variants} rungs`);
        const top = text.split("\n").find((l) => l.endsWith(".m3u8"));
        const rung = top ? await fetch(new URL(top, master)) : null;
        const rungText = rung ? await rung.text() : "";
        const seg = rungText.split("\n").find((l) => l.endsWith(".ts"));
        const segment = seg ? await fetch(new URL(seg, rung.url)) : null;
        check("a segment plays", Boolean(segment?.ok), segment ? String(segment.status) : "no segment");
        check("top rung is 720 short edge", /RESOLUTION=720x1280/.test(text), (text.match(/RESOLUTION=\S+/g) ?? []).join(" "));
      }
    }
  }

  // A story clip.
  const story = await upload("story", clip("story.mp4", 4), "video/mp4");
  check("story clip accepted by uploads", story.sent?.ok, `${story.sent?.status} ${story.sentBody ?? ""}`.slice(0, 120));
  const storyReady = story.id ? await batch(story.id) : null;
  if (storyReady?.status === "ready") {
    const created = await call("POST", "/api/v1/stories", { media_id: storyReady.items[0].id, audience: "followers" });
    check("story posted", created.status === 201, `${created.status} ${created.text.slice(0, 120)}`);
    if (created.data?.id) {
      made.push(`/api/v1/stories/${created.data.id}`);
      const url = created.data.media_url ?? created.data.media?.url;
      const media = url ? await fetch(url) : null;
      check("story video plays", Boolean(media?.ok) && (media?.headers.get("content-type") ?? "").includes("video"), media ? `${media.status} ${media.headers.get("content-type")}` : "no url");
    }
  } else check("story batch ready", false, storyReady?.status);

  // Sound kept, the part kept, and the cover chosen: a clip with sound, dark then bright.
  const posterOf = async (reel) => {
    const poster = reel?.playback?.poster_url;
    return poster ? colourOf(Buffer.from(await (await fetch(poster)).arrayBuffer())) : null;
  };
  const postReel = async (label, file, options) => {
    const sent = await upload("reel", file, "video/mp4", options);
    check(`${label}: clip accepted by uploads`, sent.sent?.ok, `${sent.sent?.status} ${sent.sentBody?.slice(0, 100) ?? ""}`);
    const done = sent.id ? await batch(sent.id) : null;
    if (done?.status !== "ready") return check(`${label}: batch ready`, false, done?.status) && null;
    const post = await call("POST", "/api/v1/posts", { kind: "reel", caption: label, media: [{ media_id: done.items[0].id, alt_text: label }] });
    const id = post.data?.id;
    check(`${label}: post created`, Boolean(id), `${post.status} ${post.text.slice(0, 100)}`);
    if (!id) return null;
    made.push(`/api/v1/posts/${id}`);
    let reel = null;
    for (let i = 0; i < 120; i++) {
      reel = (await call("GET", `/api/v1/posts/${id}`)).data;
      if (reel?.playback?.state && reel.playback.state !== "processing") break;
      await new Promise((ok) => setTimeout(ok, 1000));
    }
    check(`${label}: playback ready`, reel?.playback?.state === "ready", reel?.playback?.state);
    return reel;
  };
  const whole = twoPart("two-part.mp4");
  const dflt = await postReel("untrimmed", whole, {});
  if (dflt?.playback?.manifest_url) {
    const master = await (await fetch(dflt.playback.manifest_url)).text();
    check("original sound is in the ladder", /mp4a/.test(master), (master.match(/CODECS="[^"]+"/g) ?? [])[0]);
    check("an 8 s clip with no trim keeps its length", Math.abs(dflt.duration_ms - 8000) < 400, String(dflt.duration_ms));
  }
  // 2 s to 7 s kept: 2 s dark, then 3 s bright; the chosen cover is 3.5 s in, which is bright.
  const trimmed = await postReel("trimmed with a cover frame", whole, { fields: { trim_start: 2, trim_end: 7, cover_at: 3.5 } });
  if (trimmed) {
    check("the kept part is 5 s", Math.abs(trimmed.duration_ms - 5000) < 400, String(trimmed.duration_ms));
    const [r, g, b] = (await posterOf(trimmed)) ?? [0, 0, 0];
    check("the cover is the chosen frame (bright green)", g > 190, `rgb ${r} ${g} ${b}`);
  }
  const defaultCover = dflt ? ((await posterOf(dflt)) ?? [0, 0, 0]) : [0, 0, 0];
  check("without a choice the cover is the first second (dark green)", defaultCover[1] > 130 && defaultCover[1] < 190, `rgb ${defaultCover.join(" ")}`);
  const withPicture = await postReel("a cover picture of their own", whole, { cover: coverPicture() });
  if (withPicture) {
    const [r, g, b] = (await posterOf(withPicture)) ?? [0, 0, 0];
    check("the cover is the picture they sent (deep green)", g > 70 && g < 120 && r < 40, `rgb ${r} ${g} ${b}`);
  }
  const badTrim = await upload("reel", whole, "video/mp4", { fields: { trim_start: 5, trim_end: 5.2 } });
  check("a trim shorter than half a second is refused", badTrim.sent?.status === 422 && badTrim.sentBody.includes("invalid_clip_edit"), `${badTrim.sent?.status} ${badTrim.sentBody?.slice(0, 80)}`);
  const longSource = clip("long-source.mp4", 24);
  const keptLong = await upload("reel", longSource, "video/mp4", { fields: { trim_start: 0, trim_end: 24 } });
  check("a kept part over 20 s is refused as video_too_long", keptLong.sent?.status === 422 && keptLong.sentBody.includes("video_too_long"), `${keptLong.sent?.status} ${keptLong.sentBody?.slice(0, 80)}`);
  const keptShort = await upload("reel", longSource, "video/mp4", { fields: { trim_start: 4, trim_end: 14 } });
  check("10 s kept from a 24 s source is accepted", keptShort.sent?.ok, `${keptShort.sent?.status} ${keptShort.sentBody?.slice(0, 80)}`);

  // Rules.
  const long = await upload("reel", clip("long.mp4", 24), "video/mp4");
  check("a 24 s clip is refused as video_too_long", long.sent?.status === 422 && long.sentBody.includes("video_too_long"), `${long.sent?.status} ${long.sentBody?.slice(0, 100)}`);
  const picture = await upload("reel", still(), "image/jpeg");
  check("a photo on a Reel ticket is a 415", picture.sent?.status === 415, String(picture.sent?.status));
  for (const kind of ["event_cover", "live_cover"]) {
    const cover = await upload(kind, still(), "image/jpeg");
    check(`${kind} ticket and photo accepted`, cover.ticket?.status === 201 && cover.sent?.ok, `${cover.ticket?.status} ${cover.sent?.status} ${cover.sentBody?.slice(0, 80) ?? ""}`);
    const done = cover.id ? await batch(cover.id) : null;
    check(`${kind} batch is ready for the event or stream to use`, done?.status === "ready" && done.items?.length === 1, done?.status);
  }

  // An ad creative: one photo and one clip each become a ready batch.
  for (const [what, file, type] of [["photo", still(), "image/jpeg"], ["clip", clip("ad.mp4", 5), "video/mp4"]]) {
    const ad = await upload("ad_creative", file, type);
    check(`ad creative ${what} accepted by uploads`, ad.sent?.ok, `${ad.sent?.status} ${ad.sentBody?.slice(0, 100) ?? ""}`);
    const done = ad.id ? await batch(ad.id) : null;
    check(`ad creative ${what} batch ready`, done?.status === "ready", done?.status);
  }
} finally {
  for (const path of made.reverse()) {
    const r = await call("DELETE", path);
    console.log(`cleanup DELETE ${path} -> ${r.status}`);
  }
  rmSync(dir, { recursive: true, force: true });
}
console.log(`${checks.length} checks, ${failures} failed`);
if (checks.length === 0) process.exit(1);
process.exit(failures ? 3 : 0);
