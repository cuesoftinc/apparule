// k6 load test of capture, feed and pay against the sandbox (issue 457). Procedure and where the numbers go: docs/deploy-runbook.md §10.4.
//
// Each virtual user is one signed-in customer and loops over three journeys:
//   feed     GET /feed (for_you), then up to FEED_PAGES more pages by cursor
//   capture  POST /me/sessions, POST the two photos to the upload gateway with the ticket, poll the session to a result
//   pay      POST /posts/{POST_ID}/requests, the designer quotes it, the customer POST /requests/{id}/pay (the checkout is
//            never opened, so no provider is charged: the payment leg is stubbed at the hosted checkout)
//
// It never signs in and never mints a session. TOKENS_FILE is a JSON array of bearer tokens of test accounts you made
// on the sandbox (at least VUS of them; a token is reused when there are fewer); DESIGNER_TOKEN is the token of the
// designer who owns POST_ID. Run it by hand, from a machine you control, against the sandbox only:
//
//   k6 run -e API=https://<sandbox api> -e UPLOADS=https://<sandbox uploads> -e TOKENS_FILE=tokens.json \
//     -e DESIGNER_TOKEN=... -e POST_ID=... -e VUS=10 -e DURATION=5m scripts/loadtest-sandbox.js
//
// JOURNEYS (default feed,capture,pay) picks the legs; FRONT and SIDE are the photographs (default: the synthetic
// golden set, which exercises the upload and the consumers but may end in failed_qc on the real model; point them at
// photographs of a consenting test subject to measure a full pending_save).
import http from "k6/http";
import { check, fail, group, sleep } from "k6";
import { Counter, Trend } from "k6/metrics";

const API = (__ENV.API || "").replace(/\/$/, "");
const UPLOADS = (__ENV.UPLOADS || "").replace(/\/$/, "");
const VUS = Number(__ENV.VUS || 10);
const DURATION = __ENV.DURATION || "5m";
const JOURNEYS = (__ENV.JOURNEYS || "feed,capture,pay").split(",");
const FEED_PAGES = Number(__ENV.FEED_PAGES || 2);
const POST_ID = __ENV.POST_ID || "";
const DESIGNER_TOKEN = __ENV.DESIGNER_TOKEN || "";
const THINK = Number(__ENV.THINK_SECONDS || 1);
const GOLDEN = "../api/segmentation/tests/fixtures/qc/";
const FRONT = open(__ENV.FRONT || GOLDEN + "front-600x960-luma128.jpg", "b");
const SIDE = open(__ENV.SIDE || GOLDEN + "side-600x960-luma128.jpg", "b");
const TOKENS = JSON.parse(open(__ENV.TOKENS_FILE || "tokens.json"));

// What the runbook records: the time from the upload's 202 to a terminal session status (the 15 s p95 SLO, system-design.md §9.1),
// the 429s by journey (the rate limits and the upload pause), and how every capture ended.
const captureToResult = new Trend("capture_to_result_ms", true);
const rateLimited = new Counter("rate_limited_429");
const captureEnded = new Counter("capture_ended");
const journeyDone = new Counter("journey_done");

export const options = {
  scenarios: {
    customers: { executor: "constant-vus", vus: VUS, duration: DURATION },
  },
  thresholds: {
    // A threshold that fails the run marks what sizing must cover; the sizes are read from the runbook table, not from here.
    http_req_failed: ["rate<0.05"],
    http_req_duration: ["p(95)<2000"],
    capture_to_result_ms: ["p(95)<15000"],
    checks: ["rate>0.95"],
  },
};

export function setup() {
  if (!API || !UPLOADS)
    fail("set API and UPLOADS to the sandbox's common and uploads URLs");
  if (!Array.isArray(TOKENS) || TOKENS.length === 0)
    fail("TOKENS_FILE must hold a JSON array of bearer tokens");
  if (JOURNEYS.includes("pay") && (!POST_ID || !DESIGNER_TOKEN))
    fail("the pay journey needs POST_ID and DESIGNER_TOKEN");
  if (/prod|apparule\.com|apparule-website/.test(API + UPLOADS))
    fail("this script is for the sandbox only");
}

const authed = (token, extra) => ({
  headers: Object.assign({ authorization: "Bearer " + token }, extra),
});
const key = () =>
  `k6-${__VU}-${__ITER}-${Math.random().toString(36).slice(2, 10)}`;

function note429(res, journey) {
  if (res.status === 429) rateLimited.add(1, { journey });
  return res;
}

function feed(token) {
  group("feed", () => {
    let cursor = "";
    for (let page = 0; page <= FEED_PAGES; page++) {
      const res = note429(
        http.get(
          `${API}/api/v1/feed?tab=for_you&limit=20${cursor}`,
          Object.assign(authed(token), { tags: { name: "GET /feed" } }),
        ),
        "feed",
      );
      if (!check(res, { "feed 200": (r) => r.status === 200 })) return;
      const next = res.json("next_cursor");
      if (!next) return;
      cursor = `&cursor=${encodeURIComponent(next)}`;
    }
  });
}

function capture(token) {
  group("capture", () => {
    const start = note429(
      http.post(
        `${API}/api/v1/me/sessions`,
        JSON.stringify({ method: "capture", input_height_cm: 170 }),
        authed(token, {
          "content-type": "application/json",
          "idempotency-key": key(),
        }),
      ),
      "capture",
    );
    if (!check(start, { "capture session created": (r) => r.status === 201 }))
      return;
    const session = start.json();
    const sent = note429(
      http.post(
        `${UPLOADS}${session.upload.url || "/api/v1/uploads"}`,
        {
          image_front: http.file(FRONT, "front.jpg", "image/jpeg"),
          image_side: http.file(SIDE, "side.jpg", "image/jpeg"),
        },
        {
          headers: { "upload-ticket": session.upload.ticket },
          tags: { name: "POST /uploads" },
        },
      ),
      "capture",
    );
    if (!check(sent, { "photos accepted 202": (r) => r.status === 202 }))
      return;
    const t0 = Date.now();
    for (let i = 0; i < 90; i++) {
      sleep(1);
      const got = note429(
        http.get(
          `${API}/api/v1/sessions/${session.id}`,
          Object.assign(authed(token), {
            tags: { name: "GET /sessions/{id}" },
          }),
        ),
        "capture",
      );
      if (got.status !== 200) continue;
      const status = got.json("status");
      if (status !== "processing" && status !== "awaiting_upload") {
        captureToResult.add(Date.now() - t0);
        captureEnded.add(1, { status });
        return;
      }
    }
    captureEnded.add(1, { status: "no_result_in_90s" });
  });
}

let manualSession = "";

function pay(token) {
  group("pay", () => {
    if (!manualSession) {
      const made = http.post(
        `${API}/api/v1/me/sessions`,
        JSON.stringify({
          method: "manual",
          measurements: [
            { name: "bust", value_cm: 90 },
            { name: "waist", value_cm: 72 },
            { name: "hip", value_cm: 98 },
          ],
        }),
        authed(token, {
          "content-type": "application/json",
          "idempotency-key": key(),
        }),
      );
      if (!check(made, { "manual session created": (r) => r.status === 201 }))
        return;
      manualSession = made.json("id");
    }
    const delivery = {
      recipient_name: "Load Test",
      phone: "+2348000000000",
      line1: "1 Test Street",
      city: "Lagos",
      state: "Lagos",
      country: "NG",
    };
    const asked = note429(
      http.post(
        `${API}/api/v1/posts/${POST_ID}/requests`,
        JSON.stringify({
          session_id: manualSession,
          notes: "k6",
          budget_cents: 25000,
          currency: "USD",
          delivery,
        }),
        Object.assign(
          authed(token, {
            "content-type": "application/json",
            "idempotency-key": key(),
          }),
          { tags: { name: "POST /posts/{id}/requests" } },
        ),
      ),
      "pay",
    );
    if (!check(asked, { "request created": (r) => r.status === 201 })) return;
    const id = asked.json("id");
    const due = new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);
    const quoted = note429(
      http.post(
        `${API}/api/v1/requests/${id}/quote`,
        JSON.stringify({ quote_cents: 25000, currency: "USD", due_at: due }),
        Object.assign(
          authed(DESIGNER_TOKEN, { "content-type": "application/json" }),
          { tags: { name: "POST /requests/{id}/quote" } },
        ),
      ),
      "pay",
    );
    if (!check(quoted, { quoted: (r) => r.status === 200 })) return;
    const paid = note429(
      http.post(
        `${API}/api/v1/requests/${id}/pay`,
        null,
        Object.assign(authed(token, { "idempotency-key": key() }), {
          tags: { name: "POST /requests/{id}/pay" },
        }),
      ),
      "pay",
    );
    check(paid, { "pay answers a checkout": (r) => r.status === 200 });
  });
}

const legs = { feed, capture, pay };

export default function () {
  const token = TOKENS[(__VU - 1) % TOKENS.length];
  for (const name of JOURNEYS) {
    legs[name](token);
    journeyDone.add(1, { journey: name });
    sleep(THINK);
  }
}
