#!/usr/bin/env node
// Makes and removes the test accounts of the staging load test (docs/deploy-runbook.md §10.4).
//
//   LOADTEST_SQL=<command that reads SQL on stdin and runs it on the staging database> JWT_SECRET=... \
//     node loadtest/accounts.mjs up   <customers> <dir>   writes <dir>/tokens.json and <dir>/designer.json
//     node loadtest/accounts.mjs down                     deletes every loadtest account and what they made, then rescans
//
// Customers, one designer (verified payout, so requests are taken) and one post are written straight to the staging
// database, since the sign-in flow cannot make more than the one review account. Each account's token is signed with the
// same JWT_SECRET and claims a sign-in would carry (api/common/internal/auth/token.go). Every row is named
// `loadtest.<n>@apparule.test` so `down` finds it by name alone; `down` ends with a rescan that must print 0 everywhere.
// The staging database is not reachable from every machine: LOADTEST_SQL says how (an ssh hop, or psql with the URL).
import { createHmac, randomUUID } from "node:crypto";
import { spawnSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";

const sqlCommand = process.env.LOADTEST_SQL;
if (!sqlCommand) throw new Error("accounts: set LOADTEST_SQL to a command that reads SQL on stdin");
const MAIL = "loadtest.%@apparule.test";

function sql(text) {
  const run = spawnSync("sh", ["-c", sqlCommand], { input: text, encoding: "utf8", maxBuffer: 1 << 24 });
  if (run.status !== 0 || /ERROR:/.test(run.stderr + run.stdout)) throw new Error(`accounts: the SQL failed: ${(run.stderr + run.stdout).slice(0, 600)}`);
  return run.stdout;
}

const b64 = (x) => Buffer.from(x).toString("base64url");
function token(secret, id, email, epoch) {
  const now = Math.floor(Date.now() / 1000);
  const body = `${b64(JSON.stringify({ alg: "HS256", typ: "JWT" }))}.${b64(JSON.stringify({ sub: id, exp: now + 86400, iat: now, jti: randomUUID(), email, session_epoch: epoch }))}`;
  return `${body}.${createHmac("sha256", secret).update(body).digest("base64url")}`;
}

// The application runs its system work with row-level security bypassed for the transaction (repository/db.go AsSystem).
const BYPASS = "SELECT set_config('app.bypass_rls', 'on', true);";

const account = (n, designer) => {
  const name = designer ? "loadtest.designer" : `loadtest.${String(n).padStart(2, "0")}`;
  return `WITH a AS (INSERT INTO account (email, username, display_name, age_band, try_on_photo_consent, body_choice)
      VALUES ('${name}@apparule.test', '${name}', '${name}', '18_plus', true, 'women') RETURNING id),
    w AS (INSERT INTO workspace (name) VALUES ('${name}') RETURNING id),
    m AS (INSERT INTO workspace_member (workspace_id, account_id, role) SELECT w.id, a.id, 'owner' FROM a, w),
    c AS (INSERT INTO customer (workspace_id, account_id, kind, display_name, measurement_template) SELECT w.id, a.id, 'self', '${name}', 'women' FROM a, w)
  INSERT INTO consent_record (account_id, document, version, granted) SELECT a.id, d, '1', true FROM a, unnest(ARRAY['tos', 'privacy']) d;`;
};

const designerRows = `
  INSERT INTO designer_profile (account_id, display_name, kind, kyc_state, bank_code, bank_name, account_last4, account_name, recipient_code, verified)
    SELECT id, 'loadtest.designer', 'designer', 'verified', '000', 'Test Bank', '0000', 'loadtest.designer', 'RCP_loadtest', true FROM account WHERE email = 'loadtest.designer@apparule.test';
  UPDATE account SET profile_location = '{"city":"Lagos","state":"Lagos","country":"NG"}' WHERE email = 'loadtest.designer@apparule.test';
  INSERT INTO post (designer_id, caption, style_tags, base_price_cents, currency, turnaround_days)
    SELECT d.id, 'loadtest post', '{loadtest}', 25000, 'NGN', 14 FROM designer_profile d JOIN account a ON a.id = d.account_id WHERE a.email = 'loadtest.designer@apparule.test';`;

// Requests take no-action foreign keys to the account, so they go first (their payments and ledger rows stay empty: the load test
// never calls /pay unless the provider is in test mode, and then it is the operator's to clear). Everything else cascades from the account.
const removal = `
  DELETE FROM request WHERE customer_account_id IN (SELECT id FROM account WHERE email LIKE '${MAIL}') OR designer_account_id IN (SELECT id FROM account WHERE email LIKE '${MAIL}');
  DELETE FROM thread_message WHERE author_account_id IN (SELECT id FROM account WHERE email LIKE '${MAIL}');
  DELETE FROM report WHERE actioned_by IN (SELECT id FROM account WHERE email LIKE '${MAIL}');
  DELETE FROM workspace WHERE name LIKE 'loadtest.%';
  DELETE FROM account WHERE email LIKE '${MAIL}';`;
const rescan = `SELECT 'accounts', count(*) FROM account WHERE email LIKE '${MAIL}'
  UNION ALL SELECT 'workspaces', count(*) FROM workspace WHERE name LIKE 'loadtest.%'
  UNION ALL SELECT 'posts', count(*) FROM post WHERE caption = 'loadtest post'
  UNION ALL SELECT 'designers', count(*) FROM designer_profile WHERE display_name = 'loadtest.designer'
  UNION ALL SELECT 'requests', count(*) FROM request WHERE post_caption = 'loadtest post'
  UNION ALL SELECT 'sessions', count(*) FROM measurement_session WHERE customer_id IN (SELECT id FROM customer WHERE display_name LIKE 'loadtest.%');`;

const [, , mode, count, dir] = process.argv;
if (mode === "up") {
  const secret = process.env.JWT_SECRET;
  if (!secret) throw new Error("accounts: JWT_SECRET is required to sign the tokens");
  const n = Number(count);
  sql(`BEGIN; ${BYPASS} ${Array.from({ length: n }, (_, i) => account(i + 1, false)).join("\n")} ${account(0, true)} ${designerRows} COMMIT;`);
  const rows = sql(`SELECT id, email, session_epoch, (SELECT id FROM post WHERE caption = 'loadtest post' LIMIT 1) FROM account WHERE email LIKE '${MAIL}' ORDER BY email;`)
    .trim().split("\n").filter((l) => /apparule\.test/.test(l)).map((l) => l.split("|").map((c) => c.trim()));
  const sign = ([id, email, epoch]) => token(secret, id, email, Number(epoch));
  const designer = rows.find((r) => r[1] === "loadtest.designer@apparule.test");
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  writeFileSync(`${dir}/tokens.json`, JSON.stringify(rows.filter((r) => r !== designer).map(sign)), { mode: 0o600 });
  writeFileSync(`${dir}/designer.json`, JSON.stringify({ token: sign(designer), post_id: designer[3] }), { mode: 0o600 });
  console.log(`accounts: ${rows.length - 1} customers and 1 designer made; tokens in ${dir}`);
} else if (mode === "down") {
  sql(`BEGIN; ${BYPASS} ${removal} COMMIT;`);
  const left = sql(rescan).trim().split("\n").filter((l) => /\|\s*\d+\s*$/.test(l));
  console.log(left.join("\n"));
  if (left.length !== 6 || left.some((l) => Number(l.split("|")[1]) !== 0)) {
    console.error("accounts: records remain after the removal");
    process.exit(1);
  }
  console.log("accounts: none remain");
} else {
  console.error("usage: accounts.mjs up <customers> <dir> | down");
  process.exit(2);
}
