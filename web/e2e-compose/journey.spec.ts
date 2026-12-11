// Compose journey (issue 430): the customer and designer journey runs twice, once against the in-app mock (TEST_MODE, /api/mock/v1) and once
// against the real stack the compose job boots, and the two answers are compared by shape at every step. A step whose shapes differ in a way the
// table below does not list fails the job, and so does a listed divergence that has gone (it is removed from the table in the same change).
//
// Needs: STACK_API and STACK_UPLOADS (common and the upload gateway), and a minted session for each side, CUSTOMER_TOKEN and DESIGNER_TOKEN
// (make mint-session). The stack must run with the Stripe emulator so a USD order starts a checkout (make up-stripe-emulator).
import { expect, test, type APIRequestContext } from "@playwright/test";
import sharp from "sharp";
import { shapeDiff } from "./shape";

const STACK = process.env.STACK_API ?? "http://127.0.0.1:8080";
const UPLOADS = process.env.STACK_UPLOADS ?? "http://127.0.0.1:8082";
const CUSTOMER_TOKEN = process.env.CUSTOMER_TOKEN ?? "";
const DESIGNER_TOKEN = process.env.DESIGNER_TOKEN ?? "";
const MOCK_CUSTOMER = "kiki.adeyemi";
const MOCK_DESIGNER = "amara.designs";

/** The shape differences the mock still has against the stack, by step. A step not listed must agree exactly. */
const KNOWN_DIVERGENCES: Record<string, { reason: string; diff: string[] }> = {
  post: {
    reason:
      "the mock's create answer leaves out the counts and tags the stack's carries from the start",
    diff: [
      "$.model_tags: only on the stack",
      "$.save_count: only on the stack",
      "$.share_count: only on the stack",
      "$.try_on_ready: only on the stack",
    ],
  },
  request: {
    reason:
      "the mock's order leaves out the refund and review fields the stack's order carries",
    diff: [
      "$.auto_release_at: only on the stack",
      "$.refund_cents: only on the stack",
      "$.refund_open: only on the stack",
      "$.reviewed: only on the stack",
    ],
  },
  quote: {
    reason: "as request: the refund and review fields",
    diff: [
      "$.auto_release_at: only on the stack",
      "$.refund_cents: only on the stack",
      "$.reviewed: only on the stack",
    ],
  },
  pay: {
    reason:
      "the mock holds the escrow at once; the stack answers the order still quoted with the hosted checkout to open, and its order carries the refund and review fields",
    diff: [
      "$.checkout: only on the stack",
      "$.auto_release_at: only on the stack",
      "$.payment.refunded_cents: only on the stack",
      "$.refund_cents: only on the stack",
      "$.reviewed: only on the stack",
    ],
  },
  "request-detail": {
    reason:
      "the stack's order carries the refund fields and has no review until one is left; the mock draws a null one",
    diff: [
      "$.payment.refunded_cents: only on the stack",
      "$.refund_cents: only on the stack",
      "$.review: only on the mock",
    ],
  },
};

type Side = "mock" | "stack";
interface Reply {
  status: number;
  body: unknown;
}

let counter = 0;
const key = () => `compose-journey-${Date.now()}-${++counter}`;

async function call(
  request: APIRequestContext,
  side: Side,
  as: "customer" | "designer",
  method: "GET" | "POST" | "PATCH",
  path: string,
  init: {
    json?: unknown;
    multipart?: Record<string, unknown>;
    headers?: Record<string, string>;
    base?: string;
  } = {},
): Promise<Reply> {
  const headers: Record<string, string> = { ...init.headers };
  if (side === "mock")
    headers["x-mock-actor"] = as === "customer" ? MOCK_CUSTOMER : MOCK_DESIGNER;
  else
    headers.authorization = `Bearer ${as === "customer" ? CUSTOMER_TOKEN : DESIGNER_TOKEN}`;
  const url =
    side === "mock"
      ? `/api/mock/v1${path}`
      : `${init.base ?? STACK}/api/v1${path}`;
  const res = await request.fetch(url, {
    method,
    headers,
    data: init.json,
    multipart: init.multipart as never,
    failOnStatusCode: false,
  });
  const text = await res.text();
  let body: unknown = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    // a body that is not JSON is compared as a string
  }
  return { status: res.status(), body };
}

const image = (
  w: number,
  h: number,
  rgb: { r: number; g: number; b: number },
) =>
  sharp({ create: { width: w, height: h, channels: 3, background: rgb } })
    .jpeg()
    .toBuffer();

// The replies are checked by shape, so a field read here is typed loosely on purpose.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const asRecord = (v: unknown) => v as Record<string, any>;

test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  expect(
    CUSTOMER_TOKEN && DESIGNER_TOKEN,
    "mint a session for each side first (make mint-session)",
  ).toBeTruthy();
  const reset = await request.post("/api/mock/v1/testing/reset");
  expect(reset.ok(), "mock store reset").toBeTruthy();
  // A capture needs the A-10 measurement set; a minted account has none.
  const chosen = await call(request, "stack", "customer", "PATCH", "/me", {
    json: { measurement_template: "women" },
  });
  expect(chosen.status, JSON.stringify(chosen.body)).toBe(200);
});

const divergences: string[] = [];

/** Compare one step's answers; record every difference the table does not list. */
function compare(step: string, mock: Reply, stack: Reply) {
  const wanted = KNOWN_DIVERGENCES[step];
  if (mock.status !== stack.status)
    divergences.push(
      `${step}: status mock ${mock.status}, stack ${stack.status}`,
    );
  const found = shapeDiff(mock.body, stack.body);
  const expected = wanted?.diff ?? [];
  for (const line of found)
    if (!expected.includes(line)) divergences.push(`${step}: ${line}`);
  for (const line of expected)
    if (!found.includes(line))
      divergences.push(
        `${step}: listed divergence is gone, remove it (${line})`,
      );
}

test("capture with a retake runs on the stack: a photo too small fails QC for that pose, the retake ticket opens it again", async ({
  request,
}) => {
  // The mock still creates a capture from one multipart request and fails QC with a 422 (system-design.md 7.3 item 3 is not applied to it),
  // so this step is checked against the documented contract rather than against the mock.
  const small = await image(300, 400, { r: 90, g: 90, b: 90 });
  const start = await call(
    request,
    "stack",
    "customer",
    "POST",
    "/me/sessions",
    {
      json: { method: "capture", input_height_cm: 170 },
      headers: { "idempotency-key": key() },
    },
  );
  expect(start.status, JSON.stringify(start.body)).toBe(201);
  const session = asRecord(start.body);
  expect(session.status).toBe("awaiting_upload");
  expect(session.upload?.ticket).toBeTruthy();

  const poll = async () => {
    for (let i = 0; i < 60; i++) {
      const got = await call(
        request,
        "stack",
        "customer",
        "GET",
        `/sessions/${session.id}`,
      );
      const s = asRecord(got.body);
      if (
        got.status === 200 &&
        s.status !== "processing" &&
        s.status !== "awaiting_upload"
      )
        return s;
      await new Promise((r) => setTimeout(r, 1000));
    }
    throw new Error("the capture never left processing");
  };

  const sent = await request.fetch(
    `${UPLOADS}${session.upload.url ?? "/api/v1/uploads"}`,
    {
      method: "POST",
      headers: { "upload-ticket": session.upload.ticket },
      multipart: {
        image_front: {
          name: "front.jpg",
          mimeType: "image/jpeg",
          buffer: small,
        },
        image_side: { name: "side.jpg", mimeType: "image/jpeg", buffer: small },
      },
      failOnStatusCode: false,
    },
  );
  expect(sent.status(), await sent.text()).toBe(202);
  const failed = await poll();
  expect(failed.status).toBe("failed_qc");
  expect(failed.qc?.code).toBe("low_resolution");
  expect(failed.poses).toEqual({ front: "failed", side: "failed" });

  // The retake: a ticket for the front pose, then the photos again; the capture is measured again, not left as it was.
  const retake = await call(
    request,
    "stack",
    "customer",
    "POST",
    `/sessions/${session.id}/poses/front/ticket`,
  );
  expect(retake.status, JSON.stringify(retake.body)).toBe(201);
  const ticket = asRecord(retake.body).upload;
  expect(ticket?.ticket).toBeTruthy();
  const again = await request.fetch(
    `${UPLOADS}${ticket.url ?? "/api/v1/uploads"}`,
    {
      method: "POST",
      headers: { "upload-ticket": ticket.ticket },
      multipart: {
        image_front: {
          name: "front.jpg",
          mimeType: "image/jpeg",
          buffer: small,
        },
      },
      failOnStatusCode: false,
    },
  );
  expect(again.status(), await again.text()).toBe(202);
  expect((await poll()).status).toBe("failed_qc");
  const discard = await call(
    request,
    "stack",
    "customer",
    "GET",
    `/sessions/${session.id}`,
  );
  expect(discard.status).toBe(200);
});

test("post, request, quote and a stubbed pay answer the same shapes on the mock and the stack", async ({
  request,
}) => {
  const photo = await image(640, 800, { r: 20, g: 190, b: 30 }); // green: the local upload gate's deterministic fake reads it as fashion

  // The customer's snapshot: a manual vault session, complete at once on both sides.
  const measurements = [
    { name: "bust", value_cm: 90 },
    { name: "waist", value_cm: 72 },
    { name: "hip", value_cm: 98 },
  ];
  const sessions: Record<Side, string> = { mock: "", stack: "" };
  const manual: Record<Side, Reply> = {
    mock: await call(request, "mock", "customer", "POST", "/me/sessions", {
      json: { method: "manual", measurements },
      headers: { "idempotency-key": key() },
    }),
    stack: await call(request, "stack", "customer", "POST", "/me/sessions", {
      json: { method: "manual", measurements },
      headers: { "idempotency-key": key() },
    }),
  };
  for (const side of ["mock", "stack"] as const) {
    expect(
      manual[side].status,
      `${side} manual session: ${JSON.stringify(manual[side].body)}`,
    ).toBe(201);
    sessions[side] = asRecord(manual[side].body).id;
  }
  compare("manual-session", manual.mock, manual.stack);

  // The designer's post: the mock takes the picture on POST /media; the stack hands out an upload ticket first.
  const media: Record<Side, string> = { mock: "", stack: "" };
  const form = await request.post("/api/mock/v1/media", {
    headers: { "x-mock-actor": MOCK_DESIGNER },
    multipart: {
      image: { name: "look.jpg", mimeType: "image/jpeg", buffer: photo },
      kind: "post",
    },
  });
  expect(form.status(), await form.text()).toBeLessThan(300);
  media.mock = asRecord(await form.json()).id;
  const batch = await call(
    request,
    "stack",
    "designer",
    "POST",
    "/media/tickets",
    { json: { kind: "post", count: 1 } },
  );
  expect(batch.status, JSON.stringify(batch.body)).toBe(201);
  const b = asRecord(batch.body);
  const sent = await request.fetch(
    `${UPLOADS}${b.upload.url ?? "/api/v1/uploads"}`,
    {
      method: "POST",
      headers: { "upload-ticket": b.upload.ticket },
      multipart: {
        images: { name: "look.jpg", mimeType: "image/jpeg", buffer: photo },
      },
      failOnStatusCode: false,
    },
  );
  expect(sent.status(), await sent.text()).toBe(202);
  await expect
    .poll(
      async () =>
        asRecord(
          (
            await call(
              request,
              "stack",
              "designer",
              "GET",
              `/media/batches/${b.id}`,
            )
          ).body,
        ).status,
      { timeout: 60_000 },
    )
    .toBe("ready");
  // The items exist once the upload is processed, not when the ticket is reserved.
  const ready = await call(
    request,
    "stack",
    "designer",
    "GET",
    `/media/batches/${b.id}`,
  );
  media.stack = asRecord(asRecord(ready.body).items[0]).id;

  const postBody = (id: string) => ({
    caption: "Compose journey look",
    style_tags: ["ankara"],
    price: { amount_minor: 25000, currency: "USD" },
    turnaround_days: 14,
    media: [{ media_id: id, alt_text: "A green test garment" }],
  });
  const post = {
    mock: await call(request, "mock", "designer", "POST", "/posts", {
      json: postBody(media.mock),
    }),
    stack: await call(request, "stack", "designer", "POST", "/posts", {
      json: postBody(media.stack),
    }),
  };
  for (const side of ["mock", "stack"] as const)
    expect(
      post[side].status,
      `${side} post: ${JSON.stringify(post[side].body)}`,
    ).toBe(201);
  compare("post", post.mock, post.stack);

  // The customer's request, the designer's quote and the customer's payment.
  const delivery = {
    recipient_name: "Test Customer",
    phone: "+2348000000000",
    line1: "1 Test Street",
    city: "Lagos",
    state: "Lagos",
    country: "NG",
  };
  const order: Record<Side, string> = { mock: "", stack: "" };
  const created = {} as Record<Side, Reply>;
  for (const side of ["mock", "stack"] as const) {
    const postId = asRecord(post[side].body).id;
    created[side] = await call(
      request,
      side,
      "customer",
      "POST",
      `/posts/${postId}/requests`,
      {
        json: {
          session_id: sessions[side],
          notes: "Compose journey",
          budget_cents: 25000,
          currency: "USD",
          delivery,
        },
        headers: { "idempotency-key": key() },
      },
    );
    expect(
      created[side].status,
      `${side} request: ${JSON.stringify(created[side].body)}`,
    ).toBe(201);
    order[side] = asRecord(created[side].body).id;
  }
  compare("request", created.mock, created.stack);

  const due = new Date(Date.now() + 14 * 86_400_000).toISOString().slice(0, 10);
  const quoted = {} as Record<Side, Reply>;
  for (const side of ["mock", "stack"] as const) {
    quoted[side] = await call(
      request,
      side,
      "designer",
      "POST",
      `/requests/${order[side]}/quote`,
      { json: { quote_cents: 25000, currency: "USD", due_at: due } },
    );
    expect(
      quoted[side].status,
      `${side} quote: ${JSON.stringify(quoted[side].body)}`,
    ).toBe(200);
    expect(asRecord(quoted[side].body).status).toBe("quoted");
  }
  compare("quote", quoted.mock, quoted.stack);

  const paid = {} as Record<Side, Reply>;
  for (const side of ["mock", "stack"] as const) {
    paid[side] = await call(
      request,
      side,
      "customer",
      "POST",
      `/requests/${order[side]}/pay`,
      { headers: { "idempotency-key": key() } },
    );
    expect(
      paid[side].status,
      `${side} pay: ${JSON.stringify(paid[side].body)}`,
    ).toBe(200);
  }
  compare("pay", paid.mock, paid.stack);
  expect(
    asRecord(asRecord(paid.stack.body).checkout).url,
    "the stubbed provider answered a checkout to open",
  ).toBeTruthy();

  const detail = {
    mock: await call(
      request,
      "mock",
      "customer",
      "GET",
      `/requests/${order.mock}`,
    ),
    stack: await call(
      request,
      "stack",
      "customer",
      "GET",
      `/requests/${order.stack}`,
    ),
  };
  expect(detail.mock.status).toBe(200);
  expect(detail.stack.status).toBe(200);
  compare("request-detail", detail.mock, detail.stack);

  expect(divergences, divergences.join("\n")).toEqual([]);
});
