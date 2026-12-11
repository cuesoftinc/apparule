// Mock store — seed narrative integrity + lifecycle/engagement semantics.
import { beforeEach, describe, expect, it } from "vitest";
import { MANUAL_TEMPLATES } from "@/models/entities/measurement";
import { sponsoredPostId } from "./stories";
import { actorUsername, MockApiError } from "./http";
import { resetStore } from "./store";
import type { MockStore } from "./store";

let store: MockStore;

const actorRequest = (username: string) =>
  new Request("http://mock/api/mock/v1/me", {
    headers: { "x-mock-actor": username },
  });

beforeEach(() => {
  store = resetStore();
});

describe("seed narrative", () => {
  it("boot vault carries a low-confidence (<0.7) measurement — the B4 chip is reachable from seed (audit 2026-07-20)", () => {
    const sessions = store.sessionsFor("kiki.adeyemi");
    const newest = sessions[0];
    expect(
      newest.measurements.some(
        (m) => m.confidence !== null && m.confidence < 0.7,
      ),
    ).toBe(true);
  });

  it("designer posts_count matches the actually seeded posts (system QA)", () => {
    for (const designer of store.designers) {
      const actual = store.posts.filter(
        (p) => p.designer.username === designer.username,
      ).length;
      expect(designer.posts_count, designer.username).toBe(actual);
    }
  });

  it("seeded comment counts equal the seeded comment lists (P1 realism)", () => {
    for (const post of store.explore("kiki.adeyemi")) {
      expect(store.commentsFor(post.id).length, post.id).toBe(
        post.comment_count,
      );
    }
  });

  it("designer counts mirror the follow graph (P1 realism)", () => {
    for (const designer of store.designers) {
      const served = store.profileFor(designer.username, "kiki.adeyemi");
      expect(served.kind).toBe("designer");
      if (served.kind !== "designer") continue;
      // Served counts derive from the graph (pages.md B6 derived-counts rule)…
      expect(served.designer.followers_count, designer.username).toBe(
        store.followersOf(designer.username, "kiki.adeyemi").length,
      );
      expect(served.designer.following_count, designer.username).toBe(
        store.followingOf(designer.username, "kiki.adeyemi").length,
      );
      // …and the seeded entity fields mirror the seeded graph verbatim
      // (the mobile accounts.json pattern) — a drifted seed is a seed bug.
      expect(designer.followers_count, designer.username).toBe(
        served.designer.followers_count,
      );
      expect(designer.following_count, designer.username).toBe(
        served.designer.following_count,
      );
    }
  });

  it("order snapshots are measured before the order exists (P1 realism)", () => {
    for (const order of store.orders) {
      const at = order.snapshot.values.measured_at;
      expect(at, order.id).toBeDefined();
      const measured = new Date(at ?? "").getTime();
      const created = new Date(order.created_at).getTime();
      expect(measured, order.id).toBeLessThanOrEqual(created);
    }
  });

  it("order events read as real days of back-and-forth (PR #102 cadence)", () => {
    // The synthetic failure class: every event stamped with the boot
    // minute (an entire timeline at "15:51"). Each order's events must be
    // strictly ordered, never in the future, and a multi-event timeline
    // never collapses onto one wall-clock minute.
    const wallMinute = (iso: string) => {
      const d = new Date(iso);
      return `${d.getHours()}:${d.getMinutes()}`;
    };
    for (const order of store.orders) {
      const times = order.events.map((e) => new Date(e.created_at).getTime());
      for (let i = 1; i < times.length; i++) {
        expect(times[i], `${order.id} event ${i}`).toBeGreaterThan(
          times[i - 1],
        );
      }
      expect(Math.max(...times), order.id).toBeLessThanOrEqual(Date.now());
      if (order.events.length > 1) {
        const minutes = new Set(
          order.events.map((e) => wallMinute(e.created_at)),
        );
        expect(minutes.size, order.id).toBeGreaterThan(1);
      }
      // One coherent record: the order (and its frozen snapshot) exists
      // from the requested event, not from a separately-stamped boot time.
      expect(order.created_at, order.id).toBe(order.events[0].created_at);
      expect(order.snapshot.created_at, order.id).toBe(order.created_at);
    }
  });

  it("thread messages follow the same cadence rule per thread (PR #102)", () => {
    const wallMinute = (iso: string) => {
      const d = new Date(iso);
      return `${d.getHours()}:${d.getMinutes()}`;
    };
    const byThread = new Map<string, typeof store.messages>();
    for (const message of store.messages) {
      const list = byThread.get(message.request_id) ?? [];
      list.push(message);
      byThread.set(message.request_id, list);
    }
    for (const [requestId, messages] of byThread) {
      const times = messages.map((m) => new Date(m.created_at).getTime());
      for (let i = 1; i < times.length; i++) {
        expect(times[i], `${requestId} message ${i}`).toBeGreaterThan(
          times[i - 1],
        );
      }
      expect(Math.max(...times), requestId).toBeLessThanOrEqual(Date.now());
      if (messages.length > 1) {
        const minutes = new Set(messages.map((m) => wallMinute(m.created_at)));
        expect(minutes.size, requestId).toBeGreaterThan(1);
      }
    }
  });

  it("suggested designers carry real photo avatars from the licensed pool", () => {
    // Audit 2026-07-20: initials-only suggestion rows read as broken next
    // to the canvas narrative. Each suggested designer fronts their own
    // published photography — counts and identities stay honest.
    const rows = store.suggestedDesigners("kiki.adeyemi");
    expect(rows.length).toBeGreaterThan(0);
    for (const row of rows) {
      expect(row.avatar_url, row.username).toMatch(
        /^\/demo\/outfit-w\d+\.jpg$/,
      );
    }
  });

  it("feed contains only followed designers (amara + bisi, not tunde)", () => {
    const feed = store.feed("kiki.adeyemi");
    expect(feed.length).toBeGreaterThan(0);
    const usernames = new Set(feed.map((p) => p.designer.username));
    expect(usernames.has("amara.designs")).toBe(true);
    expect(usernames.has("maisonbisi")).toBe(true);
    expect(usernames.has("tunde.o")).toBe(false);
  });

  it("every seeded post references a /demo/ photo", () => {
    for (const post of store.explore("kiki.adeyemi")) {
      for (const media of post.media) {
        expect(media.url).toMatch(/^\/demo\/outfit-w\d+\.jpg$/);
        expect(media.alt_text.length).toBeGreaterThan(0);
      }
    }
  });
});

describe("order lifecycle enforcement", () => {
  it("rejects illegal transitions with invalid_transition", () => {
    expect(() =>
      store.setStatus("req-apr-1058", "maisonbisi", "in_progress"),
    ).toThrow(
      expect.objectContaining({ code: "invalid_transition", status: 409 }),
    );
  });

  it("walks a full commission: request → quote → pay → … → delivered", () => {
    // post-asooke-set has no seeded OPEN order (its APR-1058 is terminal), so
    // the duplicate-open-request guard stays out of the way.
    const created = store.createRequest("kiki.adeyemi", "post-asooke-set", {
      session_id: "sess-recent-scan",
      notes: "For a wedding",
      delivery: {
        recipient_name: "Kiki Adeyemi",
        phone: "+2348012345678",
        line1: "14 Adeola Odeku St",
        city: "Lagos",
        state: "Lagos",
        country: "NG",
      },
    });
    expect(created.status).toBe("requested");
    // snapshot frozen from the chosen session
    expect(created.snapshot.values.measurements).toEqual(
      expect.arrayContaining([{ name: "shoulder", value_cm: 42.5 }]),
    );

    const quoted = store.quote(
      created.id,
      "maisonbisi",
      5_500_000,
      "2026-08-10",
    );
    expect(quoted.status).toBe("quoted");

    const paid = store.pay(created.id, "kiki.adeyemi");
    expect(paid.status).toBe("paid");
    expect(paid.payment?.state).toBe("held");
    expect(paid.payment?.platform_fee_cents).toBe(550_000); // 10%

    store.setStatus(created.id, "maisonbisi", "in_progress");
    store.setStatus(created.id, "maisonbisi", "shipped", "TRK-1");
    const delivered = store.confirmDelivery(created.id, "kiki.adeyemi");
    expect(delivered.status).toBe("delivered");
    expect(delivered.payment?.state).toBe("released");
  });

  it("blocks duplicate open requests for the same post", () => {
    const delivery = {
      recipient_name: "K",
      phone: "1",
      line1: "x",
      city: "Lagos",
      state: "Lagos",
      country: "NG",
    };
    store.createRequest("kiki.adeyemi", "post-evening-gown", {
      session_id: "sess-recent-scan",
      delivery,
    });
    expect(() =>
      store.createRequest("kiki.adeyemi", "post-evening-gown", {
        session_id: "sess-recent-scan",
        delivery,
      }),
    ).toThrow(expect.objectContaining({ code: "duplicate_request" }));
  });

  it("order detail is party-only (strangers get not_found)", () => {
    expect(() => store.order("req-apr-1042", "tunde.o")).toThrow(
      expect.objectContaining({ code: "not_found", status: 404 }),
    );
  });
});

describe("engagement", () => {
  it("like toggle is idempotent and adjusts the count once", () => {
    const before = store.post("post-ankara-gown", "kiki.adeyemi").like_count;
    store.setEngagement("post-ankara-gown", "kiki.adeyemi", "like", true);
    store.setEngagement("post-ankara-gown", "kiki.adeyemi", "like", true);
    const after = store.post("post-ankara-gown", "kiki.adeyemi");
    expect(after.like_count).toBe(before + 1);
    expect(after.liked).toBe(true);
    store.setEngagement("post-ankara-gown", "kiki.adeyemi", "like", false);
    expect(store.post("post-ankara-gown", "kiki.adeyemi").like_count).toBe(
      before,
    );
  });

  it("rejects over-length comments", () => {
    expect(() =>
      store.addComment("post-ankara-gown", "kiki.adeyemi", "x".repeat(501)),
    ).toThrow(expect.objectContaining({ code: "validation_failed" }));
  });

  it("explore price bands follow the decided defaults", () => {
    const budget = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      "budget",
    );
    // ₦22,000 shirt is the only sub-25k priced post
    expect(budget.map((p) => p.id)).toEqual(["post-print-brothers"]);
    // the ₦150,000 bridal gown demos the premium band (P1 realism)
    const premium = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      "premium",
    );
    expect(premium.map((p) => p.id)).toEqual(["post-bridal-gown"]);
  });

  it("explore max_turnaround_days keeps only posts deliverable in time", () => {
    const week = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      undefined,
      7,
    );
    expect(week.map((p) => p.id)).toEqual([
      "post-print-brothers",
      "post-dance-troupe",
    ]);
    for (const p of week) expect(p.turnaround_days).toBeLessThanOrEqual(7);
  });

  it("explore near_me proximity-ranks by designer location — no hard gate", () => {
    // Default recency order leads with the newest post: the Abuja atelier.
    const recency = store.explore("kiki.adeyemi");
    expect(recency[0].id).toBe("post-atelier-abuja");
    // near_me for Lagos-based kiki: every Lagos designer's post ranks above
    // the Abuja designer's, which still APPEARS (ranking, not filtering).
    const near = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      undefined,
      undefined,
      true,
    );
    expect(near).toHaveLength(recency.length);
    expect(near[0].id).toBe("post-print-couple"); // newest Lagos post
    expect(near[near.length - 1].id).toBe("post-atelier-abuja");
  });

  it("explore near_me ranks against the designer's CURRENT profile location", () => {
    // PR #103 review: settings B7 writes Account.profile_location — the
    // cached DesignerProfile.location must follow, or near-me keeps
    // ranking on stale onboarding data.
    store.updateMe("eniola.stitches", {
      profile_location: { city: "Lagos", state: "Lagos", country: "NG" },
    });
    const near = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      undefined,
      undefined,
      true,
    );
    // her newest-overall post now leads the same-city tier
    expect(near[0].id).toBe("post-atelier-abuja");
  });

  it("explore near_me requires country equality before city/state tiers (PR #103)", () => {
    // Same city/state TEXT in a different country must not outrank a
    // same-country designer — free-text names repeat across borders.
    store.updateMe("eniola.stitches", {
      profile_location: { city: "Lagos", state: "Lagos", country: "GH" },
    });
    const near = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      undefined,
      undefined,
      true,
    );
    // her newest-overall post still ranks LAST despite the matching text
    expect(near[near.length - 1].id).toBe("post-atelier-abuja");
  });

  it("explore near_me is a no-op for callers without a profile location", () => {
    store.updateMe("kiki.adeyemi", { profile_location: null });
    const near = store.explore(
      "kiki.adeyemi",
      undefined,
      undefined,
      undefined,
      undefined,
      true,
    );
    expect(near[0].id).toBe("post-atelier-abuja"); // recency order holds
  });
});

describe("earnings (designer view)", () => {
  it("computes maisonbisi's released balance net of the 10% fee", () => {
    const earnings = store.earnings("maisonbisi");
    expect(earnings.balance_cents).toBe(6_200_000 - 620_000);
    const kinds = earnings.transactions.map((t) => t.kind);
    expect(kinds).toContain("payout");
    expect(kinds).toContain("fee_line");
  });

  it("holds amara's escrow as pending until delivery", () => {
    const earnings = store.earnings("amara.designs");
    expect(earnings.pending_cents).toBe(4_500_000 - 450_000);
  });

  it("non-designers get a 403", () => {
    expect(() => store.earnings("kiki.adeyemi")).toThrow(
      expect.objectContaining({ status: 403 }),
    );
  });
});

describe("idempotency (api.md §4)", () => {
  it("replays the original response for the same key + payload", () => {
    const first = store.idempotent("k1", "payload", () =>
      store.createManualSession("kiki.adeyemi", {
        measurements: [{ name: "shoulder", value_cm: 42.7 }],
      }),
    );
    const replay = store.idempotent("k1", "payload", () => {
      throw new Error("must not re-execute");
    });
    expect(replay).toEqual(first);
  });

  it("conflicts on the same key with a different payload", () => {
    store.idempotent("k2", "a", () => 1);
    expect(() => store.idempotent("k2", "b", () => 2)).toThrow(
      expect.objectContaining({ code: "idempotency_conflict", status: 409 }),
    );
  });
});

describe("profile", () => {
  it("a designer's edit reaches their profile and posts, as the API saves it", () => {
    expect(store.me("amara.designs").display_name).toBe("Amara Designs");
    const name = "Àmàrà Ọláyínká Adébáyọ̀ Atelier, Ìbàdàn Studio";
    const saved = store.updateMe("amara.designs", {
      display_name: `  ${name} `,
      bio: " Bridal and aṣọ-òkè. ",
    });
    expect(saved.display_name).toBe(name);
    expect(store.me("amara.designs").bio).toBe("Bridal and aṣọ-òkè.");
    const profile = store.profileFor("amara.designs", "kiki.adeyemi");
    if (profile.kind !== "designer") throw new Error("not a designer profile");
    expect(profile.designer.display_name).toBe(name);
    expect(profile.designer.bio).toBe("Bridal and aṣọ-òkè.");
    const posts = store.postsBy("amara.designs", "kiki.adeyemi");
    expect(posts.length).toBeGreaterThan(0);
    expect(posts.every((p) => p.designer.display_name === name)).toBe(true);
  });

  it("checks a name the way the API does: trimmed, 1 to 60 characters", () => {
    expect(() =>
      store.updateMe("kiki.adeyemi", { display_name: "  " }),
    ).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
    expect(() =>
      store.updateMe("kiki.adeyemi", { display_name: "é".repeat(61) }),
    ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    expect(
      store.updateMe("kiki.adeyemi", { display_name: "ọ̀".repeat(30) })
        .display_name,
    ).toBe("ọ̀".repeat(30));
  });

  it("keeps the body choice: read from the template until chosen, validated, starting the measurement set", () => {
    // kiki's seed has a template and no choice: she reads that body.
    expect(store.me("kiki.adeyemi").body_choice).toBe("women");
    const chose = store.updateMe("kiki.adeyemi", { body_choice: "men" });
    expect(chose.body_choice).toBe("men");
    // A measurement set already set stays.
    expect(chose.measurement_template).toBe("women");
    expect(store.me("kiki.adeyemi").body_choice).toBe("men");
    expect(() =>
      store.updateMe("kiki.adeyemi", {
        body_choice: "other" as unknown as "men",
      }),
    ).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
    // An account with no template reads the unisex body, and the chosen body starts its set.
    expect(store.me("maisonbisi").body_choice).toBe("neutral");
    expect(
      store.updateMe("maisonbisi", { body_choice: "neutral" })
        .measurement_template,
    ).toBeNull();
    expect(
      store.updateMe("maisonbisi", { body_choice: "men" }).measurement_template,
    ).toBe("men");
  });

  it("a rename keeps the caller signed in and moves their profile, posts and followers", () => {
    store.updateMe("amara.designs", { username: "amara.studio" });
    expect(actorUsername(actorRequest("amara.designs"))).toBe("amara.studio");
    expect(
      store.me(actorUsername(actorRequest("amara.designs"))).username,
    ).toBe("amara.studio");
    const profile = store.profileFor("amara.studio", "kiki.adeyemi");
    if (profile.kind !== "designer") throw new Error("not a designer profile");
    expect(profile.viewer_follows).toBe(true);
    expect(
      store.postsBy("amara.studio", "kiki.adeyemi").length,
    ).toBeGreaterThan(0);
    expect(() => store.profileFor("amara.designs", "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "not_found", status: 404 }),
    );
    expect(() =>
      store.updateMe("amara.studio", { username: "amara.again" }),
    ).toThrow(
      expect.objectContaining({ code: "rename_too_soon", status: 409 }),
    );
  });

  it("refuses a switch the API does not know", () => {
    expect(() =>
      store.updateMe("kiki.adeyemi", {
        notification_prefs: { sms: true } as never,
      }),
    ).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
    expect(
      store.updateMe("kiki.adeyemi", { privacy_prefs: { share_links: true } })
        .privacy_prefs.share_links,
    ).toBe(true);
  });

  it("model training is off until granted; each change is a new consent record", () => {
    expect(store.me("kiki.adeyemi").privacy_prefs.model_training).toBe(false);
    store.updateMe("kiki.adeyemi", { privacy_prefs: { model_training: true } });
    const grant = store
      .consentFor("kiki.adeyemi")
      .find((c) => c.document === "model_training");
    expect(grant).toMatchObject({ granted: true, version: "1" });
    store.updateMe("kiki.adeyemi", {
      privacy_prefs: { model_training: false },
    });
    const withdrawn = store
      .consentFor("kiki.adeyemi")
      .filter((c) => c.document === "model_training");
    expect(withdrawn).toHaveLength(1);
    expect(withdrawn[0]).toMatchObject({ granted: false });
  });

  it("model training cannot be granted by a 13 to 17 account", () => {
    expect(store.me("kiki.adeyemi").privacy_prefs.model_training).toBe(false);
    // The seed has no band; set the teen band on the stored account.
    store.accountByUsername("kiki.adeyemi").age_band = "13_17";
    expect(() =>
      store.updateMe("kiki.adeyemi", {
        privacy_prefs: { model_training: true },
      }),
    ).toThrow(expect.objectContaining({ code: "forbidden", status: 403 }));
    expect(
      store
        .consentFor("kiki.adeyemi")
        .some((c) => c.document === "model_training"),
    ).toBe(false);
  });

  it("rejects taken usernames with name_taken", () => {
    expect(() =>
      store.updateMe("kiki.adeyemi", { username: "maisonbisi" }),
    ).toThrow(expect.objectContaining({ code: "name_taken", status: 409 }));
  });

  it("refuses an app page's name as a username, as the API does", () => {
    for (const name of ["settings", "notifications", "orders"]) {
      expect(() => store.updateMe("kiki.adeyemi", { username: name })).toThrow(
        expect.objectContaining({ code: "name_taken", status: 409 }),
      );
    }
    expect(store.me("kiki.adeyemi").username).toBe("kiki.adeyemi");
  });

  it("a refused save writes nothing, as the API's one transaction", () => {
    const before = store.me("amara.designs");
    const postsBefore = store
      .postsBy("amara.designs", "kiki.adeyemi")
      .map((p) => p.designer.display_name);
    expect(() =>
      store.updateMe("amara.designs", {
        username: "amara.renamed",
        display_name: "Amara Renamed",
        bio: "A new bio.",
        notification_prefs: { sms: true } as never,
      }),
    ).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
    expect(() =>
      store.updateMe("amara.designs", {
        display_name: "Amara Renamed",
        measurement_template: "unisex" as never,
      }),
    ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    expect(store.me("amara.designs")).toEqual(before);
    expect(
      store
        .postsBy("amara.designs", "kiki.adeyemi")
        .map((p) => p.designer.display_name),
    ).toEqual(postsBefore);
    expect(() => store.me("amara.renamed")).toThrow();
    // The rename is still free to make: no 30-day clock started.
    expect(
      store.updateMe("amara.designs", { username: "amara.renamed" }).username,
    ).toBe("amara.renamed");
  });

  it("persists the A-10 measurement template; rejects anything else", () => {
    // maisonbisi seeds null — the one-time chooser's PATCH sets it.
    expect(store.me("maisonbisi").measurement_template).toBeNull();
    expect(
      store.updateMe("maisonbisi", { measurement_template: "men" })
        .measurement_template,
    ).toBe("men");
    expect(store.me("maisonbisi").measurement_template).toBe("men");
    expect(() =>
      store.updateMe("maisonbisi", {
        measurement_template: "unisex" as never,
      }),
    ).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
  });

  it("A-10b: a scan maps the customer's FULL template — tailor names only", () => {
    const session = store.createCaptureSession("kiki.adeyemi", {
      input_height_cm: 168,
      filenameFront: "front.jpg",
      filenameSide: "side.jpg",
    });
    // Exact set + order of the women template (flows/vault.md §2) — the
    // mock speaks the recalibrated-pipeline contract, nothing legacy.
    expect(session.measurements.map((m) => m.name)).toEqual(
      MANUAL_TEMPLATES.women.map((s) => s.name),
    );
    // Exactly one low-confidence row keeps that UI path exercised.
    expect(
      session.measurements.filter(
        (m) => m.confidence !== null && m.confidence < 0.7,
      ),
    ).toHaveLength(1);
    // No template → no measuring (the client interposes the chooser).
    expect(() =>
      store.createCaptureSession("maisonbisi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "side.jpg",
      }),
    ).toThrow(expect.objectContaining({ code: "template_required" }));
  });

  it("a scan is refused with 409 ai_processing_off while photo processing is off, and manual entry stays open", () => {
    store.updateMe("kiki.adeyemi", { privacy_prefs: { ai_processing: false } });
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "side.jpg",
      }),
    ).toThrow(
      expect.objectContaining({ code: "ai_processing_off", status: 409 }),
    );
    expect(
      store.createManualSession("kiki.adeyemi", {
        measurements: [{ name: "waist", value_cm: 70 }],
      }).method,
    ).toBe("manual");
    store.updateMe("kiki.adeyemi", { privacy_prefs: { ai_processing: true } });
    expect(
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "side.jpg",
      }).status,
    ).toBe("pending_save");
  });

  it("F2-4: a photo named height_suspect comes back flagged, any other does not", () => {
    const flagged = store.createCaptureSession("kiki.adeyemi", {
      input_height_cm: 168,
      filenameFront: "height_suspect-front.jpg",
      filenameSide: "side.jpg",
    });
    expect(flagged.pipeline_meta.qc).toMatchObject({ height_suspect: true });
    const plain = store.createCaptureSession("kiki.adeyemi", {
      input_height_cm: 168,
      filenameFront: "front.jpg",
      filenameSide: "side.jpg",
    });
    expect(plain.pipeline_meta.qc).toMatchObject({ height_suspect: false });
  });

  it("F2-5: a correction is appended after the scan's own row and the API's 10-200 cm holds", () => {
    const session = store.createCaptureSession("kiki.adeyemi", {
      input_height_cm: 168,
      filenameFront: "front.jpg",
      filenameSide: "side.jpg",
    });
    const before = session.measurements.length;
    const corrected = store.appendCorrections(session.id, "kiki.adeyemi", [
      { name: "waist", value_cm: 71.4 },
    ]);
    expect(corrected.measurements).toHaveLength(before + 1);
    expect(corrected.measurements.at(-1)).toMatchObject({
      name: "waist",
      value_cm: 71.4,
      source: "manual_correction",
    });
    expect(
      corrected.measurements.filter(
        (m) => m.name === "waist" && m.source === "pipeline",
      ),
    ).toHaveLength(1);
    for (const value_cm of [9.9, 200.1, Number.NaN]) {
      expect(() =>
        store.appendCorrections(session.id, "kiki.adeyemi", [
          { name: "waist", value_cm },
        ]),
      ).toThrow(
        expect.objectContaining({ code: "validation_failed", status: 422 }),
      );
    }
  });

  it("errors are MockApiError instances (envelope-able)", () => {
    try {
      store.post("nope", "kiki.adeyemi");
      expect.unreachable();
    } catch (e) {
      expect(e).toBeInstanceOf(MockApiError);
    }
  });
});

// ---------------------------------------------------------------------------
// W3 surface — full-state seed, profiles/social lists, capture, payouts,
// moderation gate, thread auto-reply (web-implementation.md §6 narrative).
// ---------------------------------------------------------------------------

describe("W3 seed — all ten order states render from boot", () => {
  it("seeds at least one order per lifecycle state for kiki", () => {
    const statuses = new Set(
      store.ordersFor("kiki.adeyemi", "customer").map((o) => o.status),
    );
    for (const s of [
      "requested",
      "quoted",
      "paid",
      "in_progress",
      "shipped",
      "delivered",
      "refunded",
      "declined",
      "disputed",
      "cancelled",
    ]) {
      expect(statuses.has(s as never), `missing seeded state ${s}`).toBe(true);
    }
  });

  it("seeds notifications of every kind", () => {
    const kinds = new Set([
      ...store.notificationsFor("kiki.adeyemi").map((n) => n.kind),
      ...store.notificationsFor("maisonbisi").map((n) => n.kind),
      ...store.notificationsFor("tunde.o").map((n) => n.kind),
    ]);
    for (const k of [
      "like",
      "follow",
      "comment",
      "quote",
      "status_change",
      "payout",
    ]) {
      expect(kinds.has(k as never), `missing notification kind ${k}`).toBe(
        true,
      );
    }
  });
});

describe("profiles & social lists", () => {
  it("resolves designer and regular-user profiles with viewer state", () => {
    const amara = store.profileFor("amara.designs", "kiki.adeyemi");
    expect(amara.kind).toBe("designer");
    if (amara.kind === "designer") {
      expect(amara.viewer_follows).toBe(true);
      expect(amara.viewer_is_self).toBe(false);
    }
    const kiki = store.profileFor("kiki.adeyemi", "kiki.adeyemi");
    expect(kiki.kind).toBe("user");
    expect(kiki.viewer_is_self).toBe(true);
  });

  it("followers/following/suggested project UserRow summaries", () => {
    const followers = store.followersOf("amara.designs", "kiki.adeyemi");
    expect(followers.map((f) => f.username)).toContain("kiki.adeyemi");
    const following = store.followingOf("amara.designs", "kiki.adeyemi");
    expect(following.map((f) => f.username)).toEqual(
      expect.arrayContaining(["tunde.o", "maisonbisi"]),
    );
    // tunde + the Abuja atelier are the seeded suggestions (not followed)
    expect(
      store.suggestedDesigners("kiki.adeyemi").map((d) => d.username),
    ).toEqual(["tunde.o", "eniola.stitches"]);
  });

  it("a save moves the post's save_count once each way", () => {
    const before = store.post("post-agbada", "kiki.adeyemi");
    const baseline = before.saved
      ? (before.save_count ?? 0) - 1
      : (before.save_count ?? 0);
    store.setEngagement("post-agbada", "kiki.adeyemi", "save", true);
    store.setEngagement("post-agbada", "kiki.adeyemi", "save", true);
    expect(store.post("post-agbada", "kiki.adeyemi").save_count).toBe(
      baseline + 1,
    );
    store.setEngagement("post-agbada", "kiki.adeyemi", "save", false);
    expect(store.post("post-agbada", "kiki.adeyemi").save_count).toBe(baseline);
  });

  it("saved posts round-trip through engagement", () => {
    store.setEngagement("post-agbada", "kiki.adeyemi", "save", true);
    expect(store.savedPosts("kiki.adeyemi").map((p) => p.id)).toContain(
      "post-agbada",
    );
  });

  // Counts DERIVE from the follow graph / post list at read time — never
  // from stored fields (pages.md B6; parity with the mobile fake's
  // unit-gated invariant). Live bug 2026-07-22: enableDesigner's stored
  // zeros wiped the profile-header counts while the graph-backed sheets
  // kept the real lists.
  describe("counts mirror the graph (derived, never stored)", () => {
    function designerCounts(username: string) {
      const profile = store.profileFor(username, "kiki.adeyemi");
      if (profile.kind !== "designer") {
        throw new Error(`${username} is not a designer`);
      }
      return profile.designer;
    }

    it("creating a designer profile preserves the account's counts", () => {
      // kiki follows amara + maisonbisi from seed.
      const enabled = store.enableDesigner("kiki.adeyemi", "Kiki Ade Studio");
      expect(enabled.following_count).toBe(2);
      const served = designerCounts("kiki.adeyemi");
      expect(served.following_count).toBe(
        store.followingOf("kiki.adeyemi", "kiki.adeyemi").length,
      );
      expect(served.following_count).toBe(2);
      expect(served.followers_count).toBe(
        store.followersOf("kiki.adeyemi", "kiki.adeyemi").length,
      );
    });

    it("follow/unfollow moves both sides' counts; header == sheet", () => {
      store.enableDesigner("kiki.adeyemi", "Kiki Ade Studio");
      const tundeBefore = designerCounts("tunde.o").followers_count; // 4 seeded

      store.setFollow("kiki.adeyemi", "tunde.o", true);
      expect(designerCounts("tunde.o").followers_count).toBe(tundeBefore + 1);
      expect(designerCounts("kiki.adeyemi").following_count).toBe(3);
      // idempotent re-follow must not double-count
      store.setFollow("kiki.adeyemi", "tunde.o", true);
      expect(designerCounts("tunde.o").followers_count).toBe(tundeBefore + 1);

      store.setFollow("kiki.adeyemi", "tunde.o", false);
      expect(designerCounts("tunde.o").followers_count).toBe(tundeBefore);
      expect(designerCounts("kiki.adeyemi").following_count).toBe(2);

      // After the churn, both headers still equal their sheets.
      expect(designerCounts("tunde.o").followers_count).toBe(
        store.followersOf("tunde.o", "kiki.adeyemi").length,
      );
      expect(designerCounts("kiki.adeyemi").following_count).toBe(
        store.followingOf("kiki.adeyemi", "kiki.adeyemi").length,
      );
    });

    it("posts_count mirrors the grid through create AND delete", () => {
      const before = designerCounts("amara.designs").posts_count;
      const post = store.createPost("amara.designs", {
        caption: "Count fixture",
        style_tags: ["test"],
        base_price_cents: null,
        turnaround_days: 7,
        media: [{ url: "/demo/outfit-w00.jpg", alt_text: "Look" }],
      });
      expect(designerCounts("amara.designs").posts_count).toBe(before + 1);
      // The stored-tick era never decremented on delete — derivation does.
      store.deletePost(post.id, "amara.designs");
      expect(designerCounts("amara.designs").posts_count).toBe(before);
      expect(designerCounts("amara.designs").posts_count).toBe(
        store.postsBy("amara.designs", "kiki.adeyemi").length,
      );
    });
  });
});

describe("capture path (two-photo upload, B4 — M-10/M-12)", () => {
  it("QC fixture file names reproduce 422 codes with guidance + pose", () => {
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "fixture-blurry.jpg",
        filenameSide: "side.jpg",
      }),
    ).toThrow(expect.objectContaining({ code: "blurry", status: 422 }));
  });

  it("a side-pose failure names pose=side and keeps its per-pose copy", () => {
    try {
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "fixture-arms_position.jpg",
      });
      expect.unreachable("side QC failure must throw");
    } catch (e) {
      expect(e).toMatchObject({
        code: "arms_position",
        status: 422,
        details: {
          pose: "side",
          guidance: "Let your arms hang relaxed at your sides",
        },
      });
    }
  });

  it("side pose swaps frontality for not_side_profile (capture-qc.md §2)", () => {
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "fixture-not_side_profile.jpg",
      }),
    ).toThrow(
      expect.objectContaining({
        code: "not_side_profile",
        details: expect.objectContaining({ pose: "side" }),
      }),
    );
  });

  it("the estimator's refusal reads as not_measurable on either pose (capture-qc.md §4)", () => {
    for (const [front, side, pose] of [
      ["fixture-not_measurable.jpg", "side.jpg", "front"],
      ["front.jpg", "fixture-not_measurable.jpg", "side"],
    ] as const) {
      expect(() =>
        store.createCaptureSession("kiki.adeyemi", {
          input_height_cm: 168,
          filenameFront: front,
          filenameSide: side,
        }),
      ).toThrow(
        expect.objectContaining({
          code: "not_measurable",
          details: expect.objectContaining({
            pose,
            guidance:
              "We couldn't read your measurements — retake in fitted clothes, arms slightly away, plain background",
          }),
        }),
      );
    }
  });

  it("a fixture the safety check refuses answers refused_unsafe naming its pose, before any QC row", () => {
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "front.jpg",
        filenameSide: "fixture-refused_unsafe-no_body.jpg",
      }),
    ).toThrow(
      expect.objectContaining({
        code: "refused_unsafe",
        status: 422,
        details: expect.objectContaining({ pose: "side" }),
      }),
    );
  });

  it("multi-code fixtures report the FIRST failure by contract table order (pre-checks before pose rows)", () => {
    // capture-qc.md §2: "Multiple failures report the first by the table
    // order above" — undecodable_image (§1 pre-check) outranks no_body.
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "fixture-no_body-undecodable_image.jpg",
        filenameSide: "side.jpg",
      }),
    ).toThrow(expect.objectContaining({ code: "undecodable_image" }));
    // …and the front pose reports before the side pose.
    expect(() =>
      store.createCaptureSession("kiki.adeyemi", {
        input_height_cm: 168,
        filenameFront: "fixture-too_far.jpg",
        filenameSide: "fixture-blurry.jpg",
      }),
    ).toThrow(
      expect.objectContaining({
        code: "too_far",
        details: expect.objectContaining({ pose: "front" }),
      }),
    );
  });

  it("upload → pending_save → save flips complete; retake deletes", () => {
    const session = store.createCaptureSession("kiki.adeyemi", {
      input_height_cm: 168,
      filenameFront: "front.jpg",
      filenameSide: "side.jpg",
    });
    expect(session.status).toBe("pending_save");
    expect(session.measurements.some((m) => (m.confidence ?? 1) < 0.7)).toBe(
      true,
    );
    const saved = store.saveSession(session.id, "kiki.adeyemi");
    expect(saved.status).toBe("complete");
    // double-save is an invalid transition
    expect(() => store.saveSession(session.id, "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "invalid_transition" }),
    );
  });

  it("manual sessions carry no height — input_height_cm is null", () => {
    const session = store.createManualSession("kiki.adeyemi", {
      measurements: [{ name: "waist", value_cm: 78.5 }],
    });
    expect(session.method).toBe("manual");
    expect(session.input_height_cm).toBeNull();
  });
});

describe("ranked pagination (api.md §5 — snapshot cursors)", () => {
  const feedPage = (
    cursor: string | null,
    limit: number,
    actor = "kiki.adeyemi",
    fingerprint = "feed",
  ) =>
    store.rankedPage(
      actor,
      fingerprint,
      () => store.feed(actor),
      cursor,
      limit,
    );

  it("freezes the rank per scroll session — no duplicates or skips mid-scroll", () => {
    const page1 = feedPage(null, 4);
    expect(page1.items).toHaveLength(4);
    expect(page1.next_cursor).not.toBeNull();
    // A followed designer publishes mid-scroll — a fresh rank would lead
    // with it and shift every offset (PR #103 review).
    const fresh = store.createPost("amara.designs", {
      caption: "Mid-scroll drop",
      style_tags: ["ankara"],
      base_price_cents: null,
      turnaround_days: 7,
      media: [{ url: "/demo/outfit-w14.jpg", alt_text: "Fabric drop" }],
    });
    const page2 = feedPage(page1.next_cursor, 4);
    const ids = [...page1.items, ...page2.items].map((p) => p.id);
    expect(new Set(ids).size).toBe(ids.length); // never duplicates
    expect(ids).not.toContain(fresh.id); // new posts land on refresh only
    expect(page2.next_cursor).toBeNull();
    // …and a NEW scroll session (no cursor) does lead with it
    expect(feedPage(null, 4).items[0].id).toBe(fresh.id);
  });

  it("posts deleted mid-scroll drop out without duplicating", () => {
    const page1 = feedPage(null, 2);
    store.deletePost("post-asooke-set", "maisonbisi"); // would be page 2
    const page2 = feedPage(page1.next_cursor, 2);
    const ids = [...page1.items, ...page2.items].map((p) => p.id);
    expect(ids).not.toContain("post-asooke-set");
    expect(new Set(ids).size).toBe(ids.length);
  });

  it("freezes only the RANK — engagement state stays live", () => {
    const page1 = feedPage(null, 4);
    store.setEngagement("post-fabric-drop", "kiki.adeyemi", "like", true);
    const page2 = feedPage(page1.next_cursor, 4);
    expect(page2.items.find((p) => p.id === "post-fabric-drop")?.liked).toBe(
      true,
    );
  });

  it("expired or garbled cursors start a fresh scroll session", () => {
    const garbled = feedPage(
      Buffer.from("rank-nope:4", "utf8").toString("base64url"),
      4,
    );
    expect(garbled.items).toHaveLength(4);
    expect(garbled.items[0].id).toBe(store.feed("kiki.adeyemi")[0].id);
  });

  it("cursors are bound to their actor + query — cross-use starts fresh (PR #103)", () => {
    const page1 = feedPage(null, 2);
    const cursor = page1.next_cursor!;
    // Same cursor presented against another endpoint/filter fingerprint:
    // not honored — a fresh explore snapshot starts at offset 0.
    const crossQuery = store.rankedPage(
      "kiki.adeyemi",
      "explore|||||",
      () => store.explore("kiki.adeyemi"),
      cursor,
      2,
    );
    expect(crossQuery.items[0].id).toBe(store.explore("kiki.adeyemi")[0].id);
    // Same cursor replayed by ANOTHER actor: not honored either — tunde
    // gets his own feed's first page, not kiki's snapshot offsets.
    const crossActor = feedPage(cursor, 2, "tunde.o");
    expect(crossActor.items[0].id).toBe(store.feed("tunde.o")[0].id);
    // …while the minting actor's cursor still resolves its snapshot.
    const page2 = feedPage(cursor, 2);
    const ids = [...page1.items, ...page2.items].map((p) => p.id);
    expect(new Set(ids).size).toBe(ids.length);
  });

  it("active snapshots survive heavy first-page traffic (no FIFO eviction)", () => {
    const page1 = feedPage(null, 2);
    // 150 other scroll sessions begin before this cursor is consumed —
    // size-based eviction used to invalidate it (PR #103 review).
    for (let i = 0; i < 150; i++) feedPage(null, 2, "tunde.o");
    const page2 = feedPage(page1.next_cursor, 2);
    const ids = [...page1.items, ...page2.items].map((p) => p.id);
    expect(new Set(ids).size).toBe(ids.length); // continued, not restarted
    expect(ids).toHaveLength(4);
  });
});

describe("session exports (F2-9 / PLAT-004)", () => {
  it("csv export inlines a header + one row per measurement", () => {
    const { url, format } = store.sessionExport(
      "sess-manual-tape",
      "kiki.adeyemi",
      "csv",
    );
    expect(format).toBe("csv");
    expect(url).toMatch(/^data:text\/csv;base64,/);
    const body = Buffer.from(url.split(",")[1], "base64").toString("utf8");
    const lines = body.split("\n");
    expect(lines[0]).toBe("name,value_cm,source,confidence");
    expect(lines).toHaveLength(1 + 9); // header + the tape session's 9 values (hip, C24)
    expect(body).toContain("shoulder,42.2,");
  });

  it("pdf export is a real PDF carrying the measurement lines", () => {
    const { url, format } = store.sessionExport(
      "sess-recent-scan",
      "kiki.adeyemi",
      "pdf",
    );
    expect(format).toBe("pdf");
    expect(url).toMatch(/^data:application\/pdf;base64,/);
    const body = Buffer.from(url.split(",")[1], "base64").toString("utf8");
    expect(body.startsWith("%PDF-1.4")).toBe(true);
    expect(body).toContain("shoulder: 42.5 cm");
    expect(body.trimEnd().endsWith("%%EOF")).toBe(true);
  });

  it("pdf export paginates large sessions — no rows fall off the page (PR #103)", () => {
    // Grow the session well past one page's 36 lines via append-only
    // corrections (the API accepts unbounded entries).
    store.appendCorrections(
      "sess-recent-scan",
      "kiki.adeyemi",
      Array.from({ length: 60 }, (_, i) => ({
        name: `correction_${i}`,
        value_cm: 40 + i / 10,
      })),
    );
    const { url } = store.sessionExport(
      "sess-recent-scan",
      "kiki.adeyemi",
      "pdf",
    );
    const body = Buffer.from(url.split(",")[1], "base64").toString("utf8");
    // 4 header lines + 77 measurements (17 scan + 60 corrections) → 3
    // pages at 36 lines/page.
    expect(body).toContain("/Count 3");
    // first and LAST rows are both present in the page streams
    expect(body).toContain("shoulder: 42.5 cm");
    expect(body).toContain("correction_59:");
  });

  it("exports are tenant-scoped: another user's session reads not_found", () => {
    expect(() =>
      store.sessionExport("sess-recent-scan", "tunde.o", "csv"),
    ).toThrow(expect.objectContaining({ code: "not_found", status: 404 }));
  });
});

describe("designer KYC gate + payout scripting", () => {
  it("pre-KYC designers can post but their posts serve post_unavailable", () => {
    store.enableDesigner("kiki.adeyemi", "Kiki Studio");
    const post = store.createPost("kiki.adeyemi", {
      caption: "First look",
      style_tags: ["test"],
      base_price_cents: null,
      turnaround_days: 7,
      media: [{ url: "/demo/outfit-w00.jpg", alt_text: "Look" }],
    });
    expect(post.id).toBeTruthy();
    expect(() =>
      store.createRequest("tunde.o", post.id, {
        session_id: "sess-recent-scan",
        delivery: {
          recipient_name: "T",
          phone: "1",
          line1: "x",
          city: "Lagos",
          state: "Lagos",
          country: "NG",
        },
      }),
    ).toThrow(
      expect.objectContaining({ code: "post_unavailable", status: 409 }),
    );
  });

  it("scripts Paystack resolution: resolved name / mismatch / lapse", () => {
    store.enableDesigner("kiki.adeyemi", "Kiki Studio");
    const resolved = store.resolveBank("kiki.adeyemi", "058", "0123456789");
    expect(resolved.account_name).toBe("KIKI ADEYEMI");
    expect(() =>
      store.resolveBank("kiki.adeyemi", "058", "0012345678"),
    ).toThrow(expect.objectContaining({ code: "bank_resolution_failed" }));
    const lapsed = store.attachPayoutAccount(
      "kiki.adeyemi",
      "058",
      "9999999999",
    );
    expect(lapsed.kyc_state).toBe("lapsed");
    const verified = store.attachPayoutAccount(
      "kiki.adeyemi",
      "058",
      "0123456789",
    );
    expect(verified.kyc_state).toBe("verified");
    expect(store.me("kiki.adeyemi").designer.kyc_complete).toBe(true);
  });

  it("attach stores the bank display name, never the code (audit #10)", () => {
    store.enableDesigner("kiki.adeyemi", "Kiki Studio");
    const attached = store.attachPayoutAccount(
      "kiki.adeyemi",
      "058",
      "0123454521",
    );
    // Every payout surface (B8 verified, B9, settings) renders bank_name —
    // "GTBank ••• 4521", not "058 ••• 4521" (Figma 210:3 / 269:10345).
    expect(attached.bank_name).toBe("GTBank");
    expect(attached.account_last4).toBe("4521");
    expect(
      store.attachPayoutAccount("kiki.adeyemi", "033", "0123456789").bank_name,
    ).toBe("UBA");
  });

  it("allows requote while quoted without a transition", () => {
    const requoted = store.quote(
      "req-apr-1033",
      "amara.designs",
      4_200_000,
      "2026-08-15",
    );
    expect(requoted.status).toBe("quoted");
    expect(requoted.quote_cents).toBe(4_200_000);
  });

  it("customer cancel is legal from requested/quoted only", () => {
    expect(store.cancel("req-apr-1031", "kiki.adeyemi").status).toBe(
      "cancelled",
    );
    expect(() => store.cancel("req-apr-1042", "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "invalid_transition" }),
    );
  });
});

describe("notification prefs + moderation gate + thread auto-reply", () => {
  it("drops notifications the recipient's prefs disable", () => {
    store.updateMe("kiki.adeyemi", { notification_prefs: { quotes: false } });
    const before = store.notificationsFor("kiki.adeyemi").length;
    store.quote("req-apr-1031", "tunde.o", 6_000_000, "2026-08-20");
    expect(store.notificationsFor("kiki.adeyemi").length).toBe(before);
  });

  it("moderation queue is staff-only (kiki yes, tunde no)", () => {
    expect(store.moderationQueue("kiki.adeyemi").length).toBeGreaterThan(0);
    expect(() => store.moderationQueue("tunde.o")).toThrow(
      expect.objectContaining({ code: "forbidden", status: 403 }),
    );
  });

  it("queue seeds the Figma narrative: open rows lead, the answered audit row trails, dismissals stay listed", () => {
    const queue = store.moderationQueue("kiki.adeyemi");
    expect(queue.length).toBe(4);
    expect(queue.filter((r) => r.status === "open").length).toBe(3);
    // Open rows lead; the actioned exemplar (audit trail) trails.
    const actioned = queue[queue.length - 1];
    expect(actioned.status).toBe("actioned");
    expect(actioned.actioned_by?.username).toBe("mod.sarah");
    expect(actioned.action).toBe("hide_post");
    expect(actioned.actioned_at).toBeTruthy();
    // The reported look carries its author, thumb and report count.
    const postReport = queue.find((r) => r.subject_kind === "post")!;
    expect(postReport.subject_preview.author_username).toBe("tunde.o");
    expect(postReport.subject_preview.thumb_url).toMatch(/^\/demo\//);
    expect(postReport.report_count).toBe(3);
    // Acting writes the audit fields; a dismissed row moves to the answered side.
    const acted = store.actOnReport("rep-2", "kiki.adeyemi", "hide_post");
    expect(acted.actioned_by?.username).toBe("kiki.adeyemi");
    expect(acted.action).toBe("hide_post");
    store.actOnReport("rep-1", "kiki.adeyemi", "dismiss");
    const after = store.moderationQueue("kiki.adeyemi");
    expect(after.find((r) => r.id === "rep-1")?.status).toBe("dismissed");
    expect(after.find((r) => r.id === "rep-2")?.status).toBe("actioned");
    expect(after.filter((r) => r.status === "open").length).toBe(1);
  });

  it("a staff decision tells the reporter, as Report Sent promised", () => {
    const filed = store.fileReport(
      "kiki.adeyemi",
      "post",
      "post-ankara-gown",
      "spam",
    );
    const before = store
      .notificationsFor("kiki.adeyemi")
      .filter((n) => n.kind === "report_update");
    expect(before).toHaveLength(0);
    // A second reporter joins the same open row; both hear the decision.
    store.fileReport("ada.eze", "post", "post-ankara-gown", "spam");
    store.actOnReport(filed.id, "mod.sarah", "dismiss");
    for (const who of ["kiki.adeyemi", "ada.eze"]) {
      const told = store
        .notificationsFor(who)
        .filter((n) => n.kind === "report_update");
      expect(told).toHaveLength(1);
      expect(told[0].text).toBe("The post you reported broke no rules");
      expect(told[0].actor).toBeNull();
    }
  });

  it("acting twice on one report is already_actioned", () => {
    store.actOnReport("rep-4", "kiki.adeyemi", "dismiss");
    expect(() => store.actOnReport("rep-4", "kiki.adeyemi", "dismiss")).toThrow(
      expect.objectContaining({ code: "already_actioned", status: 409 }),
    );
  });

  it("a second report joins the open row; the same reporter twice is one report", () => {
    const first = store.fileReport(
      "kiki.adeyemi",
      "post",
      "post-ankara-gown",
      "spam",
    );
    expect(first.report_count).toBe(1);
    const same = store.fileReport(
      "kiki.adeyemi",
      "post",
      "post-ankara-gown",
      "spam",
    );
    expect(same.id).toBe(first.id);
    expect(same.report_count).toBe(1);
    const second = store.fileReport(
      "tunde.o",
      "post",
      "post-ankara-gown",
      "harassment",
    );
    expect(second.id).toBe(first.id);
    expect(second.report_count).toBe(2);
  });

  it("only the owner reads a held post's review", () => {
    expect(store.reviewStatus("kiki.adeyemi", "post-review-1").step).toBe(2);
    expect(() => store.reviewStatus("tunde.o", "post-review-1")).toThrow(
      expect.objectContaining({ code: "forbidden", status: 403 }),
    );
    expect(() => store.reviewStatus("kiki.adeyemi", "post-none")).toThrow(
      expect.objectContaining({ code: "not_found", status: 404 }),
    );
  });

  it("scripts one counterparty auto-reply per thread (MI-17)", () => {
    const before = store.messagesFor("req-apr-1042", "kiki.adeyemi").length;
    store.addMessage("req-apr-1042", "kiki.adeyemi", "Any progress?", null);
    const after = store.messagesFor("req-apr-1042", "kiki.adeyemi");
    expect(after.length).toBe(before + 2); // sent + scripted reply
    expect(after[after.length - 1].author_id).toBe("des-amara");
    store.addMessage("req-apr-1042", "kiki.adeyemi", "Hello again", null);
    expect(store.messagesFor("req-apr-1042", "kiki.adeyemi").length).toBe(
      before + 3, // no second auto-reply
    );
  });

  it("an order thread message carries photos and replies to one of the same thread", () => {
    const a = store.uploadMedia("aGk=", "image/jpeg");
    const b = store.uploadMedia("aGk=", "image/jpeg");
    const first = store.addMessage(
      "req-apr-1042",
      "kiki.adeyemi",
      "See",
      null,
      {
        mediaIds: [a.id, b.id],
      },
    );
    expect(first.attachments?.map((p) => p.id)).toEqual([a.id, b.id]);
    expect(first.image_url).toBe(a.url);
    // Photos alone, each once, at most ten, and only ones that were uploaded.
    expect(
      store.addMessage("req-apr-1042", "kiki.adeyemi", "", null, {
        mediaIds: [b.id],
      }).body,
    ).toBe("");
    expect(() =>
      store.addMessage("req-apr-1042", "kiki.adeyemi", "", null, {
        mediaIds: [a.id, a.id],
      }),
    ).toThrow(expect.objectContaining({ status: 422 }));
    expect(() =>
      store.addMessage("req-apr-1042", "kiki.adeyemi", "", null),
    ).toThrow(expect.objectContaining({ status: 422 }));
    const reply = store.addMessage(
      "req-apr-1042",
      "kiki.adeyemi",
      "Thanks",
      null,
      { replyToId: first.id },
    );
    expect(reply.reply_to).toMatchObject({
      id: first.id,
      kind: "image",
      preview: "See",
    });
    expect(reply.reply_to?.sender?.username).toBe("kiki.adeyemi");
    expect(() =>
      store.addMessage("req-apr-1042", "kiki.adeyemi", "x", null, {
        replyToId: "msg-elsewhere",
      }),
    ).toThrow(expect.objectContaining({ status: 422 }));
  });

  it("exports data + flags deletion_pending", () => {
    const exported = store.exportData("kiki.adeyemi");
    expect(exported.sessions).toBeTruthy();
    expect(store.requestDeletion("kiki.adeyemi").deletion_state).toBe(
      "deletion_pending",
    );
  });
});

describe("blocked accounts (GET /blocks)", () => {
  it("lists the caller's blocks newest first and drops an unblock", () => {
    const [me, a, b] = store.accounts;
    store.setBlock(me.username, a.username, true);
    store.setBlock(me.username, b.username, true);
    store.setBlock(b.username, me.username, true);
    const rows = store.blockedBy(me.username);
    expect(rows.map((r) => r.account.username).sort()).toEqual(
      [a.username, b.username].sort(),
    );
    expect(rows[0].blocked_at >= rows[1].blocked_at).toBe(true);
    store.setBlock(me.username, a.username, false);
    expect(store.blockedBy(me.username).map((r) => r.account.username)).toEqual(
      [b.username],
    );
    expect(store.blockedBy(b.username).map((r) => r.account.username)).toEqual([
      me.username,
    ]);
  });
});

describe("a block, as the API answers it", () => {
  const staff = () => store.accounts.find((a) => a.is_staff)!.username;

  it("hides the pair from each other's feeds, Explore, looks, comments and profile, and an unblock restores them", () => {
    const viewer = store.accounts.find((a) => a.is_staff)!.username;
    const look = store.forYou(viewer)[0]!;
    const author = look.designer.username;
    const commented = store.posts.find((p) =>
      store.commentsFor(p.id).some((c) => c.author.username !== viewer),
    )!;
    const commenter = store
      .commentsFor(commented.id)
      .find((c) => c.author.username !== viewer)!.author.username;
    // Read before the block, so an absence later is the block.
    expect(
      store.forYou(viewer).some((p) => p.designer.username === author),
    ).toBe(true);
    expect(
      store.explore(viewer).some((p) => p.designer.username === author),
    ).toBe(true);

    store.setBlock(viewer, author, true);
    store.setBlock(viewer, commenter, true);
    expect(
      store.forYou(viewer).some((p) => p.designer.username === author),
    ).toBe(false);
    expect(store.feed(viewer).some((p) => p.designer.username === author)).toBe(
      false,
    );
    expect(
      store.explore(viewer).some((p) => p.designer.username === author),
    ).toBe(false);
    expect(() => store.post(look.id, viewer)).toThrow(MockApiError);
    expect(() => store.profileFor(author, viewer)).toThrow(MockApiError);
    expect(() => store.postsBy(author, viewer)).toThrow(MockApiError);
    expect(
      store
        .commentsFor(commented.id, viewer)
        .some((c) => c.author.username === commenter),
    ).toBe(false);
    // Both ways: the blocked account no longer sees the blocker either.
    expect(store.blockedEither(author, viewer)).toBe(true);

    store.setBlock(viewer, author, false);
    expect(
      store.forYou(viewer).some((p) => p.designer.username === author),
    ).toBe(true);
    expect(store.profileFor(author, viewer).viewer_is_self).toBe(false);
  });

  it("files one staff row naming who blocked whom and from where; the blocked account is told nothing", () => {
    const me = staff();
    const look = store.posts[0]!;
    const other = store.accounts.find(
      (a) => a.username === look.designer.username,
    )!;
    const before = store.notificationsFor(other.username).length;
    store.setBlock(me, other.username, true, {
      from_kind: "post",
      from_id: look.id,
    });
    // The same block again, or a re-block while the row is open, adds nothing.
    store.setBlock(me, other.username, true, {
      from_kind: "post",
      from_id: look.id,
    });
    store.setBlock(me, other.username, false);
    store.setBlock(me, other.username, true);
    const rows = store
      .moderationQueue(me)
      .filter((r) => r.reason === "blocked" && r.subject_id === other.id);
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      subject_kind: "account",
      reporter: { username: me },
      detail: `Blocked from post ${look.id}`,
      status: "open",
    });
    expect(store.notificationsFor(other.username)).toHaveLength(before);
  });

  it("a blocked designer leaves the suggestions, the designer search and the sponsored slot, as the API answers", () => {
    const viewer = "kiki.adeyemi";
    const sponsored = () =>
      store.forYou(viewer).find((p) => p.id === sponsoredPostId(store, viewer));
    const ad = sponsored();
    expect(ad).toBeDefined();
    const target = ad!.designer.username;
    const designer = store.designerByUsername(target)!;
    expect(store.suggestedDesigners(viewer).map((u) => u.username)).toContain(
      target,
    );
    expect(
      store
        .searchDesigners(designer.display_name, viewer)
        .map((u) => u.username),
    ).toContain(target);

    store.setBlock(viewer, target, true);
    expect(
      store.suggestedDesigners(viewer).map((u) => u.username),
    ).not.toContain(target);
    expect(
      store
        .searchDesigners(designer.display_name, viewer)
        .map((u) => u.username),
    ).not.toContain(target);
    expect(store.forYou(viewer).map((p) => p.designer.username)).not.toContain(
      target,
    );

    store.setBlock(viewer, target, false);
    expect(store.suggestedDesigners(viewer).map((u) => u.username)).toContain(
      target,
    );
  });

  it("a block drops the follow both ways, as the API does", () => {
    const viewer = "kiki.adeyemi";
    const followed = store.designers.find((d) =>
      store.follows.has(`${store.accountByUsername(viewer).id}:${d.username}`),
    )!;
    expect(followed).toBeDefined();
    store.setBlock(viewer, followed.username, true);
    store.setBlock(viewer, followed.username, false);
    expect(
      store.follows.has(
        `${store.accountByUsername(viewer).id}:${followed.username}`,
      ),
    ).toBe(false);
  });

  it("a source that is not the blocked account's own content says only Blocked", () => {
    const me = staff();
    const look = store.posts[0]!;
    const someoneElse = store.accounts.find(
      (a) => !a.is_staff && a.username !== look.designer.username,
    )!;
    store.setBlock(me, someoneElse.username, true, {
      from_kind: "post",
      from_id: look.id,
    });
    const row = store
      .moderationQueue(me)
      .find((r) => r.reason === "blocked" && r.subject_id === someoneElse.id);
    expect(row?.detail).toBe("Blocked");
  });

  it("a report never joins a block's staff row, so dismissing the block leaves the report open", () => {
    const me = staff();
    const [other, reporter] = store.accounts.filter(
      (x) => !x.is_staff && x.username !== me,
    );
    store.setBlock(me, other!.username, true, null);
    store.fileReport(reporter!.username, "account", other!.id, "harassment");
    const rows = store
      .moderationQueue(me)
      .filter((r) => r.status === "open" && r.subject_id === other!.id);
    expect(rows.map((r) => r.reason).sort()).toEqual(["blocked", "harassment"]);
    const before = store
      .notificationsFor(reporter!.username)
      .filter((n) => n.kind === "report_update").length;
    store.actOnReport(
      rows.find((r) => r.reason === "blocked")!.id,
      me,
      "dismiss",
    );
    expect(
      store
        .moderationQueue(me)
        .filter((r) => r.status === "open" && r.subject_id === other!.id)
        .map((r) => r.reason),
    ).toEqual(["harassment"]);
    expect(
      store
        .notificationsFor(reporter!.username)
        .filter((n) => n.kind === "report_update"),
    ).toHaveLength(before);
  });

  it("a block with no source the queue can name says only Blocked", () => {
    const me = staff();
    const [a, b] = store.accounts.filter((x) => !x.is_staff);
    store.setBlock(me, a!.username, true, {
      from_kind: "nonsense",
      from_id: "x",
    });
    store.setBlock(me, b!.username, true, null);
    const details = store
      .moderationQueue(me)
      .filter((r) => r.reason === "blocked")
      .map((r) => r.detail);
    expect(details).toEqual(["Blocked", "Blocked"]);
  });
});

describe("a block on someone another mock store seeds", () => {
  it("stands, lists in Blocked Accounts and lifts, though the main store has no account for them", () => {
    const me = store.accounts.find((a) => a.is_staff)!.username;
    const host = {
      id: "acc-atelier.zainab",
      username: "atelier.zainab",
      display_name: "atelier.zainab",
      avatar_url: null,
    };
    expect(() => store.setBlock(me, host.username, true)).toThrow(MockApiError);
    store.setBlock(
      me,
      host.username,
      true,
      { from_kind: "live", from_id: "live-1" },
      host,
    );
    expect(store.blockedEither(me, host.username)).toBe(true);
    expect(store.blockedBy(me).map((r) => r.account.username)).toContain(
      host.username,
    );
    expect(
      store.moderationQueue(me).find((r) => r.subject_id === host.id)?.detail,
    ).toBe("Blocked from live live-1");
    store.setBlock(me, host.username, false);
    expect(store.blockedEither(me, host.username)).toBe(false);
  });
});

describe("post price currency (C37, C72)", () => {
  const look = {
    caption: "Priced look",
    style_tags: ["test"],
    turnaround_days: 7,
    media: [{ url: "/demo/outfit-w00.jpg", alt_text: "Look" }],
  };

  it("keeps the currency the composer sends", () => {
    const post = store.createPost("amara.designs", {
      ...look,
      base_price_cents: 8_500,
      currency: "gbp",
    });
    expect(post.currency).toBe("GBP");
    expect(post.base_price_cents).toBe(8_500);
  });

  it("refuses a price in no known currency, assuming none", () => {
    for (const currency of ["", "XXX"]) {
      expect(() =>
        store.createPost("amara.designs", {
          ...look,
          base_price_cents: 8_500,
          currency,
        }),
      ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    }
  });

  it("a bare price is in the profile country's currency, refused without one", () => {
    const post = store.createPost("amara.designs", {
      ...look,
      base_price_cents: 8_500,
    });
    expect(post.currency).toBe("NGN");
    store.accountByUsername("amara.designs").profile_location = null;
    expect(() =>
      store.createPost("amara.designs", { ...look, base_price_cents: 8_500 }),
    ).toThrow(expect.objectContaining({ code: "price_currency_missing" }));
  });

  it("a post with no price carries no currency", () => {
    const post = store.createPost("amara.designs", {
      ...look,
      base_price_cents: null,
      currency: "NGN",
    });
    expect(post.currency).toBe("");
  });
});

describe("staff actions on chat reports refuse what the API refuses", () => {
  const staffName = () => store.accounts.find((a) => a.is_staff)!.username;
  const convOf = (kind: "direct" | "group") =>
    store.chat.conversations.find(
      (c) =>
        c.kind === kind &&
        store.chat.messages.some(
          (m) => m.conversation_id === c.id && m.kind !== "system",
        ),
    )!;
  const lines = (conv: string) =>
    store.chat.messages.filter(
      (m) => m.conversation_id === conv && m.kind !== "system" && !m.deleted,
    );

  it("a conversation report holds the chat's lines and its kind", () => {
    const group = convOf("group");
    const r = store.fileReport(
      "kiki.adeyemi",
      "conversation",
      group.id,
      "harassment",
    );
    expect(r.preview?.conversation_kind).toBe("group");
    expect(r.preview?.messages?.length).toBeGreaterThan(0);
    expect(r.preview?.messages?.map((m) => m.id)).toEqual(
      lines(group.id)
        .filter((m) => m.visible_at <= Date.now())
        .sort((a, b) => a.created_at - b.created_at)
        .slice(-20)
        .map((m) => m.id),
    );
  });

  it("remove_member on a one-to-one chat is refused", () => {
    const direct = convOf("direct");
    const other = direct.members.find((m) => m.username !== "kiki.adeyemi")!;
    const r = store.fileReport(
      "kiki.adeyemi",
      "conversation",
      direct.id,
      "harassment",
    );
    expect(() =>
      store.actOnReport(r.id, staffName(), "remove_member", {
        account: other.username,
      }),
    ).toThrow(MockApiError);
    expect(
      store.moderationQueue(staffName()).find((x) => x.id === r.id)?.status,
    ).toBe("open");
  });

  it("remove_message takes only lines the report holds", () => {
    const group = convOf("group");
    const r = store.fileReport(
      "kiki.adeyemi",
      "conversation",
      group.id,
      "harassment",
    );
    const heldIds = r.preview!.messages!.map((m) => m.id);
    const outside = store.chat.messages.find(
      (m) => m.conversation_id !== group.id && !m.deleted,
    )!;
    expect(() =>
      store.actOnReport(r.id, staffName(), "remove_message", {
        message_ids: [heldIds[0]!, outside.id],
      }),
    ).toThrow(MockApiError);
    expect(outside.deleted).toBe(false);
    expect(store.chat.messages.find((m) => m.id === heldIds[0])!.deleted).toBe(
      false,
    );
    const done = store.actOnReport(r.id, staffName(), "remove_message", {
      message_ids: [heldIds[0]!],
    });
    expect(done.action).toBe("remove_message");
    expect(store.chat.messages.find((m) => m.id === heldIds[0])!.deleted).toBe(
      true,
    );
  });

  it("a member staff act on must be in the reported chat", () => {
    const group = convOf("group");
    const r = store.fileReport(
      "kiki.adeyemi",
      "conversation",
      group.id,
      "harassment",
    );
    const stranger = store.accounts.find(
      (a) => !group.members.some((m) => m.username === a.username),
    )!;
    expect(() =>
      store.actOnReport(r.id, staffName(), "suspend_account", {
        account: stranger.username,
      }),
    ).toThrow(MockApiError);
    const member = group.members.find((m) => m.username !== "kiki.adeyemi")!;
    expect(
      store.actOnReport(r.id, staffName(), "remove_member", {
        account: member.username,
      }).action,
    ).toBe("remove_member");
  });

  it("End Live Stream does not apply to a live stream chat comment", () => {
    const r = store.fileReport(
      "kiki.adeyemi",
      "live",
      "live_comment:lc-1",
      "harassment",
    );
    expect(() => store.actOnReport(r.id, staffName(), "cut_live")).toThrow(
      MockApiError,
    );
    expect(store.actOnReport(r.id, staffName(), "hide_post").action).toBe(
      "hide_post",
    );
  });
});

describe("payment held until delivery and reviews (R48)", () => {
  it("a dispute freezes the held payment and the shopper cannot release it", () => {
    const before = store.earnings("amara.designs");
    expect(before.pending_cents).toBe(4_050_000);
    store.dispute("req-apr-1042", "kiki.adeyemi", "size_wrong");
    const frozen = store.earnings("amara.designs");
    expect(frozen.pending_cents).toBe(0);
    expect(frozen.frozen_cents).toBe(4_050_000);
    expect(frozen.transactions[0]?.kind).toBe("escrow_frozen");
    expect(() => store.confirmDelivery("req-apr-1042", "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "under_dispute" }),
    );
  });

  it("a shipped order reads when it releases itself", () => {
    store.setStatus("req-apr-1042", "amara.designs", "shipped");
    const order = store.order("req-apr-1042", "kiki.adeyemi");
    expect(order.auto_release_at).not.toBeNull();
    const days =
      (new Date(order.auto_release_at!).getTime() - Date.now()) / 86_400_000;
    expect(days).toBeGreaterThan(13.9);
    expect(days).toBeLessThanOrEqual(14);
  });

  it("only the shopper of a delivered order reviews it, once", () => {
    const review = (rating: number, body = "Perfect fit") =>
      store.createReview("req-apr-1058", "kiki.adeyemi", { rating, body });
    expect(() => review(0)).toThrow(
      expect.objectContaining({ code: "validation_failed" }),
    );
    expect(() => review(6)).toThrow(
      expect.objectContaining({ code: "validation_failed" }),
    );
    expect(() => review(5, "  ")).toThrow(
      expect.objectContaining({ code: "validation_failed" }),
    );
    expect(() =>
      store.createReview("req-apr-1058", "amara.designs", {
        rating: 5,
        body: "x",
      }),
    ).toThrow(expect.objectContaining({ status: 404 }));
    expect(() =>
      store.createReview("req-apr-1042", "kiki.adeyemi", {
        rating: 5,
        body: "x",
      }),
    ).toThrow(expect.objectContaining({ code: "not_delivered" }));
    const made = review(4);
    expect(made).toMatchObject({ rating: 4, mine: true, can_reply: false });
    expect(() => review(5)).toThrow(
      expect.objectContaining({ code: "already_reviewed" }),
    );
    expect(store.order("req-apr-1058", "kiki.adeyemi").reviewed).toBe(true);
  });

  it("the designer replies once, and the profile and the look show the rating", () => {
    const made = store.createReview("req-apr-1058", "kiki.adeyemi", {
      rating: 3,
      body: "Good, a little late",
    });
    expect(() =>
      store.replyToReview(made.id, "kiki.adeyemi", "Thanks"),
    ).toThrow(expect.objectContaining({ status: 404 }));
    const replied = store.replyToReview(made.id, "maisonbisi", "Sorry!");
    expect(replied.reply?.body).toBe("Sorry!");
    expect(() => store.replyToReview(made.id, "maisonbisi", "Again")).toThrow(
      expect.objectContaining({ code: "already_replied" }),
    );
    const profile = store.reviewsOf({ designer: "maisonbisi" }, "tunde.o");
    expect(profile.summary.count).toBe(3);
    expect(profile.summary.average).toBe(4);
    expect(profile.items[0]?.can_reply).toBe(false);
    const own = store.reviewsOf({ designer: "maisonbisi" }, "maisonbisi");
    expect(own.items.some((r) => r.can_reply)).toBe(true);
    const look = store.reviewsOf({ post: "post-asooke-set" }, "tunde.o");
    expect(look.summary.count).toBe(1);
  });

  it("a report hides a review from every list and drops the rating", () => {
    const report = store.fileReport("tunde.o", "review", "rev-seed-1", "spam");
    expect(report.subject_preview.text).toContain("The fit was perfect");
    expect(() =>
      store.fileReport("amara.designs", "review", "rev-seed-1", "spam"),
    ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    store.hideReview("rev-seed-1");
    const page = store.reviewsOf({ designer: "maisonbisi" }, "tunde.o");
    expect(page.summary.count).toBe(1);
    expect(page.items.map((r) => r.id)).toEqual(["rev-seed-2"]);
  });
});

describe("staff settle disputes (R48)", () => {
  const staff = () => store.accounts.find((a) => a.is_staff)!.username;

  it("lists the disputed orders for staff only", () => {
    expect(() => store.disputedOrders("amara.designs")).toThrow(
      expect.objectContaining({ status: 403 }),
    );
    const list = store.disputedOrders(staff());
    expect(list.map((d) => d.order_number)).toContain("APR-1018");
    expect(list[0]?.amount_cents).toBeGreaterThan(0);
  });

  it("release pays the designer, refund returns it, partial splits it", () => {
    const id = "req-apr-1018";
    expect(() =>
      store.resolveDispute(id, "amara.designs", "delivered"),
    ).toThrow(expect.objectContaining({ status: 403 }));
    for (const bad of [0, -5, 3_000_000, 4_000_000]) {
      expect(() =>
        store.resolveDispute(id, staff(), "partial_refund", bad),
      ).toThrow(expect.objectContaining({ code: "validation_failed" }));
    }
    expect(() => store.resolveDispute(id, staff(), "delivered", 100)).toThrow(
      expect.objectContaining({ code: "validation_failed" }),
    );
    const done = store.resolveDispute(id, staff(), "partial_refund", 1_000_000);
    expect(done.status).toBe("delivered");
    expect(done.payment).toMatchObject({
      state: "released",
      refunded_cents: 1_000_000,
      platform_fee_cents: 200_000,
    });
    expect(store.disputedOrders(staff()).map((d) => d.order_id)).not.toContain(
      id,
    );
    expect(() => store.resolveDispute(id, staff(), "refunded")).toThrow(
      expect.objectContaining({ code: "invalid_transition" }),
    );
  });

  it("a full refund marks the payment refunded", () => {
    const done = store.resolveDispute("req-apr-1018", staff(), "refunded");
    expect(done.status).toBe("refunded");
    expect(done.payment?.state).toBe("refunded");
  });
});

describe("staff resolve money outcomes", () => {
  const staff = () => store.accounts.find((a) => a.is_staff)!.username;

  it("lists unresolved outcomes for staff only, longest waiting first", () => {
    expect(() => store.money.list("amara.designs")).toThrow(
      expect.objectContaining({ status: 403 }),
    );
    const list = store.money.list(staff());
    expect(list.length).toBeGreaterThan(0);
    const times = list.map((r) => r.created_at);
    expect(times).toEqual([...times].sort());
  });

  it("resolve needs a note, closes the row once, and denies non-staff", () => {
    const id = store.money.list(staff())[0].id;
    expect(() => store.money.resolve(id, "amara.designs", "x")).toThrow(
      expect.objectContaining({ status: 403 }),
    );
    for (const bad of ["", "   ", "x".repeat(501)]) {
      expect(() => store.money.resolve(id, staff(), bad)).toThrow(
        expect.objectContaining({ code: "validation_failed" }),
      );
    }
    expect(() => store.money.resolve("nope", staff(), "ok")).toThrow(
      expect.objectContaining({ status: 404 }),
    );
    const done = store.money.resolve(id, staff(), " settled ");
    expect(done.resolved_note).toBe("settled");
    expect(done.resolved_at).not.toBeNull();
    expect(store.money.list(staff()).map((r) => r.id)).not.toContain(id);
    expect(() => store.money.resolve(id, staff(), "again")).toThrow(
      expect.objectContaining({ code: "already_resolved" }),
    );
  });
});

describe("staff read and write a disputed order", () => {
  const staff = () => store.accounts.find((a) => a.is_staff)!.username;
  const id = "req-apr-1018";

  it("reads the order with its snapshot and the thread, staff only, and keeps each read", () => {
    for (const read of [
      () => store.staffOrder(id, "amara.designs"),
      () => store.staffMessages(id, "amara.designs"),
      () => store.staffPostMessage(id, "amara.designs", "hi"),
    ]) {
      expect(read).toThrow(expect.objectContaining({ status: 403 }));
    }
    expect(store.staffReads).toHaveLength(0);
    const order = store.staffOrder(id, staff());
    expect(order.id).toBe(id);
    expect(order.snapshot.values.measurements.length).toBeGreaterThan(0);
    store.staffMessages(id, staff());
    expect(store.staffReads.map((r) => r.action)).toEqual([
      "read_order",
      "read_thread",
    ]);
  });

  it("an order with no dispute is not found", () => {
    const plain = store.orders.find(
      (o) => o.status !== "disputed" && !o.dispute,
    )!;
    expect(() => store.staffOrder(plain.id, staff())).toThrow(
      expect.objectContaining({ status: 404 }),
    );
    expect(() => store.staffMessages("nope", staff())).toThrow(
      expect.objectContaining({ status: 404 }),
    );
  });

  it("support's message joins the thread marked as support's and tells both parties", () => {
    for (const bad of ["", "   ", "x".repeat(1001)]) {
      expect(() => store.staffPostMessage(id, staff(), bad)).toThrow(
        expect.objectContaining({ code: "validation_failed" }),
      );
    }
    const before = store.notifications.length;
    const sent = store.staffPostMessage(id, staff(), " Looking at it ");
    expect(sent).toMatchObject({
      author_id: "support",
      staff: true,
      body: "Looking at it",
    });
    expect(store.notifications.length).toBe(before + 2);
    expect(store.staffReads.at(-1)?.action).toBe("post_thread");
    expect(store.staffMessages(id, staff()).at(-1)?.id).toBe(sent.id);
  });

  it("a settled dispute can be read, not written into", () => {
    store.resolveDispute(id, staff(), "delivered");
    expect(store.staffOrder(id, staff()).status).toBe("delivered");
    expect(() => store.staffPostMessage(id, staff(), "late")).toThrow(
      expect.objectContaining({ code: "dispute_closed" }),
    );
  });
});

describe("overdue refund and paused designers (#395)", () => {
  const staff = () => store.accounts.find((a) => a.is_staff)!.username;

  it("seeds one in-progress order past due_at+14 with the refund open", () => {
    const open = store.orders.filter((o) => o.refund_open);
    expect(open.map((o) => o.id)).toEqual(["req-apr-1027"]);
    expect(open[0].status).toBe("in_progress");
    expect(new Date(open[0].due_at ?? "").getTime()).toBeLessThan(
      Date.now() - 14 * 24 * 3_600_000,
    );
  });

  it("the shopper's overdue refund opens a dispute and closes the refund window", () => {
    const order = store.dispute("req-apr-1027", "kiki.adeyemi", "overdue");
    expect(order.status).toBe("disputed");
    expect(order.refund_open).toBe(false);
  });

  it("an overdue refund is refused while the order is not 14 days late", () => {
    expect(() =>
      store.dispute("req-apr-1042", "kiki.adeyemi", "overdue"),
    ).toThrow(expect.objectContaining({ code: "refund_not_open" }));
  });

  it("only the shopper can ask for the overdue refund", () => {
    expect(() => store.dispute("req-apr-1027", "tunde.o", "overdue")).toThrow(
      expect.objectContaining({ code: "refund_not_open" }),
    );
  });

  it("a paused designer's posts take no new requests until staff clear it", () => {
    const post = store.posts.find(
      (p) => p.designer.username === "amara.designs",
    )!;
    const session = store.sessionsFor("kiki.adeyemi")[0];
    const input = {
      session_id: session.id,
      delivery: { method: "pickup" } as never,
    };
    store.pauseDesigner("amara.designs");
    expect(
      store.accountByUsername("amara.designs").designer.paused_at,
    ).toBeTruthy();
    expect(() => store.createRequest("kiki.adeyemi", post.id, input)).toThrow(
      expect.objectContaining({ code: "post_unavailable", status: 409 }),
    );
    expect(store.pausedDesigners(staff()).map((d) => d.username)).toEqual([
      "amara.designs",
    ]);
    store.clearDesignerPause(staff(), "amara.designs");
    expect(
      store.accountByUsername("amara.designs").designer.paused_at,
    ).toBeNull();
    expect(store.pausedDesigners(staff())).toEqual([]);
  });

  it("the pause list and the clear are staff only, and clearing an unpaused designer is refused", () => {
    const shopper = store.accounts.find((a) => !a.is_staff)!.username;
    expect(() => store.pausedDesigners(shopper)).toThrow(
      expect.objectContaining({ status: 403 }),
    );
    expect(() => store.clearDesignerPause(staff(), "amara.designs")).toThrow(
      expect.objectContaining({ code: "not_paused" }),
    );
  });
});

describe("profile photo", () => {
  const upload = (owner: string, kind = "avatar") =>
    store.uploadMedia("eA==", "image/jpeg", { kind, owner });

  it("sets the photo from the caller's own avatar upload and shows it on the account, designer and posts", () => {
    const media = upload("amara.designs");
    const saved = store.updateMe("amara.designs", {
      avatar_media_id: media.id,
    });
    expect(saved.avatar_url).toBe(media.url);
    expect(store.me("amara.designs").avatar_url).toBe(media.url);
    const profile = store.profileFor("amara.designs", "kiki.adeyemi");
    if (profile.kind !== "designer") throw new Error("not a designer profile");
    expect(profile.designer.avatar_url).toBe(media.url);
    const posts = store.postsBy("amara.designs", "kiki.adeyemi");
    expect(posts.length).toBeGreaterThan(0);
    expect(posts.every((p) => p.designer.avatar_url === media.url)).toBe(true);
  });

  it("removes the photo with null", () => {
    const media = upload("kiki.adeyemi");
    store.updateMe("kiki.adeyemi", { avatar_media_id: media.id });
    expect(
      store.updateMe("kiki.adeyemi", { avatar_media_id: null }).avatar_url,
    ).toBeNull();
    expect(store.me("kiki.adeyemi").avatar_url).toBeNull();
  });

  it.each([
    ["an upload that does not exist", () => "med_missing", "your uploads"],
    [
      "an upload of another account",
      () => upload("amara.designs").id,
      "your uploads",
    ],
    [
      "an upload of another kind",
      () => upload("kiki.adeyemi", "post").id,
      "not a profile photo",
    ],
  ])(
    "refuses %s with a readable 422 and changes nothing",
    (_n, mediaId, text) => {
      expect(() =>
        store.updateMe("kiki.adeyemi", {
          display_name: "Changed",
          avatar_media_id: mediaId(),
        }),
      ).toThrow(
        expect.objectContaining({
          code: "validation_failed",
          status: 422,
          message: expect.stringContaining(text),
        }),
      );
      expect(store.me("kiki.adeyemi").avatar_url).toBeNull();
      expect(store.me("kiki.adeyemi").display_name).toBe("Kiki Adeyemi");
    },
  );

  it("refuses a photo another account already wears", () => {
    const media = upload("kiki.adeyemi");
    store.updateMe("kiki.adeyemi", { avatar_media_id: media.id });
    store.media.set(media.id, {
      ...store.media.get(media.id)!,
      owner: "amara.designs",
    });
    expect(() =>
      store.updateMe("amara.designs", { avatar_media_id: media.id }),
    ).toThrow(
      expect.objectContaining({ message: "That photo is already in use" }),
    );
  });
});
