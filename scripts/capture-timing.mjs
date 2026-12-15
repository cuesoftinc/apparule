#!/usr/bin/env node
// Times capture on the sandbox: from the upload's 202 to a terminal session status (pending_save or failed_qc), the
// figure of the 15 s p95 SLO (docs/system-design.md §9.1). Procedure: docs/deploy-runbook.md §10.3 (issue 456).
// It creates real capture sessions for the account the token belongs to, so use a test account on the sandbox.
//
//   node scripts/capture-timing.mjs --api https://<sandbox api> --uploads https://<sandbox uploads> \
//     --token "$TOKEN" --count 20 --label warm [--front front.jpg --side side.jpg] [--pause-ms 2000]
//
// One line per capture, then n, p50, p95 and max for the run. Run it once after 20 minutes of no traffic (label cold,
// count 1) and again straight after (label warm, count 20); the label only names the run in the output.
import { readFile } from "node:fs/promises";
import { parseArgs } from "node:util";

const { values: a } = parseArgs({
  options: {
    api: { type: "string" },
    uploads: { type: "string" },
    token: { type: "string" },
    count: { type: "string", default: "1" },
    label: { type: "string", default: "run" },
    front: { type: "string", default: "api/segmentation/tests/fixtures/qc/front-600x960-luma128.jpg" },
    side: { type: "string", default: "api/segmentation/tests/fixtures/qc/side-600x960-luma128.jpg" },
    "pause-ms": { type: "string", default: "2000" },
    "timeout-s": { type: "string", default: "180" },
  },
});
for (const k of ["api", "uploads", "token"]) {
  if (!a[k]) {
    console.error(`capture-timing: --${k} is required`);
    process.exit(2);
  }
}
// An allowlist: staging's own hosts only (staging-*.apparule.com and the sandbox project's run.app hosts, project number 805800737799).
for (const host of [a.api, a.uploads]) {
  if (!/^https:\/\/(staging-[a-z]+\.apparule\.com|apparule-api-[a-z-]+-805800737799\.us-central1\.run\.app)\/?$/.test(host)) {
    console.error(`capture-timing: this script is for staging only; ${host} is not a staging host`);
    process.exit(2);
  }
}

const api = a.api.replace(/\/$/, "");
const uploads = a.uploads.replace(/\/$/, "");
const headers = { authorization: `Bearer ${a.token}` };
const front = await readFile(a.front);
const side = await readFile(a.side);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function one(i) {
  let sessionId;
  try {
    return await capture(i, (id) => (sessionId = id));
  } finally {
    // Test records go the same run: the capture is deleted whether it ended or timed out.
    if (sessionId) await fetch(`${api}/api/v1/sessions/${sessionId}`, { method: "DELETE", headers }).catch(() => {});
  }
}

async function capture(i, remember) {
  const begun = Date.now();
  const started = await fetch(`${api}/api/v1/me/sessions`, {
    method: "POST",
    headers: { ...headers, "content-type": "application/json", "idempotency-key": `timing-${Date.now()}-${i}` },
    body: JSON.stringify({ method: "capture", input_height_cm: 170 }),
  });
  if (started.status !== 201) return { i, error: `session ${started.status} ${(await started.text()).slice(0, 120)}` };
  const session = await started.json();
  remember(session.id);
  const form = new FormData();
  form.set("image_front", new Blob([front], { type: "image/jpeg" }), "front.jpg");
  form.set("image_side", new Blob([side], { type: "image/jpeg" }), "side.jpg");
  const target = /^https?:\/\//.test(session.upload.url ?? "") ? session.upload.url : `${uploads}${session.upload.url ?? "/api/v1/uploads"}`;
  const sent = await fetch(target, {
    method: "POST",
    headers: { "upload-ticket": session.upload.ticket },
    body: form,
  });
  const accepted = Date.now();
  const uploadMs = accepted - begun; // session start, both photos sent and the gate's decision: the wait before the 202
  if (sent.status !== 202) return { i, error: `upload ${sent.status} ${(await sent.text()).slice(0, 120)}` };
  const limit = accepted + Number(a["timeout-s"]) * 1000;
  while (Date.now() < limit) {
    await sleep(500);
    const got = await fetch(`${api}/api/v1/sessions/${session.id}`, { headers });
    if (got.status !== 200) continue;
    const s = await got.json();
    if (s.status !== "processing" && s.status !== "awaiting_upload") {
      return { i, status: s.status, qc: s.qc?.code, ms: Date.now() - accepted, uploadMs, totalMs: Date.now() - begun };
    }
  }
  return { i, error: "no result before the timeout" };
}

const results = [];
for (let i = 1; i <= Number(a.count); i++) {
  const r = await one(i);
  results.push(r);
  console.log(`${a.label} ${i}: ${r.error ?? `${r.status}${r.qc ? ` (${r.qc})` : ""} ${r.ms} ms (before the 202: ${r.uploadMs} ms, whole capture ${r.totalMs} ms)`}`);
  if (i < Number(a.count)) await sleep(Number(a["pause-ms"]));
}
const times = results.filter((r) => r.ms !== undefined).map((r) => r.ms).sort((x, y) => x - y);
// p95 by the nearest-rank rule; with fewer than 20 samples it is the maximum, and the line says so.
const rank = (p) => times[Math.min(times.length - 1, Math.ceil(p * times.length) - 1)];
if (times.length === 0) {
  console.log(`${a.label}: n=0, ${results.length} failed`);
  process.exit(3);
}
console.log(
  `${a.label}: n=${times.length} failed=${results.length - times.length} p50=${rank(0.5)} ms p95=${rank(0.95)} ms max=${times[times.length - 1]} ms${times.length < 20 ? " (p95 over fewer than 20 samples is the maximum)" : ""}`,
);
