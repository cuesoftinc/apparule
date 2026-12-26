#!/usr/bin/env node
/**
 * check:api-shapes — wired into `npm run lint`. The web's reader types read
 * the API's answers under the API's own names: every exported interface in
 * src/models/entities that names a schema of docs/api/openapi.yaml (the same
 * name, or one READERS maps) declares only fields that schema has, of a kind
 * it sends (a string the API sends as an object is a finding), and the
 * interfaces its fields name, and inline object types, follow the nested
 * schemas the same way. Each apiFetch<T>(path) in src/models/repositories
 * also holds T to that route's documented answer, whatever T is called. The
 * Go structs of api/common/internal/{model,ads,shipping} are the second
 * witness: a field the document leaves out but the struct sends is the API's.
 * A web type that shares a schema's name but is not that answer goes in
 * NOT_READERS with its reason; a field the web reads that the API does not
 * send yet goes in NOT_SENT with why (those are reported as API gaps). The
 * mocks' answers are held to the same schemas by src/mocks/api-shapes.test.ts.
 *
 * Usage: node scripts/check-api-shapes.mjs [--spec <file>] [--entities <dir>]
 *        [--repos <dir>] [--no-go]
 * Exit 0 clean, 3 findings, 1 the script broke.
 */

import { readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  compareReader,
  GO_NAMES,
  GO_PACKAGES,
  loadGoStructs,
  loadSpec,
  bodyOfCall,
  enclosingFunction,
  readAliases,
  readApiCalls,
  readerOfCall,
  readInterfaces,
} from "./api-shapes.mjs";

const webRoot = join(dirname(fileURLToPath(import.meta.url)), "..");

/** Web reader types named differently from the schema they read. */
export const READERS = {
  // One type reads both GET /posts/{id} and the feed's cards; a feed card is
  // the post plus its kind, playback, reposts and sponsored serve.
  Post: "FeedItem",
};

/** Web types that share a schema's name but are not that API answer, with the reason. */
export const NOT_READERS = {};

/**
 * Fields a reader declares that the API does not send under any name, each
 * with why it stays. These are not renames (a rename is fixed in the reader);
 * the API side or the product owns them. An entry no finding needs fails.
 */
export const NOT_SENT = {
  "EventItem.live.started_at":
    "the API's EventLive is stream_id, status, access and replay_post_id; the event page falls back to the event's start",
  "EventItem.live.viewers":
    "the API's EventLive carries no viewer count; the event page reads 0 watching",
  "MyEventInvite.event.timezone":
    "the API's EventSummary has no timezone (as TicketEventSummary); times show in the reader's zone",
  "Report.subject_preview.author_display_name":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.author_city":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.author_prior_actions":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.subject_title":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.price_cents":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.currency":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "Report.subject_preview.fits_you":
    "the API's ReportPreview is text, thumb_url and author_username only; the report detail drops the line without it",
  "DeliveryAddress.email":
    "the pickup address only (shipping.Address, GET /me/ship-from); an order's delivery (model.Delivery) never has it",
  "DeliveryAddress.company":
    "the pickup address only (shipping.Address, GET /me/ship-from); an order's delivery (model.Delivery) never has it",
  "DeliveryAddress.tax_id":
    "the pickup address only (shipping.Address, GET /me/ship-from); an order's delivery (model.Delivery) never has it",
  "ModelSummary.cover_url":
    "the API's ModelCard has no cover picture; the card falls back to its plain tile",
  "SharedRef.thumb_url":
    "the API's SharedRef is type, id and available only; a story reply shows no picture until the API sends one",
  "Shipment.label_cents":
    "staff reporting (repository/shipping.go variance rows); an order's shipping (model.Shipment) never has it",
  "Shipment.labelled_at":
    "staff reporting (repository/shipping.go variance rows); an order's shipping (model.Shipment) never has it",
  "AccountRef.viewer_follows":
    "the API's AccountRef carries no follow state (UserSummary and PublicProfile do); a Follow control on an AccountRef starts unfollowed",
  "RequestCreate.fabric_id":
    "the Try On fabric pick's id; the API stores the fabric by name (fabric), not the id (ticket pending)",
  "RequestCreate.colour_id":
    "the Try On colour pick's id; the API stores the colour by name (colour), not the id (ticket pending)",
  "reelsRepo.create.look_post_id":
    "the look a reel links to; POST /posts drops it, only stories take look_post_id (ticket pending)",
  "reelsRepo.create.duration_ms":
    "the reel's length; POST /posts drops it and the API reads the length from the video",
  "AdAudience.age_range":
    "the designed Age Range select; the API holds every audience at 18 and over and keeps no range",
  "AdEstimate.audience_size":
    "the API's estimate has impressions and reach only; the Audience step hides the size line without it",
  "DesignerProfile.press_verified":
    "the API sends the press badge on the public profile (ProfileAccount), not on /designer-profile",
  "DesignerProfile.buyer_verified":
    "the API sends the buyer badge on the public profile (ProfileAccount), not on /designer-profile",
  "LiveStream.look":
    "the API carries look_post_id only; the pinned look's card is drawn only from the mock",
  "FashionWeek.runways":
    "the API sends events (each with its live) and runway_count; the runways strip is drawn only from the mock",
  "Conversation.request_sent":
    "the API sends request only to the recipient; the sender's waiting state is drawn only from the mock",
  "Conversation.typing":
    "the web stand-in for the realtime typing frame; the API never puts it on a conversation",
  "Recipient.city":
    "the API's recipient row has no city; the meta line drops it",
  "PostDesigner.city":
    "the API's post designer has no city; the post header drops it",
  "UserSummary.city":
    "the API's user summary has no city; the meta line drops it",
  "Post.fits_you":
    "the API does not compute Fits You on a post; the badge shows only from the mock",
  "Post.host_hidden":
    "the API sends host_hidden on a Reel or replay read, not on a feed card",
  "Reel.look_title":
    "the API's Reel has no look title; the player falls back to Request this look",
  "TicketEventSummary.timezone":
    "the API's EventSummary has no timezone; the ticket's date reads in the browser's zone",
  "TicketEventSummary.venue": "the API's EventSummary has no venue",
  "TicketEventSummary.online": "the API's EventSummary has no online flag",
};

/**
 * Request bodies whose type the check cannot read, each with why. A body
 * neither read nor listed here fails, so none is skipped silently.
 */
export const UNREAD_BODIES = {
  // The spec documents no request body for these routes yet (ticket pending:
  // document each from the Go handler, then drop its line here).
  "cloudRepo.request":
    "POST /instance-requests: no request body in the spec yet",
  "designerRepo.resolveBank":
    "POST /designer/payout-account/resolve: no request body in the spec yet",
  "designerRepo.connectDashboard":
    "POST /designer/payout-account/connect/dashboard: no request body in the spec yet",
  "notificationsRepo.markRead":
    "POST /notifications/read: a ternary body, and no request body in the spec yet",
  "ordersRepo.decline":
    "POST /requests/{id}/decline: no request body in the spec yet",
  "postsRepo.addComment":
    "POST /posts/{id}/comments: no request body in the spec yet",
  "reelsRepo.addComment":
    "POST /posts/{id}/comments: no request body in the spec yet",
  "reviewsRepo.uploadPhotos":
    "POST /requests/{id}/review-photos/tickets: no request body in the spec yet",
  "shopRepo.connect":
    "PUT /designer/cueprise-store: no request body in the spec yet",
  "vaultRepo.appendCorrections":
    "PATCH /sessions/{id}/measurements: no request body in the spec yet",
  // Forms the check does not parse (ticket pending).
  "messagesRepo.uploadPhotos":
    "the path's scope is a variable (/v1/${scope}/...)",
  "tradeRepo.decideSample":
    "the path's action is a variable (accept or decline)",
  "vaultRepo.captureOnBackend": "the path is a ternary",
  "accountRepo.setAgeBand": "a ternary body (self or parent)",
  "moderationRepo.resolveDispute": "a ternary body (by outcome)",
  "ticketingRepo.verifyPayment": "a ternary body (by provider)",
};

/** reels-repo.ts -> reelsRepo, the name a finding's key starts with. */
function repoKey(file) {
  return file.replace(/\.ts$/, "").replace(/-(\w)/g, (_, c) => c.toUpperCase());
}

/**
 * Compares every reader interface in `entitiesDir` (and, with `reposDir`, the
 * reader each repository call reads its route into) with the API's answers.
 * `lists` also fails NOT_SENT, READERS and NOT_READERS entries that went stale;
 * it is off for a fixture tree that is not src/models.
 */
export function checkReaders(
  spec,
  entitiesDir,
  go = new Map(),
  reposDir = null,
  lists = true,
) {
  const schemas = spec?.components?.schemas ?? {};
  const interfaces = new Map();
  const aliases = new Map();
  interfaces.aliases = aliases;
  for (const name of readdirSync(entitiesDir).sort()) {
    if (!name.endsWith(".ts") || name.endsWith(".test.ts")) continue;
    const path = join(entitiesDir, name);
    const file = relative(webRoot, path) || path;
    const text = readFileSync(path, "utf8");
    for (const [k, v] of readInterfaces(text, file)) interfaces.set(k, v);
    for (const [k, v] of readAliases(text)) aliases.set(k, v);
  }
  // Repositories declare some request bodies (AccountPatch, PostCreate) themselves.
  const repoInterfaces = new Map();
  if (reposDir) {
    for (const name of readdirSync(reposDir).sort()) {
      if (!name.endsWith(".ts") || name.endsWith(".test.ts")) continue;
      const path = join(reposDir, name);
      const text = readFileSync(path, "utf8");
      const file = relative(webRoot, path) || path;
      for (const [k, v] of readInterfaces(text, file))
        if (!interfaces.has(k)) repoInterfaces.set(k, v);
      for (const [k, v] of readAliases(text))
        if (!aliases.has(k)) aliases.set(k, v);
    }
  }
  const usedBodies = new Set();
  const findings = [];
  let compared = 0;
  for (const [name, iface] of interfaces) {
    if (name in NOT_READERS) continue;
    const schemaName = READERS[name] ?? (name in schemas ? name : null);
    if (!schemaName) continue;
    if (!(schemaName in schemas)) {
      findings.push(
        `${iface.file}:${iface.line} ${name}: READERS names schema ${schemaName}, which openapi.yaml does not have`,
      );
      continue;
    }
    compared += 1;
    findings.push(
      ...compareReader(
        { spec, interfaces, go },
        iface,
        { $ref: `#/components/schemas/${schemaName}` },
        go.has(GO_NAMES[schemaName] ?? schemaName)
          ? (GO_NAMES[schemaName] ?? schemaName)
          : null,
        schemaName,
      ),
    );
  }
  // A finding names "Type.field"; NOT_SENT keeps the ones the API owns.
  const used = new Set();
  const kept = findings.filter((f) => {
    const m = / ([\w.]+): the API's /.exec(f);
    if (m && m[1] in NOT_SENT) {
      used.add(m[1]);
      return false;
    }
    return true;
  });
  findings.length = 0;
  findings.push(...kept);
  for (const [k, v] of repoInterfaces) interfaces.set(k, v);
  // Each repository call ties its reader type to its route's answer.
  if (reposDir) {
    const seen = new Set();
    for (const name of readdirSync(reposDir).sort()) {
      if (!name.endsWith(".ts") || name.endsWith(".test.ts")) continue;
      const text = readFileSync(join(reposDir, name), "utf8");
      const handled = [];
      const calls = readApiCalls(text);
      // Every `json:` belongs to a call whose body is compared or reported.
      const src = text
        .replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, " "))
        .replace(/\/\/[^\n]*/g, (c) => " ".repeat(c.length));
      const jsonAt = [...src.matchAll(/\bjson\s*[:,}]/g)].map((j) => j.index);
      for (const call of calls) {
        // What the call sends: its typed `json:` body against the route's request schema.
        const body = bodyOfCall(
          spec,
          call,
          interfaces,
          relative(webRoot, join(reposDir, name)) || name,
        );
        if (body) handled.push([call.argsStart, call.argsEnd]);
        if (body?.unresolved) {
          // A body the check cannot read is never passed silently.
          const key = `${repoKey(name)}.${call.fn ?? "call"}`;
          if (!(key in UNREAD_BODIES))
            findings.push(
              `${name}:${call.line} ${key} (${body.method} ${body.template}): the request body (${body.unresolved}) is not one the check can read; give it a typed parameter or interface, document it in the spec, or list ${key} in UNREAD_BODIES with why`,
            );
          else usedBodies.add(key);
        } else if (body && !seen.has(`body ${name}:${call.line}`)) {
          seen.add(`body ${name}:${call.line}`);
          compared += 1;
          for (const f of compareReader(
            { spec, interfaces, go: new Map() },
            body.iface,
            body.schema,
            null,
            `${body.method} ${body.template} request`,
          )) {
            const m = / ([\w.]+): the API's /.exec(f);
            if (m && m[1] in NOT_SENT) used.add(m[1]);
            else findings.push(f);
          }
        }
        const reader = readerOfCall(spec, call, interfaces);
        if (!reader) continue;
        const key = `${reader.iface} ${reader.method} ${reader.template}`;
        if (seen.has(key) || reader.iface in NOT_READERS) continue;
        seen.add(key);
        compared += 1;
        // A reader read on many routes (Post) is held to its widest answer.
        const schema = READERS[reader.iface]
          ? { $ref: `#/components/schemas/${READERS[reader.iface]}` }
          : reader.schema;
        const refName = schema.$ref?.split("/").pop();
        const goName = refName ? (GO_NAMES[refName] ?? refName) : null;
        for (const f of compareReader(
          { spec, interfaces, go },
          interfaces.get(reader.iface),
          schema,
          goName && go.has(goName) ? goName : null,
          `${reader.method} ${reader.template}`,
        )) {
          const m = / ([\w.]+): the API's /.exec(f);
          if (m && m[1] in NOT_SENT) used.add(m[1]);
          else findings.push(f);
        }
      }
      for (const at of jsonAt) {
        if (handled.some(([a, b]) => at >= a && at <= b)) continue;
        const key = `${repoKey(name)}.${enclosingFunction(text, at).name ?? "call"}`;
        if (key in UNREAD_BODIES) {
          usedBodies.add(key);
          continue;
        }
        findings.push(
          `${name}:${text.slice(0, at).split("\n").length} ${key}: a request body the check does not read (the call's path or form is not one it parses); rewrite it as apiFetch<T>("/v1/...", { method, json: typedParam }), or list ${key} in UNREAD_BODIES with why`,
        );
      }
    }
  }
  for (const name of lists ? Object.keys(NOT_SENT) : []) {
    if (!used.has(name)) {
      findings.push(
        `${name}: NOT_SENT lists it, but the reader no longer declares it or the API now sends it`,
      );
    }
  }
  for (const key of lists ? Object.keys(UNREAD_BODIES) : []) {
    if (!usedBodies.has(key))
      findings.push(
        `${key}: UNREAD_BODIES lists it, but its body is read now or the call is gone`,
      );
  }
  for (const name of lists
    ? [...Object.keys(READERS), ...Object.keys(NOT_READERS)]
    : []) {
    if (!interfaces.has(name)) {
      findings.push(
        `${name}: listed in check-api-shapes.mjs but no longer an interface in src/models/entities`,
      );
    }
  }
  return { findings: [...new Set(findings)], compared, interfaces };
}

const isMain =
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const args = process.argv.slice(2);
  const flag = (name, fallback) => {
    const at = args.indexOf(name);
    return at === -1 ? fallback : resolve(args[at + 1]);
  };
  const specPath = flag(
    "--spec",
    join(webRoot, "..", "docs", "api", "openapi.yaml"),
  );
  const entitiesDir = flag(
    "--entities",
    join(webRoot, "src", "models", "entities"),
  );
  const fixture = args.includes("--entities");
  const reposDir = flag(
    "--repos",
    fixture ? null : join(webRoot, "src", "models", "repositories"),
  );
  const goDirs = args.includes("--no-go")
    ? []
    : GO_PACKAGES.map((d) =>
        join(webRoot, "..", "api", "common", "internal", d),
      );
  let result;
  try {
    result = checkReaders(
      loadSpec(specPath),
      entitiesDir,
      loadGoStructs(goDirs),
      reposDir,
      !fixture,
    );
  } catch (error) {
    console.error(`check:api-shapes: ${error.message}`);
    process.exit(1);
  }
  if (result.compared === 0) {
    console.error("check:api-shapes: compared zero reader types");
    process.exit(1);
  }
  console.log(
    `check:api-shapes: ${result.compared} reader types against openapi.yaml, ${result.findings.length} findings`,
  );
  if (result.findings.length > 0) {
    for (const finding of result.findings) console.error(`  ${finding}`);
    process.exit(3);
  }
}
