// @vitest-environment node
// check:api-shapes fails a reader that reads an API field under another name
// or nesting (the Story viewer read media_url; the API sends media.url).
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";

const SCRIPT = join(process.cwd(), "scripts/check-api-shapes.mjs");
const SPEC = `openapi: 3.1.0
paths:
  /api/v1/stories/{id}:
    get:
      responses:
        "200":
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Story" }
components:
  schemas:
    Story:
      type: object
      required: [id, media]
      properties:
        id: { type: string }
        media: { type: object, required: [url], properties: { url: { type: string } } }
        look: { $ref: "#/components/schemas/StoryLook" }
    StoryLook: { type: object, properties: { post_id: { type: string }, caption: { type: string } } }
`;
const dirs: string[] = [];

function run(entity: string, repo = "", spec = SPEC) {
  const dir = mkdtempSync(join(tmpdir(), "check-api-shapes-"));
  dirs.push(dir);
  mkdirSync(join(dir, "entities"));
  mkdirSync(join(dir, "repos"));
  writeFileSync(join(dir, "spec.yaml"), spec);
  writeFileSync(join(dir, "entities", "story.ts"), entity);
  writeFileSync(join(dir, "repos", "stories-repo.ts"), repo);
  try {
    const out = execFileSync(
      "node",
      [
        SCRIPT,
        "--spec",
        join(dir, "spec.yaml"),
        "--entities",
        join(dir, "entities"),
        "--repos",
        join(dir, "repos"),
        "--no-go",
      ],
      { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
    );
    return { code: 0, out };
  } catch (error) {
    const e = error as { status: number; stderr: string; stdout: string };
    return { code: e.status, out: `${e.stdout}${e.stderr}` };
  }
}

afterEach(() => {
  for (const dir of dirs.splice(0))
    rmSync(dir, { recursive: true, force: true });
});

describe("check:api-shapes", () => {
  it("passes a reader that reads the API's names and nesting", () => {
    const res =
      run(`export interface StoryLook { post_id: string; caption?: string }
export interface Story {
  id: string;
  media: { url: string };
  look?: StoryLook;
}
`);
    expect(res.out).toContain("0 findings");
    expect(res.code).toBe(0);
  });

  it("fails a renamed field, a flattened object and a nested reader's field", () => {
    const res =
      run(`export interface StoryLook { post_id: string; title: string }
export interface Story {
  id: string;
  media_url: string;
  media: string;
  look: StoryLook | null;
}
`);
    expect(res.code).toBe(3);
    expect(res.out).toContain(
      "Story.media_url: the API's Story has no media_url",
    );
    expect(res.out).toContain(
      "Story.media: web reads string, the API's Story.media is object",
    );
    expect(res.out).toContain(
      "StoryLook.title: the API's Story.look has no title",
    );
  });

  it("follows inline object types and the reader a repository call names", () => {
    const res = run(
      `export interface Story { id: string; media: { url: string; kind: string } }
export interface StoryCard { id: string; media_url: string }
`,
      `export const get = (id: string) => apiFetch<StoryCard>(\`/v1/stories/\${id}\`);\n`,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain(
      "Story.media.kind: the API's Story.media has no kind",
    );
    expect(res.out).toContain(
      "StoryCard.media_url: the API's GET /api/v1/stories/{id} has no media_url",
    );
  });

  // Values, nesting and request bodies (review of #993): "heart" was a 422 on
  // the reply body, and the stories route reads { items: Story[] }.
  const SPEC2 = `openapi: 3.1.0
paths:
  /api/v1/profiles/{username}/stories:
    get:
      responses:
        "200":
          content:
            application/json:
              schema: { type: object, properties: { items: { type: array, items: { $ref: "#/components/schemas/Story" } } } }
  /api/v1/stories/{id}/reply:
    post:
      requestBody:
        content:
          application/json:
            schema: { type: object, properties: { body: { type: string }, reaction: { enum: [love, fire] } } }
      responses: { "201": { description: ok } }
components:
  schemas:
    Story:
      type: object
      properties:
        id: { type: string }
        kind: { enum: [photo, video] }
        author: { $ref: "#/components/schemas/AccountRef" }
    AccountRef: { type: object, properties: { username: { type: string } } }
    StoryViewer: { type: object, properties: { reaction: { enum: [love, fire, null] } } }
`;

  it("passes values the API allows, nested intersections and the items form", () => {
    const res = run(
      `export type StoryReaction = "love" | "fire";
export interface StoryAccount { username: string }
export interface Story { id: string; kind: "photo" | "video"; author: StoryAccount & { username: string } }
export interface StoryViewer { reaction: StoryReaction | null }
`,
      `export const forAccount = (u: string) => apiFetch<{ items: Story[] }>(\`/v1/profiles/\${u}/stories\`);
export const reply = (id: string, input: { body?: string; reaction?: StoryReaction }) =>
  apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
`,
      SPEC2,
    );
    expect(res.out).not.toContain("web allows");
    expect(res.code).toBe(0);
  });

  it("fails a value the API never sends or takes, a nested intersection field, and an items-route reader", () => {
    const res = run(
      `export type StoryReaction = "love" | "fire" | "heart";
export interface StoryAccount { username: string }
export interface Story { id: string; kind: "image" | "video"; author: StoryAccount & { display: string } }
export interface StoryViewer { reaction: StoryReaction | null }
export interface StoryTile { id: string; media_url: string }
`,
      `export const forAccount = (u: string) => apiFetch<{ items: StoryTile[] }>(\`/v1/profiles/\${u}/stories\`);
export const reply = (id: string, input: { body?: string; reaction?: StoryReaction }) =>
  apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
`,
      SPEC2,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain('Story.kind: web allows ["image"]');
    expect(res.out).toContain('StoryViewer.reaction: web allows ["heart"]');
    expect(res.out).toContain(
      'POST /api/v1/stories/{id}/reply body.reaction: web allows ["heart"]',
    );
    expect(res.out).toContain(
      "Story.author.display: the API's Story.author has no display",
    );
    expect(res.out).toContain(
      "StoryTile.media_url: the API's GET /api/v1/profiles/{username}/stories has no media_url",
    );
  });

  it("reads bodies declared in a repository, Partial bodies, and fails a body it cannot read", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `interface ReplyBody { body?: string; mood?: string }
export const reply = (id: string, input: ReplyBody) =>
  apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
export const edit = (id: string, input: Partial<ReplyBody>) =>
  apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
export const odd = (id: string, input: Mystery<ReplyBody>) =>
  apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
`,
      SPEC2,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain(
      "ReplyBody.mood: the API's POST /api/v1/stories/{id}/reply request has no mood",
    );
    expect(res.out).toContain(
      "the request body (Mystery<ReplyBody>) is not one the check can read",
    );
  });

  it("takes a body's type from its own call, never an earlier function's parameter", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `export const other = (input: { nothing_here: string }) =>
  apiFetch<unknown>(\`/v1/profiles/x/stories\`);
export const reply = (id: string) => {
  const input = { body: "hi" };
  return apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
};
`,
      SPEC2,
    );
    expect(res.out).not.toContain("nothing_here");
  });

  it("reads inline bodies, conditional spreads and a body after another call in the same function", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `export const repo = {
  send: async (id: string, input: { mood: string }) => {
    await apiFetch<unknown>(\`/v1/profiles/x/stories\`);
    return apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
  },
  quick: (id: string, note?: string) =>
    apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, {
      method: "POST",
      json: { body: "hi", ...(note ? { tone: note } : {}) },
    }),
  spread: (id: string, input: unknown[]) =>
    apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, {
      method: "POST",
      json: { ...input.at(0) },
    }),
};
`,
      SPEC2,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain("request has no mood");
    expect(res.out).toContain(
      "storiesRepo.quick.tone: the API's POST /api/v1/stories/{id}/reply request has no tone",
    );
    expect(res.out).toContain("is not one the check can read");
  });

  it("fails closed: ternary bodies, undocumented bodies, variable spreads and unparsed calls", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `export const repo = {
  pick: (id: string, a: boolean) =>
    apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: a ? { body: "x" } : { reaction: "love" } }),
  undocumented: (u: string) =>
    apiFetch<unknown>(\`/v1/profiles/\${u}/stories\`, { method: "POST", json: { note: u } }),
  partly: (id: string, extra: unknown, on: boolean) =>
    apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: { body: "x", ...(on ? extra : {}) } }),
  arrows: (id: string, ids: string[]) =>
    apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: { body: ids.map((x) => x).join(","), shade: "a, b" } }),
  varPath: (scope: string) =>
    apiFetch<unknown>(scope ? "/v1/a" : "/v1/b", { method: "POST", json: { body: scope } }),
};
`,
      SPEC2,
    );
    expect(res.code).toBe(3);
    expect(res.out).toContain("storiesRepo.pick (POST");
    expect(res.out).toContain(
      "storiesRepo.undocumented (POST /api/v1/profiles/{username}/stories): the request body (a body the spec does not document)",
    );
    expect(res.out).toContain("storiesRepo.partly (POST");
    // A key after an arrow function is still read; a comma inside a string is not a key.
    expect(res.out).toContain(
      "storiesRepo.arrows.shade: the API's POST /api/v1/stories/{id}/reply request has no shade",
    );
    expect(res.out).not.toContain(".b:");
    expect(res.out).toContain(
      "storiesRepo.varPath: a request body the check does not read",
    );
  });

  it("never takes an if or for block for a function start", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `export async function reply(id: string, input: { body?: string }) {
  if (id) {
    console.log(id);
  }
  return apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
}
`,
      SPEC2,
    );
    expect(res.out).not.toContain("no typed parameter found");
    expect(res.code).toBe(0);
  });

  it("passes json in a path or header, and a bare call before the body", () => {
    const res = run(
      `export interface StoryAccount { username: string }\n`,
      `export async function reply(id: string, input: { body?: string }) {
  validate(input);
  await apiFetch<unknown>(\`/v1/stories/\${id}/reply?format=json\`, { method: "POST", headers: { Accept: "application/json" } });
  return apiFetch<unknown>(\`/v1/stories/\${id}/reply\`, { method: "POST", json: input });
}
`,
      SPEC2,
    );
    expect(res.out).not.toContain("not one the check can read");
    expect(res.code).toBe(0);
  });
});
