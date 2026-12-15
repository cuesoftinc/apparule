// k6 load test of capture, feed and pay against staging, the sandbox project (issue 457). Procedure and where the numbers go:
// docs/deploy-runbook.md §10.4. Run it with `make loadtest`, which makes its test accounts, runs it and deletes them.
//
// Each virtual user is one signed-in customer and loops over three journeys:
//   feed     GET /feed (for_you), then up to FEED_PAGES more pages by cursor
//   capture  POST /me/sessions, POST the two photos to the upload gateway with the ticket, poll the session to a result
//   pay      POST /posts/{POST_ID}/requests, then the designer quotes it: the order and quote writes that precede a checkout.
//            It stops there on purpose: /pay needs a shipping rate chosen first, and staging's carrier is live (SHIPPING_CARRIER
//            terminal), so quoting one calls a real carrier; after that /pay calls Paystack. Add the leg once staging runs
//            SHIPPING_CARRIER=fake with a Paystack sk_test_ key, which is the only case where it is safe to call
//
// It never signs in and never mints a session. TOKENS_FILE is a JSON array of bearer tokens of test accounts made on
// staging (at least VUS of them; a token is reused when there are fewer); DESIGNER_TOKEN is the token of the designer who
// owns POST_ID. It refuses any host but staging's. By hand:
//
//   k6 run -e API=https://<staging api> -e UPLOADS=https://<staging uploads> -e TOKENS_FILE=tokens.json \
//     -e DESIGNER_TOKEN=... -e POST_ID=... -e VUS=10 -e DURATION=5m loadtest/capture-feed-pay.js
//
// JOURNEYS (default feed,capture,pay) picks the legs; FRONT and SIDE are the photographs (default: a benchmark subject's
// pair, which the pose model measures to pending_save; the synthetic golden set ends in failed_qc at once and times nothing).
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
const SUBJECT = "../api/segmentation/tests/fixtures/benchmark/subject_001_women/";
const FRONT = open(__ENV.FRONT || SUBJECT + "front.jpg", "b");
const SIDE = open(__ENV.SIDE || SUBJECT + "side.jpg", "b");
const POST_CURRENCY = __ENV.POST_CURRENCY || "NGN";
const TOKENS = JSON.parse(open(__ENV.TOKENS_FILE || "tokens.json"));

// What the runbook records: the time from the upload's 202 to a terminal session status (the 15 s p95 SLO, system-design.md §9.1),
// the 429s by journey (the rate limits and the upload pause), and how every capture ended.
const captureToResult = new Trend("capture_to_result_ms", true);
const captureWhole = new Trend("capture_whole_ms", true);
const rateLimited = new Counter("rate_limited_429");
const captureEnded = new Counter("capture_ended");
const journeyDone = new Counter("journey_done");
// How every photo upload answered (202 is accepted; the rest say what refused it: 429 rate limit, 503 busy gate or queue, other).
const uploadAnswers = { 202: new Counter("upload_202"), 429: new Counter("upload_429"), 503: new Counter("upload_503"), other: new Counter("upload_other") };

export const options = {
  scenarios: {
    customers: { executor: "constant-vus", vus: VUS, duration: DURATION },
  },
  thresholds: {
    // Never failing bounds: they make k6 report each route's own latency in the summary.
    ...Object.fromEntries(
      ["GET /feed", "POST /me/sessions", "POST /uploads", "GET /sessions/{id}", "DELETE /sessions/{id}", "POST /posts/{id}/requests", "POST /requests/{id}/quote", "POST /requests/{id}/cancel"].map((name) => [
        `http_req_duration{name:${name}}`,
        ["max>=0"],
      ]),
    ),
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
  // An allowlist, not a denylist: staging's own hosts only (the sandbox project number 805800737799 and staging-*.apparule.com).
  for (const host of [API, UPLOADS])
    if (!/^https:\/\/(staging-[a-z]+\.apparule\.com|apparule-api-[a-z-]+-805800737799\.us-central1\.run\.app)$/.test(host))
      fail("this script is for staging only; " + host + " is not a staging host");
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
    const begun = Date.now();
    const start = note429(
      http.post(
        `${API}/api/v1/me/sessions`,
        JSON.stringify({ method: "capture", input_height_cm: 170 }),
        Object.assign(
          authed(token, {
            "content-type": "application/json",
            "idempotency-key": key(),
          }),
          { tags: { name: "POST /me/sessions" } },
        ),
      ),
      "capture",
    );
    if (!check(start, { "capture session created": (r) => r.status === 201 }))
      return;
    const session = start.json();
    const sent = note429(
      http.post(
        /^https?:\/\//.test(session.upload.url || "") ? session.upload.url : `${UPLOADS}${session.upload.url || "/api/v1/uploads"}`,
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
    (uploadAnswers[sent.status] || uploadAnswers.other).add(1);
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
        captureWhole.add(Date.now() - begun);
        captureEnded.add(1, { status });
        discard(token, session.id);
        return;
      }
    }
    captureEnded.add(1, { status: "no_result_in_90s" });
    discard(token, session.id);
  });
}

// A capture's photographs and result are test data: the journey deletes its own session (the runner deletes the accounts after).
function discard(token, id) {
  http.del(`${API}/api/v1/sessions/${id}`, null, Object.assign(authed(token), { tags: { name: "DELETE /sessions/{id}" } }));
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
      postal_code: "100001",
      country: "NG",
    };
    const asked = note429(
      http.post(
        `${API}/api/v1/posts/${POST_ID}/requests`,
        JSON.stringify({
          session_id: manualSession,
          notes: "k6",
          budget_cents: 25000,
          currency: POST_CURRENCY,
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
        JSON.stringify({ quote_cents: 25000, currency: POST_CURRENCY, due_at: due }),
        Object.assign(
          authed(DESIGNER_TOKEN, { "content-type": "application/json" }),
          { tags: { name: "POST /requests/{id}/quote" } },
        ),
      ),
      "pay",
    );
    if (!check(quoted, { quoted: (r) => r.status === 200 })) return;
    // One open request per customer and outfit: the customer withdraws it, so the next iteration can ask again (the runner deletes what is left).
    const withdrawn = http.post(
      `${API}/api/v1/requests/${id}/cancel`,
      null,
      Object.assign(authed(token, { "idempotency-key": key() }), { tags: { name: "POST /requests/{id}/cancel" } }),
    );
    check(withdrawn, { "request withdrawn": (r) => r.status === 200 });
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
